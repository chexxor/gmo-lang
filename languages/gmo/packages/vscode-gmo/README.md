# GMO for VS Code / VS Codium

Syntax highlighting for GMO, the forked EYG dialect, on `.gmo` files.
Includes fenced `gmo` blocks in Markdown.

GMO's surface syntax is EYG's plus `extern`/`todo`, `b"..."` binary
strings and `"""` string blocks, so this grammar is the EYG grammar
with those additions. GMO programs are usually `.eyg` files — those are
highlighted by the [EYG extension](../vscode-eyg), which you can install
alongside this one. To highlight `.eyg` files with the GMO grammar
instead (e.g. when only using the `gmo` binary), add to your settings:

```json
"files.associations": { "*.eyg": "gmo" }
```

## Install in VS Codium

VS Codium uses the Open VSX registry, not the Visual Studio
Marketplace, so install from a locally packaged VSIX:

```sh
cd languages/gmo/packages/vscode-gmo
npm install
npm run package
codium --install-extension ./gmo-0.1.0.vsix
```

To replace an installed build, add `--force` and run
**Developer: Reload Window**.

## Try it without installing

From the package root, with VS Codium:

```sh
codium --new-window --extensionDevelopmentPath="$PWD" examples/highlighting.gmo
```

## Development

Open the package directory as a workspace, press **F5**, or use
**Developer: Inspect Editor Tokens and Scopes** to inspect tokens.
