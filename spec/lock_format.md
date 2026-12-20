# The lockfile

This file freezes the format decisions for the EYG lockfile: what it records,
the shape its bytes take, the rules a reader enforces before trusting a pin,
and the merge driver's contract. It is spec-only at the freeze; `loam/lock`
(the format module), `eyg lock` (generate / verify / merge) and the lock tier
of `execute.State` implement these rules in M1.75.

A lockfile is the project's answer to the question "which modules did these
names resolve to, and who vouched for it". It is written once, committed, and
read by every run that follows - so its rules are the rules of a committed
artifact: deterministic bytes, refused typos, and conflicts named rather than
resolved silently.

## What it records

- **Root CIDs only.** The lockfile records the CIDs of the modules the
  project's direct `@name` references resolve to. The transitive closure is
  not recorded: a pinned root's own references are content-addressed and
  verify themselves on read, so the closure follows from the CIDs.
- **Direct `@name` references only.** A `Version` reference names a release
  the lockfile does not carry (opaque version tokens are M3.5's), and a
  `Content` reference already IS a CID. `eyg lock` collects the bare names
  and pins each.
- **Provenance with every pin.** Each entry says which tier vouched for the
  resolution: `"local"` (the local record registry) or `"hub"` (the hub's
  latest release at lock time). M2 widens `record` to the signed record's
  authority; the field exists from v1 so the format does not change when
  that lands.

## The format

The spec tag is `eyg/lock/1`. The file is JSON - the ecosystem's format;
records and bundles are JSON, and no TOML dependency exists in the workspace:

```json
{
  "spec": "eyg/lock/1",
  "entries": [
    {"name": "hello", "cid": "baguqeera…", "record": "local"}
  ]
}
```

- **Entries are sorted by name** in the file. Sorted output is what makes
  the merge driver's union deterministic, and what lets a reader diff two
  lockfiles line by line.
- **`name`** is a bare package name - the name after `@`. A name that could
  walk out of a directory (`/`, `\`, `..`, empty) is refused before it is
  written or read: the same rules the record registry enforces.
- **`cid`** is a CID. A string that is not one is refused, not dropped.
- **`record`** is `"local"` or `"hub"` in v1. Any other value is refused:
  the provenance is the entry's claim about who vouched for it, and an
  unknown claim is not a pin.
- **A duplicate name is refused.** Two pins for one name are two answers;
  the file says neither.

A reader parses the whole file or none of it: an unknown spec tag, a
duplicate name, a walking name, a non-CID, an unknown provenance - each is
a named error, and a typo must not silently drop a pin.

## Lookup

A run that loads a lockfile resolves a `@name` reference through the lock
**before** the record registry and the hub: the pinned CID resolves through
the ordinary path any CID does - the block store first, the hub after. A
name the lockfile does not pin follows the records/hub path as before; a pin
covers only the name it names.

The lockfile is loaded from beside the entry source - a file's directory for
a file input, the working directory for an inline source. v1 performs no
upward search to a project root.

## The merge driver

`eyg lock --merge <base> <ours> <theirs>` is the git merge driver
(`.gitattributes`: `eyg.lock merge=eyg-lock`; git config
`merge.eyg-lock.driver`: `eyg lock --merge %O %A %B`). The contract:

- The merge is the **union of ours and theirs by name**. A name both sides
  pin to the same CID keeps one entry; a name only one side pins is added.
- A name both sides pin to **different CIDs** is a conflict: the driver
  names the name, exits non-zero, and the reader resolves the pins by hand.
  The file is left as git leaves it (ours), marked conflicted.
- **The base is not consulted.** v1 has no deletions and no updates: a pin
  in the base that neither side touched survives because both sides carry
  it. The base is still read - a base that is not a lockfile is a broken
  merge state - except when it is empty, which is what git hands when the
  lockfile was added on both sides of the merge.
- The result is written to **ours** (`%A`), the git convention.

When M2 adds updates, the merge grows a three-way form that consults the
base; until then the union is the whole semantics, and conflicts are
rare because independent additions are the common case.

## What v1 does not do

- **No deletions and no updates.** Removing a reference leaves its pin
  behind until the lockfile is regenerated; changing what a name resolves to
  is a regeneration, not an edit. `eyg lock --verify` names the drift.
- **No upward search.** The lockfile is the entry source's directory only.
- **Regeneration re-resolves.** `eyg lock <src>` resolves every name from
  records and the hub; it does not preserve an existing lockfile's pins.
  A refresh is a refresh.

## Reserved: v1.1 - detection, record identity, and the vouching anchor

One reservation, recorded now and landing as one change (plan H9(c):
format cost is cheap today, breaking later). A lockfile v1.1 carries the
two facts v1's coherence checks rely on but the file does not record,
plus the vouching anchor added by operator decision 2026-12-16
(`.ai-work/package-manager/NS-AUDIT-escalations.md`, decision 9):

- **Per-pin `(recordCID, issuer)`.** A pin vouched by a local record names
  the record's CID and the record's issuer. `eyg lock --verify` refuses a
  re-point today by reading the live registry (H9(b): the record under a
  token now names a different CID, and the pin is named as a re-point -
  the record-pin check reads the record the pin vouched by, not just the
  CIDs). With the record's identity in the file, the check is
  self-contained: a record re-pointed, replaced or deleted under the same
  token is caught by the pin itself, and the vouching is auditable
  without the registry. The rule this field makes permanent: a token
  re-pointed at a different CID with a valid record must not pass
  verification.
- **The detection field.** The lockfile records that `eyg lock` ran the
  closure coherence walk - one CID per name across the whole closure -
  and found it coherent. A reader (CI, `eyg upgrade`) can tell a lockfile
  locked without the check from one locked with it. The field's exact name
  and shape are the landing implementation's; the constraint is the
  additive rule below.
- **The vouching anchor kind and locator.** Per pin, the lockfile records
  which anchor kind vouched it and where: `anchor: "dns-txt" | "well-known"
  | "git" | "lockfile"`, `locator: string`. `eyg lock` writes what the pin
  (or the resolution) consulted; `eyg lock --verify` re-checks through the
  same kind and reports `anchor-kind-mismatch` when the vouching path is
  gone (a DNS TXT removed, a well-known file deleted). Without this field
  a pin carrying `(recordCID, issuer)` detects a re-point but not the loss
  of the vouching path; with it, `--offline` state names the tier it fell
  back to, and the vouching is auditable end to end.

The landing rule is the `iface` extension rule: the fields are additive,
a reader that knows nothing of them parses the file ignoring them, and a
lockfile without them is not broken - it simply carries no record identity,
no detection stamp, and no vouching anchor yet. Backtracking and constraint propagation (T1's
solver) stay parked and T1's trigger is unchanged; this reservation is the
format half of the detection half H9 landed, so the solver never needs a
breaking format change.