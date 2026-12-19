---
name: TodoMVC in EYG
slug: todomvc
description: Build a TodoMVC-style to-do app: a pure EYG state machine compiled to JavaScript, with a native page owning rendering and storage.
group: Apps
order: 35
---

# TodoMVC in EYG

This guide builds a complete to-do app in the TodoMVC style — add,
toggle, edit, filter, clear completed, persistent across reloads.
It is the first app in the **Apps** group, and it shows the pattern
every browser app in EYG uses: **embed, don't replace**. Native
JavaScript owns the page; EYG owns the rules you can trust.

The full code is in `examples/todomvc/`:

- `todos.eyg` — the rules core, in EYG.
- `rules.js` — the compiled core (a build artifact, committed so the
  page runs without recompiling).
- `index.html` — the native host page.
- `smoke.mjs` — a headless test that drives the compiled core.

## Two languages, one app

- **Native JavaScript** owns everything around the rules: drawing the
  page, reading clicks and typing, and storing the state in
  `localStorage`. EYG has no DOM or browser-storage effect, and the
  page is ordinary web code.
- **EYG** owns the state machine. A todo is a record
  `{id, title, completed}`; the state is a record
  `{todos, next_id, filter}`. The core implements every transition
  — `add`, `toggle`, `toggle_all`, `edit`, `remove`,
  `clear_completed`, `set_filter` — plus the derived views
  `visible`, `active_count` and `completed_count`. It performs no
  effects and touches nothing.

That split is what makes the core trustworthy enough to hand to a
page: compile once, call forever, and prove it without a browser.

## The rules core

`examples/todomvc/todos.eyg` ends with the record a host evaluates
to get at the rules. The transitions are plain functions over
records and lists, built on `!fix` recursion and `!list_fold`:

```eyg
let add = (state, title) -> {
  {todos: [{id: state.next_id, title, completed: False({})}, ..state.todos],
   next_id: !int_add(state.next_id, 1), ..state}
}
```

`toggle` flips one todo's `completed`; `toggle_all` completes
everything, or un-completes everything if all are already done;
`clear_completed` drops completed todos; `visible` filters by
`state.filter` (`"all"`, `"active"`, `"completed"`). Because every
transition is pure, the same input always gives the same state —
the smoke test asserts that too.

## Compile it to JavaScript

```sh
eyg compile examples/todomvc/todos.eyg > examples/todomvc/rules.js
```

The compiled file is self-contained and evaluates to the rules
record, so getting the API is just evaluating the file's text:

```js
let todos = eval(compiledSource)
```

## Let the page call it

Three small differences between EYG and JavaScript shapes, adapted
once at the edge:

1. **EYG curries every function.** It is `todos.add(state)(title)`,
   not `todos.add(state, title)`.
2. **EYG lists are cons-pairs**, not JS arrays: `[1, 2]` is really
   `[1, [2, []]]`, and the empty list is `[]`.
3. **Booleans cross as `{$T: "True"}` / `{$T: "False"}`**.

```js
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
const add = (state, title) => todos.add(state)(title)
const visible = (state) => fromEygs(todos.visible(state))
```

After that, the page reads like ordinary native code. Every event
handler calls one EYG transition, then `commit()` persists the new
state to `localStorage` and re-renders — persistence lives on the
native side only.

## Run it

The page loads the compiled rules with `fetch`, which needs `http`,
not `file://`, so serve the folder with any static server:

```sh
cd examples/todomvc
python3 -m http.server 8000
# open http://localhost:8000
```

Add a todo, toggle it, filter, rename it by double-clicking, reload
the page — the list is still there.

## Prove it without a browser

The same integration — evaluate the compiled file's text — works
headlessly in Node, so `examples/todomvc/smoke.mjs` drives the
core directly:

```sh
node examples/todomvc/smoke.mjs
# smoke ok: the EYG to-do core behaves
```

It covers add, toggle, toggle-all, edit, remove, clear-completed,
filters, counts, and purity. Run it after every change to the core.

## Where next

The same hybrid pattern, with a different shape of rules, is the
Higher-or-Lower game in `guides/embedding_in_browser.md`. The
next apps in this group — the file organizer, the JSON config
validator and the GitHub repo inspector — are CLIs, where the
effects live in the program itself instead of the host.
