---
languages: EYG, GMO
name: eyg overlay
description: start an overlay session
group: Tooling
order: 282
---

# `eyg overlay`

An overlay session runs an EYG agent with a config file, stdin, or inline code, so the same overlay definition can be tried by hand before it is wired into a host. This page exists because overlay is experimental and its entry forms are easy to confuse with the shell's.

## Usage

```text
  overlay <file>         start an overlay session with config file
  overlay -, --stdin     start an overlay session with config from stdin
  overlay -c, --code <code>
                         start an overlay session with inline config
```

## Example

```sh
eyg overlay -c 'missing_thing'
```
