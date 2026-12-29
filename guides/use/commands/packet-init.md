---
languages: EYG, GMO
name: eyg packet init
description: sign the genesis record for a packet
group: Tooling
order: 285
---

# `eyg packet init`

A packet is a named, signed record chain for a package. `init` signs the genesis record, so a name has an owner and a first release before anything is published. This page exists because the genesis record is the trust anchor every later command re-verifies.

## Usage

```text
  packet init <name>   sign the genesis record for <name> and place it at
                        --directory <origin>; --release <token>=<cid> names a
                        release (repeat for more), --key <alias> the signatory,
                        --latest <token> what the record points at, --token-env
                        <VAR> the directory's bearer token variable (default
                        EYG_ANCHOR_TOKEN); without --directory the signed bytes
                        and the placement instructions are printed
```

## Example

```sh
eyg packet init demo
```

## See also

- [guides/use/packages.md](/guides/packages)
