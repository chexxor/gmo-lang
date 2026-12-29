---
languages: EYG, GMO
name: eyg signatory initial
description: create a signatory principal
group: Tooling
order: 294
---

# `eyg signatory initial`

A signatory is the identity that signs package releases; the hub authorises a release by its principal. `initial` creates that principal locally. This page exists because creating an identity is the step every other signatory command assumes has happened.

## Usage

```text
  signatory initial <n>  create a signatory principal called <n>
```

## Example

```sh
eyg signatory initial demo
```

## See also

- [guides/use/managing_signatories.md](/guides/managing-signatories)
