---
name: upgrade-design-decisions
description: The five trade-offs behind `eyg upgrade` that the code does not show - the iface field, the pick rule, the dormant attestation entries, the land-before-prove order, and the witness-tier offline path.
date: 2026-12-16
---

# `eyg upgrade` (W1): what was traded

`languages/gmo/packages/gleam_cli/src/eyg/cli/upgrade.gleam` documents the consult order and the
refusal taxonomy. This note records the five decisions behind it that a reader of the
code cannot see the cost of.

## 1. The interface identity rides the lockfile

A keyed package's update needs to answer "which interface does this client hold?" -
the CID the release's `accepts` list is checked against. The type serializer that
would compute that CID from a program has not landed, so the identity is supplied
once (`eyg upgrade --iface <cid>`, single-name form) and carried in the lockfile as
an optional per-entry `iface` field - an additive extension under `eyg/lock/1`: the
decoder reads an absent field as `None`, the encoder writes it only when present,
and v1 readers of the lockfile tolerate it (the record format's extension rule is the
precedent). The consumer's interface identity is stable across upgrades: a release
must keep accepting it, which is exactly the check the filter makes.

The cost: a pin written before the serializer lands needs the manual supply, and the
all-pins form refuses `--iface` (it names one pin's interface; over every pin it is
meaningless - each identity-less pin is refused and named instead).

## 2. The pick: `latest` first, else highest token by string order

The record's `latest` is chosen when it is not the current token and survives the
accepts filter; else the highest surviving token by `string.compare` descending.
Tokens are opaque strings until the M3.5 decision lands, and a numeric comparator
would be a guess at their shape - string order is deterministic, not semantic. This
supersedes `iface.choose`'s ascending tie-break (the 0.3 measurement finding) without
changing `iface.choose` itself. Both branches are tested: the latest rule in
`an_upgrade_within_accepts_moves_the_pin_test` (latest 1.5.0 over survivor 2.0.0),
the fallback in `the_pick_falls_to_the_highest_token_when_latest_is_excluded_test`
(latest 3.0.0 excluded, survivors 2.0.0/2.5.0, pick 2.5.0).

## 3. The attestation entries are named but dormant

The filter is the record's signed `accepts` list - bare CIDs, the publisher's claim.
The attestation container that would carry the `test/v1` behind that claim is not
wired into the record (the spec parks that wiring with the record-split decision), so
`accepts-without-attestation` and `issuer-not-trusted` have no trigger today: they
are the taxonomy's names for the refusals that activate when the container lands.
What the report does today is print the accepts claim's issuer - the record's signing
key - plus the line that the default `test/v1` issuer is the publisher and a third
party is a policy choice. The contract demanded the issuer be printed; the dormant
entries are named in the module doc so the taxonomy is complete rather than guessed.

## 4. Land before prove, under the record-named CID

Fetched blocks land (`store.put`) BEFORE the proof runs, under the CID the record
named them by - not under a CID recomputed from the bytes. Two reasons:

- `store.put` recomputes the CID and refuses a mismatch, so a block served under the
  wrong name never enters the store, and the pin the upgrade writes is one whose
  bytes are already verified on disk. Landing under a recomputed CID would hide the
  mismatch and write a pin that misses the store.
- the proof's own lookups (`check.prove` -> lock tier -> store) then answer from the
  store instead of a second hub round trip - the offline path needs no hub at all.

A prove failure leaves the lockfile unchanged; the landed blocks are content-addressed
and verified, so an unpinned block in the store is harmless.

## 5. Offline means the witness tier, and the witness lands with the first resolution

The record re-resolves through the locator the trust pin stores. Offline - the anchor
unreachable - the resolver's witness tier answers from the cached record and the
report prints `as of <issued> (the witness tier - every anchor fell through)`; with
no witness and no network, the refusal is the resolver's named transport failure.
One subtlety the tests pin: `eyg trust` writes the pin ALONE - the witness entry and
the record's canonical bytes land with the first `trust.resolve` (the resolver's
contract for what follows a resolution). An offline upgrade therefore needs one
online resolution first; `an_offline_upgrade_from_a_store_carried_release_works_test`
runs that step explicitly before cutting the network.