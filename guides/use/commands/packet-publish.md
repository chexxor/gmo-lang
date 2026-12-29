---
languages: EYG, GMO
name: eyg packet publish
description: extend a packet record
group: Tooling
order: 286
---

# `eyg packet publish`

Publishing extends a packet record chain: the sequence bumps, releases append, and the chain is re-verified first. This page exists because publish is not a copy — it is an extension of a signed history.

## Usage

```text
  packet publish <name>
                        extend the record: seq bumps, releases append, the
                        chain is re-verified first, and the new record is
                        placed at --directory as above
```

## Example

```sh
eyg packet publish demo
```

## See also

- [guides/use/packages.md](/guides/packages)
