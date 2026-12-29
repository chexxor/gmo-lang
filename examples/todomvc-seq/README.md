# TodoMVC in SEQ

A TodoMVC-style to-do app built the SEQ way: the state machine is a
pure SEQ program (`todos.seq`) compiled to JavaScript (`rules.js`);
the native page (`index.html`, `js/app.js`, `css/app.css`) owns
rendering, input, routing and `localStorage`. It is the SEQ
counterpart of [`examples/todomvc`](../todomvc), built on the
[`seq` compiler](../../languages/seq/packages/seq_compiler).

The rules are one codata capability (`Store`) whose methods are the
transitions; `Todo` and `State` are codata interfaces too, because
SEQ type annotations cannot name record types — only infer them from
literals. The page adapts at the edge through generated bindings:
`js/bindings.js` (`seq js --bindings`) provides uncurried,
unboxed accessors derived from the declarations, so `js/app.js`
never curries a call, passes a dummy `{}` argument, checks a
`{$T: ...}` tag, or hand-walks the `Todos` linked list.

## Run

```sh
cd examples/todomvc-seq
python3 -m http.server 8000
# open http://localhost:8000
```

No build step beyond compiling the core once:

```sh
cd languages/seq/packages/seq_compiler
node bin/seq.mjs js --out ../../../../examples/todomvc-seq/rules.js \
  --bindings ../../../../examples/todomvc-seq/js/bindings.js \
  ../../../../examples/todomvc-seq/todos.seq
```

Regenerate both files when `todos.seq` changes; `js/bindings.js`
is generated, not hand-written.

## Test without a browser

```sh
node examples/todomvc-seq/smoke.mjs
```

Drives the compiled rules core headlessly: every transition, the
derived views, filter visibility, `restore`, and purity.

## Test in a browser

```sh
cd examples/todomvc-seq
npm install   # dev-only: playwright, for the browser smoke test
node browser-smoke.mjs
```

Serves the app over HTTP and drives headless Chromium through the
spec: add/toggle/mark-all/edit (save, Escape, empty-destroys),
routing, persistence across reload, clear-completed visibility,
and no page errors.

## Spec conformance

Follows the [TodoMVC application specification](https://github.com/tastejs/todomvc/blob/master/app-spec.md):

- **No todos**: `#main` and `#footer` hidden when empty.
- **New todo**: Enter creates, input trimmed and checked non-empty,
  input cleared, focused with `autofocus`.
- **Mark all as complete**: toggles all to the same state, cleared
  after Clear completed, and checked when all items are checked.
- **Item**: checkbox toggles `completed` and the `completed` class;
  double-click on the label starts editing; hover shows `.destroy`.
- **Editing**: input focused and selected; saved on blur and Enter,
  trimmed, empty destroys; Escape discards.
- **Counter**: active count wrapped in `<strong>`, pluralized
  (`0 items`, `1 item`, `2 items`).
- **Clear completed**: removes completed todos; hidden when none
  are completed.
- **Persistence**: `localStorage` under `todos-seq`, shape
  `{"todos":[{"id","title","completed"}], "next_id", "filter"}`;
  editing mode is never persisted.
- **Routing**: `#/`, `#/active`, `#/completed`; list filtered on
  the model level, `selected` class toggled, active filter
  persisted on reload.

Intentional deviations, because this is a SEQ example, not a
framework entry:

- No `package.json` / `todomvc-common` / `todomvc-app-css` npm step
  for the app itself — dependency-free static files, with
  `css/app.css` providing the template look locally. `package.json`
  exists only to install Playwright for `browser-smoke.mjs`.
- JSON encode/decode lives in the host (`js/app.js`), not the
  rules core: SEQ has no string-concatenation builtin. The host
  validates the storage shape and rebuilds a `Todos` codata value
  for `store.restore`.
- Function types cannot be parenthesized in SEQ annotations, so
  `map_todos`/`filter_todos`/`count_if` take `TodoFn`/`Pred` data
  wrappers instead of `(Todo -> Todo)`-style annotations.
