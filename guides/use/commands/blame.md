---
languages: EYG, GMO
name: eyg blame
description: attribute a name's supersession chain
group: Tooling
order: 290
---

# `eyg blame`

`blame` answers who superseded a packet record and when, from the chain itself. This page exists because authorship metadata is a hint, not a signature, and the chain is the only evidence.

## Usage

```text
  blame <name>           attribute a name's supersession chain: every record
                        that superseded the last, each naming its signer -
                        authorship metadata is a hint, not a signature; blocks
                        carry no authorship
```

## Example

```sh
eyg blame demo
```
