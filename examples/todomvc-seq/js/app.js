// Native host for the TodoMVC SEQ app. The page, DOM, events and
// localStorage live here; the state machine lives in todos.seq,
// compiled to rules.js with `seq js` (see README.md).
//
// The boundary between SEQ values and native values is generated:
// `js/bindings.js` (seq js --bindings) provides uncurried,
// unboxed accessors derived from the codata/data declarations, so
// this file never calls a method with a dummy `{}` argument, never
// checks a {$T: "True"} tag, and never curries a call by hand.
// rules.js is a plain script: fetching its text and evaluating it
// returns its last expression, the { store, empty_state } record —
// the examples/embedding_in_browser integration.
//
// Spec: https://github.com/tastejs/todomvc/blob/master/app-spec.md
// Persistence key follows the spec format `todos-[framework]`.
import { Filter, State, Store, Todo, Todos } from "./bindings.js"

const STORAGE_KEY = "todos-seq"

const rules = await fetch("rules.js").then((r) => r.text()).then((src) => eval(src))
const store = rules.store

// ---------------------------------------------------------------------------
// Persistence. JSON lives in the host: SEQ has no string-concatenation
// builtin, so the storage shape is built and validated here, exactly
// like examples/todomvc keeps its FFI host beside the core. The shape
// is {"todos":[{"id":1,"title":"...","completed":true}],"next_id":2,
// "filter":"all"}; anything that is not exactly that shape is
// rejected, falling back to empty_state.
// ---------------------------------------------------------------------------

const toJson = (state) =>
  JSON.stringify({
    todos: Todos.toArray(State.todos(state)).map((todo) => ({
      id: Todo.id(todo),
      title: Todo.title(todo),
      completed: Todo.completed(todo),
    })),
    next_id: State.next_id(state),
    filter: Filter.toName(State.filter(state)),
  })

const fromJson = (text) => {
  let data
  try {
    data = JSON.parse(text)
  } catch {
    return null
  }
  if (!data || typeof data !== "object" || Array.isArray(data)) return null
  const { todos, next_id, filter } = data
  if (!Array.isArray(todos)) return null
  if (!Number.isSafeInteger(next_id) || next_id < 1) return null
  let filterTag
  try {
    filterTag = Filter.fromName(filter)
  } catch {
    return null
  }
  if (!todos.every((entry) =>
    entry && typeof entry === "object" && !Array.isArray(entry) &&
    Number.isSafeInteger(entry.id) && entry.id >= 1 &&
    typeof entry.title === "string" &&
    typeof entry.completed === "boolean")) return null
  // Rebuild a Todos value in JS. `make` takes raw method values
  // and wraps each as a lazy one-argument function, so a host-built
  // value is indistinguishable from a SEQ-built one. `nil` refers
  // back to itself through its tail, so it cannot go through
  // `make` (its tail value does not exist yet); it is written as
  // the record of thunks the emitted core uses.
  const nil = {
    head: () => Todo.make({ id: 0, title: "", completed: false }),
    tail: () => nil,
    // The emitted core tags Booleans; `make` boxes them, this one
    // is written by hand so it tags directly.
    is_nil: () => ({ $T: "True", $V: {} }),
  }
  const chain = todos.reduceRight(
    (tail, entry) => Todos.make({
      head: Todo.make(entry),
      tail,
      is_nil: false,
    }),
    nil)
  return Store.restore(store, chain, next_id, filterTag)
}

// Routing (spec): #/ all (default), #/active, #/completed.
const filterFromHash = (hash) =>
  hash === "#/active" ? "active" : hash === "#/completed" ? "completed" : "all"

// The active filter is persisted on reload; applying it is a pure
// transition, so a hash that names the current filter changes nothing.
const applyFilter = (state, filter) =>
  Filter.toName(State.filter(state)) === filter
    ? state
    : Store.set_filter(store, Filter.fromName(filter), state)

// Footer counter: number wrapped in <strong>, pluralized (spec).
const counterLabel = (n) => " " + (n === 1 ? "item" : "items") + " left"

// ---------------------------------------------------------------------------
// Rules: thin adapters over the compiled Store capability. Each
// takes ordinary multi-argument calls and returns a new state or a
// derived view; none touches the DOM or storage.
// ---------------------------------------------------------------------------

const add = (state, title) => Store.add(store, title, state)
const toggle = (state, id) => Store.toggle(store, id, state)
const toggleAll = (state) => Store.toggle_all(store, state)
const edit = (state, id, title) => Store.edit(store, id, title, state)
const remove = (state, id) => Store.remove(store, id, state)
const clearCompleted = (state) => Store.clear_completed(store, state)
const setFilter = (state, filter) => Store.set_filter(store, Filter.fromName(filter), state)
const visibleEntries = (state) => Todos.toArray(Store.visible(store, state))
const activeCount = (state) => Store.active_count(store, state)
const completedCount = (state) => Store.completed_count(store, state)
const allCompleted = (state) => Store.all_completed(store, state)
const hasTodos = (state) => !Todos.is_nil(state.todos())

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
  node.setAttribute("aria-label", text + " " + Todo.title(entry))
  return node
}

const toggleCheckbox = (entry, dispatch) => {
  const check = labelled(el("input", "toggle"), entry, "Toggle")
  check.type = "checkbox"
  check.checked = Todo.completed(entry)
  check.onchange = () => dispatch(toggle(state, Todo.id(entry)))
  return check
}

const titleLabel = (entry) => {
  const label = el("label", "todo-text")
  label.textContent = Todo.title(entry)
  return label
}

const destroyButton = (entry, dispatch) => {
  const del = labelled(el("button", "destroy"), entry, "Delete")
  del.textContent = "×"
  del.onclick = () => dispatch(remove(state, Todo.id(entry)))
  return del
}

const editInput = (entry) => {
  const input = el("input", "edit")
  input.type = "text"
  input.value = Todo.title(entry)
  return input
}

const todoItem = (entry, dispatch) => {
  const item = el("li")
  if (Todo.completed(entry)) item.className = "completed"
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
    a.classList.toggle("selected", a.dataset.filter === Filter.toName(State.filter(state)))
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
  return title ? edit(state, Todo.id(entry), title) : remove(state, Todo.id(entry))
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
  const restored = saved ? fromJson(saved) : null
  return applyFilter(restored || rules.empty_state, filterFromHash(location.hash))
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
