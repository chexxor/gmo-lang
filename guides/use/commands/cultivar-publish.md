---
name: eyg cultivar publish
description: extend a cultivar record
group: Tooling
order: 286
---

# `eyg cultivar publish`

Publishing extends a cultivar record chain: the sequence bumps, releases append, and the chain is re-verified first. This page exists because publish is not a copy — it is an extension of a signed history.

## Usage

```text
  cultivar publish <name>
                        extend the record: seq bumps, releases append, the
                        chain is re-verified first, and the new record is
                        placed at --directory as above
```

## Example

```sh
eyg cultivar publish demo
```

## See also

- [guides/use/packages.md](../packages.md)
