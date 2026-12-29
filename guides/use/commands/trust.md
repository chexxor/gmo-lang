---
languages: EYG, GMO
name: eyg trust
description: pin the key a name's records must be signed by
group: Tooling
order: 292
---

# `eyg trust`

`trust` is the known_hosts of the record tier: a name with no pin never resolves, so pinning is the moment trust is actually granted. This page exists because that refusal is the security contract.

## Usage

```text
  trust <name> <pubkey>  pin the key a name's records must be signed by -
                        the known_hosts of the record tier: <pubkey> is PEM
                        or the hex of the raw ed25519 public key bytes,
                        --from <origin> is the directory the key was seen at
                        and the one re-resolved through, --directory <kind>
                        records the directory kind (dns-txt, well-known, git)
                        the locator belongs to; a name with no pin never
                        resolves, and an existing pin refuses unless --force
                        overwrites it
  trust list             list the trusted keys
  trust --export <file>  write the whole pin set as one JSON document
  trust --import <file>  land a pin set; a name already pinned refuses the
                        import whole unless --force overwrites it
```

## Example

```sh
eyg trust list
```

## See also

- [guides/use/managing_signatories.md](/guides/managing-signatories)
