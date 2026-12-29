// Native host for the TodoMVC SEQ app. The page, DOM, events, JSON
// and localStorage live here; the state machine lives in todos.seq,
// compiled to rules.js with `seq js` (see README.md).
// rules.js is a plain script: fetching its text and evaluating it
// returns its last expression, the { store, empty_state } record —
// the examples/embedding_in_browser integration.
//
// Spec: https://github.com/tastejs/todomvc/blob/master/app-spec.md
// Persistence key follows the spec format `todos-[framework]`.
const STORAGE_KEY = "todos-seq"

const rules = await fetch("rules.js").then((r) => r.text()).then((src) => eval(src))
const store = rules.store

// ---------------------------------------------------------------------------
// Pure helpers: SEQ values -> native values, and small decisions.
// No DOM, no storage, no mutation of their arguments.
// ---------------------------------------------------------------------------

// SEQ codata methods are one-argument functions (the dummy `Unit`
// argument keeps them lazy); the emitted JS passes `{}` at call
// sites. Booleans are {$T: "True"} / {$T: "False"} tags.
const TRUE = { $T: "True", $V: {} }
const FALSE = { $T: "False", $V: {} }
const isTrue = (value) => value.$T === "True"
const done = (todo) => isTrue(todo.completed({}))
const todoId = (todo) => todo.id({})
const todoTitle = (todo) => todo.title({})

// A Todos value is a linked list of codata values; walk it like
// EYG's cons-pairs, not JS arrays.
const todosOf = (state) => {
  const out = []
  let node = state.todos({})
  while (!isTrue(node.is_nil({}))) {
    out.push(node.head({}))
    node = node.tail({})
  }
  return out
}

// JSON lives in the host: SEQ has no string-concatenation builtin,
// so the storage shape is built and validated here, exactly like
// examples/todomvc keeps its FFI host beside the core. The shape
// is {"todos":[{"id":1,"title":"...","completed":true}],"next_id":2,
// "filter":"all"}; anything that is not exactly that shape is
// rejected, falling back to empty_state.
const FILTER_TAG = { all: "All", active: "Active", completed: "Completed" }
const FILTER_NAME = Object.fromEntries(
  Object.entries(FILTER_TAG).map(([name, tag]) => [tag, name]))

const toJson = (state) =>
  JSON.stringify({
    todos: todosOf(state).map((todo) => ({
      id: todoId(todo),
      title: todoTitle(todo),
      completed: done(todo),
    })),
    next_id: state.next_id({}),
    filter: FILTER_NAME[state.filter({}).$T],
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
  if (!(filter in FILTER_TAG)) return null
  if (!todos.every((entry) =>
    entry && typeof entry === "object" && !Array.isArray(entry) &&
    Number.isSafeInteger(entry.id) && entry.id >= 1 &&
    typeof entry.title === "string" &&
    typeof entry.completed === "boolean")) return null
  // Rebuild a Todos codata value in JS — the emitted shape is a
  // plain object of one-argument functions, so a host-built value is
  // indistinguishable from a SEQ-built one.
  const nil = {
    head: () => makeTodo({ id: 0, title: "", completed: false }),
    tail: () => nil,
    is_nil: () => TRUE,
  }
  const chain = todos.reduceRight(
    (tail, entry) => ({
      head: () => makeTodo(entry),
      tail: () => tail,
      is_nil: () => FALSE,
    }),
    nil)
  return store.restore(chain)(next_id)({ $T: FILTER_TAG[filter], $V: {} })
}

const makeTodo = (entry) => ({
  id: () => entry.id,
  title: () => entry.title,
  completed: () => (entry.completed ? TRUE : FALSE),
})

// Routing (spec): #/ all (default), #/active, #/completed.
const filterFromHash = (hash) =>
  hash === "#/active" ? "active" : hash === "#/completed" ? "completed" : "all"

// The active filter is persisted on reload; applying it is a pure
// transition, so a hash that names the current filter changes nothing.
const applyFilter = (state, filter) =>
  state.filter({}).$T === FILTER_TAG[filter]
    ? state
    : store.set_filter({ $T: FILTER_TAG[filter], $V: {} })(state)

// Footer counter: number wrapped in <strong>, pluralized (spec).
const counterLabel = (n) => " " + (n === 1 ? "item" : "items") + " left"

// ---------------------------------------------------------------------------
// Rules: thin adapters over the compiled Store capability. Each
// takes ordinary multi-argument calls (the emitted functions are
// curried, so the adapter applies them one at a time). Each returns
// a new state or a derived view; none touches the DOM or storage.
// ---------------------------------------------------------------------------

const add = (state, title) => store.add(title)(state)
const toggle = (state, id) => store.toggle(id)(state)
const toggleAll = (state) => store.toggle_all(state)
const edit = (state, id, title) => store.edit(id)(title)(state)
const remove = (state, id) => store.remove(id)(state)
const clearCompleted = (state) => store.clear_completed(state)
const setFilter = (state, filter) => store.set_filter({ $T: FILTER_TAG[filter], $V: {} })(state)
const visibleEntries = (state) => {
  const out = []
  let node = store.visible(state)
  while (!isTrue(node.is_nil({}))) {
    out.push(node.head({}))
    node = node.tail({})
  }
  return out
}
const activeCount = (state) => store.active_count(state)
const completedCount = (state) => store.completed_count(state)
const allCompleted = (state) => isTrue(store.all_completed(state))
const hasTodos = (state) => !isTrue(state.todos({}).is_nil({}))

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
  node.setAttribute("aria-label", text + " " + todoTitle(entry))
  return node
}

const toggleCheckbox = (entry, dispatch) => {
  const check = labelled(el("input", "toggle"), entry, "Toggle")
  check.type = "checkbox"
  check.checked = done(entry)
  check.onchange = () => dispatch(toggle(state, todoId(entry)))
  return check
}

const titleLabel = (entry) => {
  const label = el("label", "todo-text")
  label.textContent = todoTitle(entry)
  return label
}

const destroyButton = (entry, dispatch) => {
  const del = labelled(el("button", "destroy"), entry, "Delete")
  del.textContent = "×"
  del.onclick = () => dispatch(remove(state, todoId(entry)))
  return del
}

const editInput = (entry) => {
  const input = el("input", "edit")
  input.type = "text"
  input.value = todoTitle(entry)
  return input
}

const todoItem = (entry, dispatch) => {
  const item = el("li")
  if (done(entry)) item.className = "completed"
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
    a.classList.toggle("selected", a.dataset.filter === FILTER_NAME[state.filter({}).$T])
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
  return title ? edit(state, todoId(entry), title) : remove(state, todoId(entry))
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
