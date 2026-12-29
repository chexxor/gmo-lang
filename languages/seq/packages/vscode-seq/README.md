# SEQ for VS Code / VS Codium

Syntax highlighting for `seq`, the sequent-calculus-inspired surface
language that compiles to EYG-IR, on `.seq` files. Includes fenced
`seq` blocks in Markdown.

The grammar is derived from `src/seq/lexer.gleam` in
`../seq_compiler`: the keyword set, string escapes (`\n`, `\t`, `\"`),
integer literals, and symbol set. Note that `seq` has **no comments**
— the lexer drops only whitespace — so none are highlighted.

## Install in VS Codium

VS Codium uses the Open VSX registry, not the Visual Studio
Marketplace, so install from a locally packaged VSIX:

```sh
cd languages/seq/packages/vscode-seq
npm install
npm run package
codium --install-extension ./seq-0.1.0.vsix
```

To replace an installed build, add `--force` and run
**Developer: Reload Window**.

## Try it without installing

From the package root, with VS Codium:

```sh
codium --new-window --extensionDevelopmentPath="$PWD" examples/highlighting.seq
```

## Development

Open the package directory as a workspace, press **F5**, or use
**Developer: Inspect Editor Tokens and Scopes** to inspect tokens.
