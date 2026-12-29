---
languages: EYG, GMO
name: eyg tui
description: start the tui
group: Tooling
order: 281
---

# `eyg tui`

The TUI is the visual front door to the same shell: browse, edit and evaluate EYG in a terminal UI instead of at a prompt. This page exists because the TUI is otherwise only reachable by running it.

## Usage

```text
  tui                    start the tui
  tui <file>             start a tui with the file as shell config
  tui #<mod>, @<pkg>     start a tui with a module or package as shell config
  tui -, --stdin         start a tui with stdin as shell config
  tui -c, --code <code>  start a tui with inline shell config
```

## Example

```sh
eyg tui -c 'missing_thing'
```
