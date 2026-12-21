// Native host for the TodoMVC EYG app. The page, DOM, events and
// localStorage live here; the state machine lives in todos.eyg,
// compiled to rules.js with `eyg compile --module --uncurried`.
// rules.js is an ES module whose default export is the rules record,
// and the façade takes ordinary multi-argument calls:
// rules.add(state, title) instead of rules.add(state)(title).
//
// Spec: https://github.com/tastejs/todomvc/blob/master/app-spec.md
// Persistence key follows the spec format `todos-[framework]`.
// rules.js calls eygForeign at load, so the JSON host must be
// registered under the exact --extern module string before rules.js is imported.
import * as jsonHost from "./json_host.mjs"
globalThis.__eygFfiHosts = { "./js/json_host.mjs": jsonHost }
const { default: rules } = await import("../rules.js")

const STORAGE_KEY = "todos-eyg"

// ---------------------------------------------------------------------------
// Pure helpers: EYG values -> native values, and small decisions.
// No DOM, no storage, no mutation of their arguments.
// ---------------------------------------------------------------------------

// EYG lists are cons-pairs, not JS arrays: [1, 2] is [1, [2, []]],
// and the empty list is []. Recursion, like EYG's own list walks.
const fromEygs = (xs) => {
  if (!Array.isArray(xs) || xs.length !== 2) return []
  return [xs[0], ...fromEygs(xs[1])]
}

const isTrue = (value) => value.$T === "True"
const isDone = (entry) => isTrue(entry.completed)
const isOk = (value) => value.$T === "Ok"
const unwrapOr = (value, fallback) => (isOk(value) ? value.$V : fallback)

// Persistence shape lives in the EYG core (encode_state /
// decode_state); the host only moves the JSON string through
// localStorage.
const toJson = (state) => rules.encode_state(state)
const fromJson = (text) => unwrapOr(rules.decode_state(text), rules.empty_state)

// Routing (spec): #/ all (default), #/active, #/completed.
const filterFromHash = (hash) =>
  hash === "#/active" ? "active" : hash === "#/completed" ? "completed" : "all"

// The active filter is persisted on reload; applying it is a pure
// transition, so a hash that names the current filter changes nothing.
const applyFilter = (state, filter) =>
  state.filter === filter ? state : rules.set_filter(state, filter)

// Footer counter: number wrapped in <strong>, pluralized (spec).
const counterLabel = (n) => " " + (n === 1 ? "item" : "items") + " left"

// ---------------------------------------------------------------------------
// Rules: thin adapters over the compiled record. Each returns a new
// state (or a derived view); none touches the DOM or storage.
// ---------------------------------------------------------------------------

const add = (state, title) => rules.add(state, title)
const toggle = (state, id) => rules.toggle(state, id)
const toggleAll = (state) => rules.toggle_all(state)
const edit = (state, id, title) => rules.edit(state, id, title)
const remove = (state, id) => rules.remove(state, id)
const clearCompleted = (state) => rules.clear_completed(state)
const setFilter = (state, filter) => rules.set_filter(state, filter)
const visibleEntries = (state) => fromEygs(rules.visible(state))
const activeCount = (state) => rules.active_count(state)
const completedCount = (state) => rules.completed_count(state)
const allCompleted = (state) => isTrue(rules.all_completed(state))
const hasTodos = (state) => fromEygs(state.todos).length > 0

// ---------------------------------------------------------------------------
// DOM. Single-purpose builders; each takes the state and a dispatch
// and returns an element. Rendering reads state, never writes it.
// ---------------------------------------------------------------------------

const mainEl = document.getElementById("main")
const footerEl = document.getElementById("footer")
const listEl = document.getElementById("todo-list")
const toggleAllEl = document.getElementById("toggle-all")
const clearEl = document.getElementById("clear-completed")
const footerCountEl = document.getElementById("todo-count")
const newTodoEl = document.getElementById("new-todo")

const el = (tag, className) => {
  const node = document.createElement(tag)
  if (className) node.className = className
  return node
}

const labelled = (node, entry, text) => {
  node.setAttribute("aria-label", text + " " + entry.title)
  return node
}

const toggleCheckbox = (entry, dispatch) => {
  const check = labelled(el("input", "toggle"), entry, "Toggle")
  check.type = "checkbox"
  check.checked = isDone(entry)
  check.onchange = () => dispatch(toggle(state, entry.id))
  return check
}

const titleLabel = (entry) => {
  const label = el("label", "todo-text")
  label.textContent = entry.title
  return label
}

const destroyButton = (entry, dispatch) => {
  const del = labelled(el("button", "destroy"), entry, "Delete")
  del.textContent = "×"
  del.onclick = () => dispatch(remove(state, entry.id))
  return del
}

const editInput = (entry) => {
  const input = el("input", "edit")
  input.type = "text"
  input.value = entry.title
  return input
}

const todoItem = (entry, dispatch) => {
  const item = el("li")
  if (isDone(entry)) item.className = "completed"
  const label = titleLabel(entry)
  label.addEventListener("dblclick", () => startEditing(item, entry, dispatch))
  const view = el("div", "view")
  view.append(toggleCheckbox(entry, dispatch), label, destroyButton(entry, dispatch))
  item.append(view, editInput(entry))
  return item
}

const renderChrome = (state) => {
  const show = hasTodos(state)
  mainEl.hidden = !show
  footerEl.hidden = !show
  // Clear completed is hidden when there are no completed todos.
  clearEl.hidden = completedCount(state) === 0
  toggleAllEl.checked = allCompleted(state)
}

const renderList = (state, dispatch) => {
  listEl.textContent = ""
  for (const entry of visibleEntries(state)) listEl.append(todoItem(entry, dispatch))
}

const renderCounter = (state) => {
  const n = activeCount(state)
  const strong = el("strong")
  strong.textContent = String(n)
  footerCountEl.textContent = ""
  footerCountEl.append(strong, document.createTextNode(counterLabel(n)))
}

const renderFilters = (state) => {
  document.querySelectorAll(".filters a").forEach((a) => {
    a.classList.toggle("selected", a.dataset.filter === state.filter)
  })
}

const render = (state, dispatch) => {
  renderChrome(state)
  renderList(state, dispatch)
  renderCounter(state)
  renderFilters(state)
}

// ---------------------------------------------------------------------------
// Editing. The settle decision is pure; the handlers only apply it.
// Trim, then check not empty; empty destroys the todo. Escape
// discards: no transition, just re-render.
// ---------------------------------------------------------------------------

const settleDecision = (save, value, entry, state) => {
  if (!save) return state
  const title = value.trim()
  return title ? edit(state, entry.id, title) : remove(state, entry.id)
}

const startEditing = (item, entry, dispatch) => {
  item.classList.add("editing")
  const input = item.querySelector(".edit")
  input.focus()
  input.select()
  let settled = false
  const settle = (save) => {
    if (settled) return
    settled = true
    if (save) dispatch(settleDecision(true, input.value, entry, state))
    else dispatch(state)
  }
  input.onblur = () => settle(true)
  input.onkeydown = (event) => {
    if (event.key === "Enter") input.blur()
    if (event.key === "Escape") settle(false)
  }
}

// ---------------------------------------------------------------------------
// State flow: one entry point for every transition. Persistence and
// rendering happen exactly once, here, after the new state is in.
// ---------------------------------------------------------------------------

let state = null

const persist = (state) => localStorage.setItem(STORAGE_KEY, toJson(state))
const dispatch = (next) => {
  state = next
  persist(state)
  render(state, dispatch)
}

const initialState = () => {
  const saved = localStorage.getItem(STORAGE_KEY)
  const restored = saved ? fromJson(saved) : rules.empty_state
  return applyFilter(restored, filterFromHash(location.hash))
}

const submitNewTodo = (dispatch) => {
  const title = newTodoEl.value.trim()
  if (!title) return
  dispatch(add(state, title))
  newTodoEl.value = ""
}

const bindStaticControls = (dispatch) => {
  document.querySelectorAll(".filters a").forEach((a) => {
    a.onclick = () => { location.hash = "#/" + a.dataset.filter }
  })
  toggleAllEl.onchange = () => dispatch(toggleAll(state))
  clearEl.onclick = () => dispatch(clearCompleted(state))
  newTodoEl.onkeydown = (event) => {
    if (event.key === "Enter") submitNewTodo(dispatch)
  }
  window.addEventListener("hashchange", () =>
    dispatch(applyFilter(state, filterFromHash(location.hash))))
}

state = initialState()
bindStaticControls(dispatch)
render(state, dispatch)
