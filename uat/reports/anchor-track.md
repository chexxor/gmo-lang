# Anchor/record-track transcript

2026-12-17, worktree `/home/chexxor/Git/eyg-pkg-mgr` @ 99ac6ff5 plus this
session's changes, CLI `languages/gmo/packages/gleam_cli/dist/eyg-pkg-mgr` (built from
this branch, reports `eyg "dev"`). Three machines, each an isolated `HOME`
dir under `/tmp`:

- the publisher, `HOME_A` = `/tmp/eyg-uat-sample-a` - holds the `publisher`
  signatory (a named ed25519 signing principal: a key pair plus the alias
  that names it);
- subscriber one, `/tmp/eyg-uat-sub1` - first contact in fingerprint mode
  (the subscriber was told the key's fingerprint out of band and checks
  the anchor's served key against it);
- subscriber two, `/tmp/eyg-uat-sub2` - first contact in direct-key mode
  (`--key` supplies the public key itself).

The anchor is the fixture anchor (`uat/anchor/bin/fixture_anchor.py`,
serving `uat/anchor/www/` on 127.0.0.1:18940; GET serves files, POST and
PUT write them, every request logged to `uat/anchor/server.log`, which is
not tracked). The track is the signed-record ceremony: a publisher signs a
record naming the package, the anchor serves a pointer from the name to
the record, and subscribers resolve the name against the anchor.

Terms used below: a **CID** is a content identifier - the hash of a
module's bytes, written `baguqeera...`; **seq** is a record's sequence
number in the name's chain; a **pin** is a subscriber's high-water mark -
the largest seq it has believed for a name; the **witness tier** is the
subscriber's own last-seen record, which answers a resolve when the anchor
no longer serves the record bytes.

## 1. Genesis (placed in the earlier session, re-confirmed here)

The `publisher` signatory exists in `HOME_A`. The genesis record - seq 1,
record CID `bafyreibx5lnkr2tdtlcoxttkxgd2lkwqpjlvw5gl3b7qulpyfp6t5pmxy4` -
was signed and placed at the anchor: the record bytes POSTed to
`/records/<cid>`, then the pointer PUT to `/_eyg/currency` (bytes first,
pointer last - a pointer naming bytes that are not there yet is a broken
resolution). The publisher's public key is served at
`/.well-known/eyg/keys/<keyid>` in both letter cases of the keyid
(`93DBB66080A45D0FD4F81E64C3B7F69035C986BF328ACF149E53B23766B4114D`), and
the v1.0.0 module is served at
`/.well-known/eyg/modules/baguqeeralabsox4igjwztvfmjgig3b3rmf3ahxnmizo7jimsbjxub4f764sq`.

## 2. First contact, fingerprint mode (subscriber one)

```
$ HOME=/tmp/eyg-uat-sub1 eyg package resolve currency \
    --anchor http://127.0.0.1:18940 \
    --fingerprint 93DBB66080A45D0FD4F81E64C3B7F69035C986BF328ACF149E53B23766B4114D
resolved currency from the anchor
  record: bafyreibx5lnkr2tdtlcoxttkxgd2lkwqpjlvw5gl3b7qulpyfp6t5pmxy4 (seq 1)
  key: 93DBB66080A45D0FD4F81E64C3B7F69035C986BF328ACF149E53B23766B4114D
  module: baguqeeralabsox4igjwztvfmjgig3b3rmf3ahxnmizo7jimsbjxub4f764sq (1.0.0) - landed in the store
  pinned: later runs resolve offline through the witness tier
```

The ceremony fetched the pointer, checked the anchor's served key against
the told fingerprint, verified the record's signature, fetched the module,
and wrote three things: the pin (`seq >= 1`), the last-seen record (the
witness), and the module block. The server log shows the four GETs:
pointer, key, record, module.

## 3. First contact, direct-key mode (subscriber two)

The same ceremony with `--key "$(cat /tmp/uat-pub.pem)"` instead of
`--fingerprint`: the supplied public key is checked against the pointer's
keyid rather than against an out-of-band fingerprint. Same result - seq 1,
module landed, pin written. Both modes are the same ladder with two ways
to choose the key.

## 4. The publisher releases 1.1.0

The v1.1.0 module (`uat/currency/currency_v2.eyg`, commit 3ebe8c71, adds
`total`) has root CID
`baguqeeraarhy54jmw76ldv3so5yrw4ec4c7ev7pzvv4ephnsqc3t55oy4t3a`. Its
bytes were bundled (`eyg bundle`), landed in `HOME_A`'s store under a
throwaway name (`eyg add ... --as currency-v2-tmp`), and copied to the
anchor at `/.well-known/eyg/modules/<cid>` - the anchor serves module
bytes, and a resolve fetches them by CID.

```
$ HOME=$HOME_A eyg package publish currency --key publisher \
    --release 1.1.0=baguqeeraarhy54jmw76ldv3so5yrw4ec4c7ev7pzvv4ephnsqc3t55oy4t3a \
    --latest 1.1.0 --anchor http://127.0.0.1:18940
published currency
  seq: 2
  cid: bafyreihel7fcwhjrziwrs7jhmz33yxd6w4pvtfonsizcqlwi4penkgk7uu
  releases added:
    1.1.0  baguqeeraarhy54jmw76ldv3so5yrw4ec4c7ev7pzvv4ephnsqc3t55oy4t3a

  placed at: http://127.0.0.1:18940
```

The whole local chain was re-verified before signing; the new record is
seq 2, points at the genesis record as its predecessor, and appends the
1.1.0 release token (release tokens are append-only - an existing token's
mapping can never change). The anchor log shows the placement in the
spec's write order: POST the new record bytes, then PUT the pointer. The
anchor now serves both record envelopes and its pointer names seq 2.

## 5. Both subscribers receive the update

```
$ HOME=/tmp/eyg-uat-sub1 eyg package resolve currency --anchor http://127.0.0.1:18940 \
    --fingerprint 93DBB66080A45D0FD4F81E64C3B7F69035C986BF328ACF149E53B23766B4114D --force
resolved currency from the anchor
  record: bafyreihel7fcwhjrziwrs7jhmz33yxd6w4pvtfonsizcqlwi4penkgk7uu (seq 2)
  ...
  module: baguqeeraarhy54jmw76ldv3so5yrw4ec4c7ev7pzvv4ephnsqc3t55oy4t3a (1.1.0) - landed in the store
```

The same update landed on subscriber two in direct-key mode. On both,
`eyg package trust list` now shows `seq >= 2`, and the store carries both
module blocks: the v1.0.0 pin keeps serving the v1.0.0 bytes, because
releases are append-only - the update is additive.

Without `--force`, ANY resolve against a pinned name is refused - even one
that would not move the pin (a no-op refresh exits 1 and asks for
`--force`); the update is a deliberate act, never a side effect of
re-running the ceremony. (The refusal firing for no-op refreshes too is
recorded as finding F14; the first version of this transcript claimed the
refusal fires only for pin-moving resolves - persona-2 measured otherwise.)

## 6. The witness tier answers when the anchor loses the record

The seq-2 record's bytes were moved off the anchor (the pointer and key
still served), and the resolve re-run:

```
$ HOME=/tmp/eyg-uat-sub1 eyg package resolve currency --anchor http://127.0.0.1:18940 \
    --fingerprint 93DBB... --force
resolved currency from the witness tier
  record: bafyreihel7fcwhjrziwrs7jhmz33yxd6w4pvtfonsizcqlwi4penkgk7uu (seq 2)
  ...
```

The subscriber's own last-seen record answered - re-verified by name and
CID against the pin. The record was then restored to the anchor.

One wording observation, recorded as finding F4: the summary line "later
runs resolve offline through the witness tier" overstates what is
available offline. With the anchor fully unreachable, the ceremony refuses
at its first step ("the anchor could not be reached: a transport failure,
and the ceremony has nothing to check the key against") - the pointer and
the key are still fetched from the anchor. "Offline" here means "the
anchor serves the pointer and key but has lost the record bytes".

## 7. Rollback refusal

The anchor's pointer was PUT back to the genesis record (a rollback: a
record below the pin's seq), and the resolve re-run:

```
$ HOME=/tmp/eyg-uat-sub1 eyg package resolve currency --anchor http://127.0.0.1:18940 \
    --fingerprint 93DBB... --force
the record is stale: expired, rolled back, or forked against what was seen before
(exit 1)
```

The refusal names the class - stale - and nothing moved: the pin still
reads `seq >= 2` and the witness still names the seq-2 record. The seq-2
pointer was then restored.

## 8. Fork refusal - library-level, not CLI-constructible

A fork needs two different records claiming the same seq for one name.
The CLI cannot construct one by design: `package publish` always bumps
seq, and `package init` refuses a name that already has a chain. The rule
is pinned by tests instead:

- `languages/gmo/packages/loam/test/loam/ns_test.gleam` - a same-seq record with a
  different CID is a fork; a changed token-to-CID mapping is a fork; a
  pruned token is not.
- `languages/gmo/packages/gleam_cli/test/eyg/cli/library_team_test.gleam` - the
  chain rules refuse a forged history: a release token asked to name a
  second CID is refused before anything is signed.
- The resolver carries the runtime shape: two validly signed records for
  one seq is evidence of a fork (a split view), persisted under the
  subscriber's `eyg/forks/` directory, and use of either record is refused
  until the user chooses - the refusal is the security action, the
  persistence is the evidence.

The loam suite was re-run for this transcript: 364 passed, no failures.

## What the transcript proves

- genesis record at the fixture anchor, first contact in both resolve
  modes (sections 1-3);
- the pin lands and the update arrives with a bumped sequence on both
  subscribers (sections 4-5);
- the witness tier answers when the anchor loses the record bytes
  (section 6, wording caveat F4);
- rollback refusal, named and non-destructive (section 7);
- fork refusal named and pinned at the library level, with the reason it
  is not CLI-constructible (section 8).