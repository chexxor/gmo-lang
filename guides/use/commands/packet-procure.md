---
languages: EYG, GMO
name: eyg packet procure
description: resolve a name and land its module in the store
group: Tooling
order: 288
---

# `eyg packet procure`

`procure` resolves a name from the directory and lands its verified module in the block store, so later `eyg eval @<name>` runs offline. This page exists because procurement is the boundary between the network and the local store.

## Usage

```text
  packet procure <name>
                        resolve a name from the directory and land its module
                        in the block store, verified; a later `eyg eval @<name>`
                        resolves offline from the store
```

## Example

```sh
eyg packet procure demo
```

## See also

- [guides/use/packages.md](/guides/packages)
