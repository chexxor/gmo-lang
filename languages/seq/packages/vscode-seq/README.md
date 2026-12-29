# vscode-seq

VS Code support for SEQ: TextMate syntax highlighting, an LSP client for
`seq lsp` (diagnostics + inlay hints), and structural editing commands
backed by the same structural core that `grout` uses.

## Commands

`package.json` contributes 11 commands, each driven by a structural
method on the `seq lsp` server:

| Command | What it does |
| --- | --- |
| `seq.selectNode` | Select the AST node at the cursor |
| `seq.selectParent` | Widen the selection to the parent node |
| `seq.selectChild` | Narrow the selection to the child under the cursor |
| `seq.clearSelection` | Clear the selection |
| `seq.wrap` | Wrap the selected node (record, or membrane-typed `let`) |
| `seq.insertSibling` | Insert a sibling above/below the selected node |
| `seq.abstract` | Abstract a selected expression into a named binding |
| `seq.insertMember` | Insert a member into the selected record |
| `seq.removeMember` | Remove a member from the selected record |
| `seq.moveUp` | Move the selected node one sibling up |
| `seq.moveDown` | Move the selected node one sibling down |

Structural refusals (e.g. wrapping an only argument, abstracting above a
`let` without a membrane annotation) arrive as JSON-RPC `-32602` and are
reported, never applied.

## Difference from vscode-eyg

The GMO `vscode-eyg` extension contributes 14 commands; this extension
contributes 11. Three are deliberately absent, each because the feature
it drives does not exist in SEQ's surface:

- **`installHandler` / `performCall`** — EYG programs surface effects
  through an effect inventory the server can enumerate and stub. SEQ
  surfaces effects as `with` capability bindings in the program text
  itself; there is no effect inventory to install handlers from.
- **`addImport`** — SEQ has no import syntax (verified in the lexer).
  Programs are single files; there is nothing to import into.
- **Go to definition** — the SEQ compiler resolves nothing across files,
  so there are no cross-file definition locations to jump to.

Everything else — selection navigation, wrapping, sibling insertion,
abstraction, member insertion/removal, sibling movement, diagnostics and
inlay hints — mirrors vscode-eyg's command set, with the same keybindings
where SEQ has the corresponding construct.

## Development

```sh
npm install
npm test        # adapter tests + TextMate tokenize harness (node --test)
```

`test/tokenize.test.js` tokenizes `examples/highlighting.seq` through the
real TextMate grammar via `vscode-textmate` + `vscode-oniguruma`, the
same engine VS Code runs, headlessly.
