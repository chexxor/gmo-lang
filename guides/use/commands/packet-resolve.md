---
languages: EYG, GMO
name: eyg packet resolve
description: first contact with a packet record
group: Tooling
order: 289
---

# `eyg packet resolve`

`resolve` is first contact with a name: pin its fingerprint or key out of band, and later resolves move the pin only with `--force`. This page exists because the first contact is the one that sets the trust anchor.

## Usage

```text
  packet resolve <name>
                        first contact with a name's record: --directory
                        <origin> plus --fingerprint <fp> (the key fingerprint
                        was told out of band) or --key <pubkey>; the pin lands,
                        and a later resolve moves it only with --force
```

## Example

```sh
eyg packet resolve demo
```

## See also

- [guides/use/packages.md](/guides/packages)
