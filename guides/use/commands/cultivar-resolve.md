---
name: eyg cultivar resolve
description: first contact with a cultivar record
group: Tooling
order: 289
---

# `eyg cultivar resolve`

`resolve` is first contact with a name: pin its fingerprint or key out of band, and later resolves move the pin only with `--force`. This page exists because the first contact is the one that sets the trust anchor.

## Usage

```text
  cultivar resolve <name>
                        first contact with a name's record: --directory
                        <origin> plus --fingerprint <fp> (the key fingerprint
                        was told out of band) or --key <pubkey>; the pin lands,
                        and a later resolve moves it only with --force
```

## Example

```sh
eyg cultivar resolve demo
```

## See also

- [guides/use/packages.md](../packages.md)
