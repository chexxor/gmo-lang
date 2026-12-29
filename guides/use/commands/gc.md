---
languages: EYG, GMO
name: eyg gc
description: collect the block store
group: Tooling
order: 291
---

# `eyg gc`

`gc` reclaims block-store space without losing anything a lockfile, record, or attestation still reaches. This page exists because the dry-run default is the safety contract.

## Usage

```text
  gc [--sweep]           collect the block store: mark from the lockfile, the
                        record registry, the release CIDs name-records pin and
                        kept attestations; dry-run (report only) unless --sweep
```

## Example

```sh
eyg gc
```
