// Native host for the TodoMVC EYG app. The page, DOM, events and
// localStorage live here; the state machine lives in todos.eyg,
// compiled to rules.js. Serve the folder over http (fetch needs
// http, not file://).
//
// Spec: https://github.com/tastejs/todomvc/blob/master/app-spec.md
// Persistence key follows the spec format `todos-[framework]`.
const STORAGE_KEY = "todos-eyg"

let rules = null
let state = null

fetch("rules.js")
  .then((r) => r.text())
  .then((src) => {
    rules = eval(src)
    // EYG curries every function, lists are cons-pairs, and
    // booleans cross as {$T: "True"} / {$T: "False"}. Adapt once
    // at the edge so the page below reads like native code.
    const toEygs = (xs) => xs.reduceRight((tail, x) => [x, tail], [])
    const fromEygs = (xs) => {
      const out = []
      let node = xs
      while (Array.isArray(node) && node.length === 2) {
        out.push(node[0])
        node = node[1]
      }
      return out
    }
    const isDone = (entry) => entry.completed.$T === "True"
    const toJson = (s) => JSON.stringify({
      todos: fromEygs(s.todos).map((t) => ({
        id: t.id, title: t.title, completed: isDone(t),
      })),
      next_id: s.next_id,
      filter: s.filter,
    })
    const fromJson = (text) => {
      const saved = JSON.parse(text)
      return {
        todos: toEygs(saved.todos.map((t) => ({
          id: t.id, title: t.title,
          completed: t.completed ? { $T: "True", $V: {} } : { $T: "False", $V: {} },
        }))),
        next_id: saved.next_id,
        filter: saved.filter,
      }
    }
    const add = (s, title) => rules.add(s)(title)
    const toggle = (s, id) => rules.toggle(s)(id)
    const toggle_all = (s) => rules.toggle_all(s)
    const edit = (s, id, title) => rules.edit(s)(id)(title)
    const remove = (s, id) => rules.remove(s)(id)
    const clear_completed = (s) => rules.clear_completed(s)
    const set_filter = (s, filter) => rules.set_filter(s)(filter)
    const visible = (s) => fromEygs(rules.visible(s))
    const active_count = (s) => rules.active_count(s)
    const completed_count = (s) => rules.completed_count(s)
    const all_completed = (s) =>
      fromEygs(s.todos).length > 0 && fromEygs(s.todos).every(isDone)

    const mainEl = document.getElementById("main")
    const footerEl = document.getElementById("footer")
    const listEl = document.getElementById("todo-list")
    const toggleAllEl = document.getElementById("toggle-all")
    const clearEl = document.getElementById("clear-completed")
    const footerCountEl = document.getElementById("todo-count")
    const newTodoEl = document.getElementById("new-todo")

    // Persistence lives on the native side only; EYG never touches
    // localStorage. Editing mode is never persisted.
    function commit() {
      localStorage.setItem(STORAGE_KEY, toJson(state))
      render()
    }

    function render() {
      // No todos: hide #main and #footer (spec).
      const hasTodos = fromEygs(state.todos).length > 0
      mainEl.hidden = !hasTodos
      footerEl.hidden = !hasTodos
      // Clear completed is hidden when there are no completed todos.
      clearEl.hidden = completed_count(state) === 0

      toggleAllEl.checked = all_completed(state)

      listEl.textContent = ""
      for (const entry of visible(state)) {
        const li = document.createElement("li")
        if (isDone(entry)) li.className = "completed"

        const view = document.createElement("div")
        view.className = "view"
        const check = document.createElement("input")
        check.type = "checkbox"
        check.className = "toggle"
        check.checked = isDone(entry)
        check.setAttribute("aria-label", "Toggle " + entry.title)
        check.onchange = () => { state = toggle(state, entry.id); commit() }
        const label = document.createElement("label")
        label.className = "todo-text"
        label.textContent = entry.title
        label.ondblclick = () => startEditing(li, entry)
        const del = document.createElement("button")
        del.className = "destroy"
        del.textContent = "×"
        del.setAttribute("aria-label", "Delete " + entry.title)
        del.onclick = () => { state = remove(state, entry.id); commit() }
        view.append(check, label, del)

        const editInput = document.createElement("input")
        editInput.className = "edit"
        editInput.type = "text"
        editInput.value = entry.title

        li.append(view, editInput)
        listEl.appendChild(li)
      }

      // Counter: number wrapped in <strong>, pluralized (spec).
      const n = active_count(state)
      footerCountEl.textContent = ""
      const strong = document.createElement("strong")
      strong.textContent = String(n)
      footerCountEl.append(strong, document.createTextNode(" " + (n === 1 ? "item" : "items") + " left"))

      document.querySelectorAll(".filters a").forEach((a) => {
        a.classList.toggle("selected", a.dataset.filter === state.filter)
      })
    }

    function startEditing(li, entry) {
      li.classList.add("editing")
      const editInput = li.querySelector(".edit")
      editInput.focus()
      editInput.select()
      let settled = false
      const settle = (save) => {
        if (settled) return
        settled = true
        if (save) {
          const title = editInput.value.trim()
          // Trim, then check not empty; empty destroys the todo.
          state = title ? edit(state, entry.id, title) : remove(state, entry.id)
        }
        // Escape discards: no transition, just re-render.
        commit()
      }
      editInput.onblur = () => settle(true)
      editInput.onkeydown = (e) => {
        if (e.key === "Enter") editInput.blur()
        if (e.key === "Escape") settle(false)
      }
    }

    // Routing (spec): #/ all (default), #/active, #/completed.
    // Filtered views filter on a model level via the EYG core, and
    // the active filter is persisted on reload.
    function routeFromHash() {
      const hash = location.hash
      const filter = hash === "#/active" ? "active"
        : hash === "#/completed" ? "completed" : "all"
      if (state.filter !== filter) state = set_filter(state, filter)
      return state
    }

    const saved = localStorage.getItem(STORAGE_KEY)
    state = saved ? fromJson(saved) : rules.empty_state
    state = routeFromHash()
    window.addEventListener("hashchange", () => { state = routeFromHash(); commit() })

    document.querySelectorAll(".filters a").forEach((a) => {
      a.onclick = () => { location.hash = "#/" + a.dataset.filter }
    })
    toggleAllEl.onchange = () => { state = toggle_all(state); commit() }
    clearEl.onclick = () => { state = clear_completed(state); commit() }
    newTodoEl.onkeydown = (e) => {
      if (e.key !== "Enter") return
      const title = newTodoEl.value.trim()
      if (!title) return
      state = add(state, title)
      newTodoEl.value = ""
      commit()
    }
    render()
  })
