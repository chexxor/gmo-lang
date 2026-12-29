---
languages: EYG, GMO
name: eyg shell
description: start a shell
group: Tooling
order: 280
---

# `eyg shell`

The bare `eyg` shell is where you explore EYG interactively: evaluate expressions, load a config, and keep working without writing a file first. This page exists because the shell has no other home in the guides.

## Usage

```text
  (no args)              start the shell
  shell <file>           start a shell with the file as shell config
  shell #<mod>, @<pkg>   start a shell with a module or package as shell config
  shell -, --stdin       start a shell with stdin as shell config
  shell -c, --code <code>start a shell with inline shell config
```

## Example

```sh
eyg shell -c 'missing_thing'
```
