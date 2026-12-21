# TodoMVC in EYG

A TodoMVC-style to-do app built the EYG way: the state machine is a
pure EYG program (`todos.eyg`) compiled to JavaScript (`rules.js`);
the native page (`index.html`, `js/app.js`, `css/app.css`) owns
rendering, input and `localStorage`. See
[`guides/todomvc.md`](../../guides/todomvc.md) for the full walkthrough.

## Run

```sh
cd examples/todomvc
python3 -m http.server 8000
# open http://localhost:8000
```

No build step beyond compiling the core once:

```sh
cd examples/todomvc
eyg compile --extern json_encode=./js/json_host.mjs:jsonEncode:1 --extern json_decode=./js/json_host.mjs:jsonDecode:1 --module --uncurried ./todos.eyg > rules.js
```

## Test without a browser

```sh
node examples/todomvc/smoke.mjs
```

## Spec conformance

Follows the [TodoMVC application specification](https://github.com/tastejs/todomvc/blob/master/app-spec.md):
hash routing (`#/`, `#/active`, `#/completed`), mark-all checkbox,
double-click editing (save on blur/Enter, Escape discards, empty
destroys), pluralized counter, hidden `#main`/`#footer` when empty,
hidden Clear completed when nothing is completed, persistence under
the `todos-eyg` key.

Intentional deviations, because this is an EYG example, not a
framework entry: no `package.json` / `todomvc-common` /
`todomvc-app-css` npm step — the example is dependency-free static
files, and `css/app.css` provides the template look locally.
