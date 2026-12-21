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
- `index.html`, `js/app.js`, `css/app.css` — the native host page,
  split the way the TodoMVC template recommends.
- `smoke.mjs` — a headless test that drives the compiled core.
- `README.md` — run/test instructions and spec deviations.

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

`examples/todomvc/todos.eyg` ends with the record a host imports
to get at the rules. The transitions are plain functions over
records and lists, using only named functions imported from the
`pantry` package — no `!builtin` appears in the file:

```eyg
let pantry = import "../../eyg_packages/pantry/index.eyg"
let {integer, list, boolean, equality} = pantry

let add = (state, title) -> {
  {todos: [{id: state.next_id, title, completed: False({})}, ..state.todos],
   next_id: integer.add(state.next_id, 1), ..state}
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
cd examples/todomvc
eyg compile --extern json_encode=./js/json_host.mjs:jsonEncode:1 \
  --extern json_decode=./js/json_host.mjs:jsonDecode:1 \
  --module --uncurried ./todos.eyg > rules.js
```

The JSON persistence functions are `extern ffi` in `todos.eyg`; the
`--extern` answers link them at compile time to the host module
`js/json_host.mjs`, which owns JSON syntax and shape validation.
Which filters exist is a business rule, so `decode_state` checks it
in the EYG core rather than trusting the host.
The compiled file is a self-contained ES module whose default
export is the rules record, so getting the API is an import:

```js
import rules from "./rules.js"
```

## Let the page call it

Three small differences between EYG and JavaScript shapes, adapted
once at the edge:

Two differences between EYG and JavaScript shapes remain, adapted
once at the edge. The third — EYG currying — is removed by
`--uncurried`, which wraps every multi-argument field of the final
record as `(...args) => f(args[0])(args[1])...`, so the host calls
`rules.add(state, title)` like any other function:

1. **EYG lists are cons-pairs**, not JS arrays: `[1, 2]` is really
   `[1, [2, []]]`, and the empty list is `[]`.
2. **Booleans cross as `{$T: "True"}` / `{$T: "False"}`**.

```js
const fromEygs = (xs) => {
  const out = []
  let node = xs
  while (Array.isArray(node) && node.length === 2) {
    out.push(node[0])
    node = node[1]
  }
  return out
}
const add = (s, title) => rules.add(s, title)
const visible = (s) => fromEygs(rules.visible(s))
```

After that, the page reads like ordinary native code. Every event
handler calls one EYG transition, then `commit()` persists the new
state to `localStorage` and re-renders — persistence lives on the
native side only.

## Run it

The page imports the compiled module, which needs `http`, not
`file://`, so serve the folder with any static server:

```sh
cd examples/todomvc
python3 -m http.server 8081
# open http://localhost:8081
```

Add a todo, toggle it, filter, rename it by double-clicking, reload
the page — the list is still there.

## Prove it without a browser

The same integration — import the compiled module — works
headlessly in Node, so `examples/todomvc/smoke.mjs` drives the
core directly:

```sh
node examples/todomvc/smoke.mjs
# smoke ok: the EYG to-do core behaves
```

It covers add, toggle, toggle-all, edit, remove, clear-completed,
filters, counts, and purity. Run it after every change to the core.

## TodoMVC spec conformance

This app follows the [TodoMVC application specification](https://github.com/tastejs/todomvc/blob/master/app-spec.md):

- **Routing**: `#/` (all, default), `#/active`, `#/completed`.
  Filters are links; the selected one gets the `selected` class,
  and the active filter is persisted with the state.
- **Mark all**: a checkbox reflecting whether every todo is
  completed, updated whenever a single todo changes.
- **Items**: checkbox toggles `completed` and the `completed` class;
  double-clicking the label enters `.editing` mode; the remove
  button (`.destroy`) appears on hover.
- **Editing**: input is focused on entry; save on blur and Enter;
  Escape discards; the title is trimmed, and an empty title
  destroys the todo instead of saving it.
- **Counter**: the active count is wrapped in `<strong>` and
  pluralized (`1 item`, `2 items`).
- **Visibility**: `#main` and `#footer` are hidden when there are
  no todos; Clear completed is hidden when nothing is completed.
- **Persistence**: `localStorage` under the `todos-eyg` key, with
  items as `{id, title, completed}`; editing mode is never saved.
- **New todo**: the input is `autofocus`ed; Enter trims and
  ignores empty input.

Two intentional deviations, because this is an EYG example rather
than a framework entry: there is no `package.json` / npm step
(`todomvc-common`, `todomvc-app-css` are not used — `css/app.css`
is local), and the app is dependency-free static files served by
any http server.

## Where next

The same hybrid pattern, with a different shape of rules, is the
Higher-or-Lower game in `guides/embedding_in_browser.md`. The
next apps in this group — the file organizer, the JSON config
validator and the GitHub repo inspector — are CLIs, where the
effects live in the program itself instead of the host.
