---
name: eyg cultivar show
description: render a local cultivar record chain
group: Tooling
order: 287
---

# `eyg cultivar show`

`show` renders the local record chain and re-verifies every link and signature against the local store. This page exists because a record you cannot inspect is a record you cannot trust.

## Usage

```text
  cultivar show <name>   render the local record chain, re-verifying every
                        link and every signature against the local store
```

## Example

```sh
eyg cultivar show demo
```

## See also

- [guides/use/packages.md](../packages.md)
