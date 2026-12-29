---
languages: EYG, GMO
name: eyg packet show
description: render a local packet record chain
group: Tooling
order: 287
---

# `eyg packet show`

`show` renders the local record chain and re-verifies every link and signature against the local store. This page exists because a record you cannot inspect is a record you cannot trust.

## Usage

```text
  packet show <name>   render the local record chain, re-verifying every
                        link and every signature against the local store
```

## Example

```sh
eyg packet show demo
```

## See also

- [guides/use/packages.md](/guides/packages)
