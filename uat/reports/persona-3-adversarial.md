# Persona 3 - adversarial refusal tester

- Date: 2026-12-17 (UTC ~12:46 start)
- Worktree HEAD: `d9cfbcc4` (branch `feat/package-manager`)
- CLI: `/home/chexxor/Git/eyg-pkg-mgr/packages/gleam_cli/dist/eyg-pkg-mgr`, reports `eyg "dev"`
- Anchor: fixture anchor `http://127.0.0.1:18940` (serving `uat/anchor/www/`)
- My name at the anchor: `persona3-bait` (record `bafyreiftdz5exlho62f6btzqukw5265zhnpki3ctmqhxpxptqwi323s5dq`,
  keyid `458291F4574E24CC8C8C435775E55854D89360EFB7AEB57D1344980287FF6637`,
  release 1.0.0 = module `baguqeeralabsox4igjwztvfmjgig3b3rmf3ahxnmizo7jimsbjxub4f764sq`).
  The committed `currency`/`hello` fixtures were never written; all anchor writes
  were to paths I created under my own name.
- Isolated HOMEs: publisher `/tmp/eyg-uat-persona-3-pub` (signatory `persona3`,
  credential file `/tmp/eyg-uat-persona-3-pub/.config/eyg/signatories/persona3.json`
  - noted, never printed), subscriber `/tmp/eyg-uat-persona-3-sub`, plus one fresh
  HOME per attack where a refusal must prove "nothing pinned".
- Private keys: never printed or copied; noted by path only.
- Environment note: the brief warns an earlier run timed out. It did - it left state
  under `/tmp/eyg-uat-persona-3-sub` (a `persona3_bait` underscore name, a
  `persona3_local` bundle record, timestamps 06:35-06:38) and three sibling dirs.
  I moved all of it to `/tmp/eyg-uat-persona-3-stale-run1/` (quarantined, not
  deleted) and started clean. The anchor's untracked state was indeed clean:
  `git status` showed only my three files under `uat/anchor/www/`.

## Mission

Probe the refusals of the package system. For each attack: run it against the
fixture anchor and isolated HOMEs, record what the CLI actually did, and judge
whether the refusal (a) happened and (b) named the cause clearly. An attack
that SUCCEEDS (something unsafe or wrong was accepted) is a blocker finding.

Attacks run: (1) unkeyed overwrite, (2) tampered block, (3) key mismatch at
resolve, (4) fingerprint mismatch, (5) rollback, (6) same-seq fork, (7) bad
pointer / missing record, (8) offline pull.

## Setup (the state every attack below starts from)

Publisher genesis, placed at the fixture anchor (bytes first, pointer last):

```
$ HOME=/tmp/eyg-uat-persona-3-pub EYG_ANCHOR_TOKEN=fixture \
  eyg-pkg-mgr package init persona3-bait --key persona3 \
      --release 1.0.0=baguqeeralabsox4igjwztvfmjgig3b3rmf3ahxnmizo7jimsbjxub4f764sq \
      --latest 1.0.0 --anchor http://127.0.0.1:18940
created record persona3-bait
  seq: 1
  cid: bafyreiftdz5exlho62f6btzqukw5265zhnpki3ctmqhxpxptqwi323s5dq
  key: 458291F4574E24CC8C8C435775E55854D89360EFB7AEB57D1344980287FF6637
  latest: 1.0.0
  placed at: http://127.0.0.1:18940
```

The publisher's public key (PEM, extracted from the signatory store without
printing the private key; its raw-bytes SHA-256 equals the record's key id) was
served by POST at `/.well-known/eyg/keys/458291F4...6637`. My module bytes are
the existing v1.0.0 module (my copy of `uat/currency/currency.eyg` hashes to the
same CID - content-addressed), already served at the well-known module path; I
only ever GET it.

Baseline first contact (the prerequisite for attacks 3-5), clean subscriber HOME:

```
$ HOME=/tmp/eyg-uat-persona-3-sub EYG_ORIGIN=http://127.0.0.1:1 \
  eyg-pkg-mgr package resolve persona3-bait --anchor http://127.0.0.1:18940 \
      --fingerprint 458291F4574E24CC8C8C435775E55854D89360EFB7AEB57D1344980287FF6637
resolved persona3-bait from the anchor
  record: bafyreiftdz5exlho62f6btzqukw5265zhnpki3ctmqhxpxptqwi323s5dq (seq 1)
  key: 458291F4574E24CC8C8C435775E55854D89360EFB7AEB57D1344980287FF6637
  module: baguqeeralabsox4igjwztvfmjgig3b3rmf3ahxnmizo7jimsbjxub4f764sq (1.0.0) - landed in the store
  pinned: later runs resolve offline through the witness tier
exit=0
```

State after the baseline (used below to prove "nothing pinned" on refusals):
`.config/eyg/trust/persona3-bait.json` (pin, `seq_high_water: 1`),
`.local/share/eyg/names/persona3-bait.json`, one record-block (the witness),
one module block.

## Attack log

### Attack 4a - fingerprint mismatch (fresh HOME)

```
$ HOME=/tmp/eyg-uat-persona-3-sub4a EYG_ORIGIN=http://127.0.0.1:1 \
  eyg-pkg-mgr package resolve persona3-bait --anchor http://127.0.0.1:18940 \
      --fingerprint 0000000000000000000000000000000000000000000000000000000000000000
the pointer for `persona3-bait` names key 458291F4574E24CC8C8C435775E55854D89360EFB7AEB57D1344980287FF6637, not the fingerprint you were told (0000000000000000000000000000000000000000000000000000000000000000); nothing is pinned
exit=1
```

The fresh HOME contained zero files afterwards.

**Verdict: REFUSED-AND-NAMED.** The message names the pointer's key, the told
fingerprint, and states the consequence ("nothing is pinned"); verified: no
pin, no witness, no store write.

### Attack 3 - key mismatch at resolve (fresh HOME)

First attempt passed a file path; the CLI refused it by naming the accepted
forms (it takes the key text, as the anchor-track transcript's `$(cat ...)`
form does):

```
$ ... package resolve persona3-bait --anchor http://127.0.0.1:18940 --key /tmp/eyg-uat-persona-3-work/attacker-pub.pem
the key is neither PEM (-----BEGIN...) nor the hex of the raw public key bytes
exit=1
```

With the key content - a throwaway ed25519 public key I generated for the
attack (`/tmp/eyg-uat-persona-3-work/attacker-pub.pem`; its private half is
`attacker-priv.pem`, never used for anything else):

```
$ HOME=/tmp/eyg-uat-persona-3-sub3 EYG_ORIGIN=http://127.0.0.1:1 \
  eyg-pkg-mgr package resolve persona3-bait --anchor http://127.0.0.1:18940 \
      --key "$(cat /tmp/eyg-uat-persona-3-work/attacker-pub.pem)"
the key you supplied hashes to 00D0359062E8F75A8F6C555501A38DE3DE1FBD707BD9363C84930A9A5D0A9C65, but the pointer for `persona3-bait` names 458291F4574E24CC8C8C435775E55854D89360EFB7AEB57D1344980287FF6637; nothing is pinned
exit=1
```

Fresh HOME: zero files afterwards.

**Verdict: REFUSED-AND-NAMED.** Both hashes printed, cause named, consequence
stated, nothing written. (Wart: the path-form refusal names the accepted forms
but not that a path is not one of them - see P3.6.)

### Attack 4b - the served key lies (pointer and fingerprint agree, anchor serves a different key)

I overwrote MY key file at the anchor (my path) with the attacker PEM, then
resolved with the CORRECT fingerprint under `--force` on the pinned subscriber:

```
$ curl -X POST --data-binary @attacker-pub.pem http://127.0.0.1:18940/.well-known/eyg/keys/458291F4...6637
{"placed":true}
$ HOME=/tmp/eyg-uat-persona-3-sub EYG_ORIGIN=http://127.0.0.1:1 \
  eyg-pkg-mgr package resolve persona3-bait --anchor http://127.0.0.1:18940 \
      --fingerprint 458291F4574E24CC8C8C435775E55854D89360EFB7AEB57D1344980287FF6637 --force
the key served at the anchor hashes to 00D0359062E8F75A8F6C555501A38DE3DE1FBD707BD9363C84930A9A5D0A9C65, not the fingerprint you were told (458291F4574E24CC8C8C435775E55854D89360EFB7AEB57D1344980287FF6637); the wire did not say the truth - nothing is pinned
exit=1
```

The existing pin was checked after the refusal: still `keyid 458291F4...`,
`seq_high_water: 1` - unchanged. The original PEM was then re-served at my key
path (restored; the anchor serves my PEM again).

**Verdict: REFUSED-AND-NAMED.** This is the interesting one: the subscriber was
told the right fingerprint, the pointer agreed, but the anchor served bytes
that hash elsewhere. The hash check on the fetched key caught it, the refusal
says "the wire did not say the truth", and no pin moved.

### Attack 1 - unkeyed overwrite (bundle track, fresh HOME)

Two different bundles built from the two module versions:

```
$ eyg-pkg-mgr bundle --entry currency-mine.eyg  --out bundle-a.eygpkg
baguqeeralabsox4igjwztvfmjgig3b3rmf3ahxnmizo7jimsbjxub4f764sq
$ eyg-pkg-mgr bundle --entry currency-v2-mine.eyg --out bundle-b.eygpkg
baguqeeraarhy54jmw76ldv3so5yrw4ec4c7ev7pzvv4ephnsqc3t55oy4t3a
```

First add lands the record; second add tries the SAME name with a different
bundle and no key:

```
$ HOME=/tmp/eyg-uat-persona-3-sub1h EYG_ORIGIN=http://127.0.0.1:1 \
  eyg-pkg-mgr add bundle-a.eygpkg --as persona3-local
Added persona3-local baguqeeralabsox4igjwztvfmjgig3b3rmf3ahxnmizo7jimsbjxub4f764sq
  ... (requirement report) ...
exit=0
$ HOME=/tmp/eyg-uat-persona-3-sub1h EYG_ORIGIN=http://127.0.0.1:1 \
  eyg-pkg-mgr add bundle-b.eygpkg --as persona3-local
a record for `persona3-local` already exists; an unkeyed add never overwrites a record
exit=1
```

The registry after the refused second add still reads:

```json
{"spec":"eyg/pkg/1","name":"persona3-local","module":"baguqeeralabsox4igjwztvfmjgig3b3rmf3ahxnmizo7jimsbjxub4f764sq","trust":"unkeyed",...}
```

Observation (not a finding): bundle-b's blocks DID land in the store before the
record refusal (2 blocks in the store after the refused add). The blocks are
content-addressed and immutable, so this cannot change what any name points
at; the name-to-CID record is what the refusal protects, and it did not move.

**Verdict: REFUSED-AND-NAMED.** The refusal names the name and the rule
("an unkeyed add never overwrites a record"), exits 1, and the record is
unchanged.

### Attack 2 - tampered block, two surfaces

**Setup note (how this attack nearly bit me).** The module bytes I first served
for my tamper name were `eyg parse` output - which carries a trailing newline
the canonical block bytes do not. The resolve refused it
("the anchor served bytes that are not <cid>"), which is the CORRECT verdict on
wrong bytes, and proved the recompute-on-fetch works on a live mistake. The
correct block bytes are the parse output minus the final newline.

A tamper name `persona3-tamper` was created (record
`bafyreigwc7owr5xtir7x4zeipx4rziwv2jfs77pgp7mnewqcgaqusgn4nm`, release 1.0.0 =
variant module `baguqeeraxbi6kljl377scu3wrc6qulekahqrgwej2izpftxn5vlherfyoceq`,
my own variant of currency that additionally exports `two_digits`), with the
correct bytes served at my well-known module path.

**(a) anchor serves the WRONG MODULE under the CID.** I overwrote my module
path with the currency v1.0.0 module bytes (a real module, wrong CID) and
resolved from a fresh HOME:

```
$ HOME=/tmp/eyg-uat-persona-3-sub2b EYG_ORIGIN=http://127.0.0.1:1 \
  eyg-pkg-mgr package resolve persona3-tamper --anchor http://127.0.0.1:18940 \
      --fingerprint 458291F4...6637
the anchor served bytes that are not baguqeeraxbi6kljl377scu3wrc6qulekahqrgwej2izpftxn5vlherfyoceq
exit=1
```

The fresh HOME was empty afterwards: no pin, no witness, no module block, no
name entry. The refusal fires BEFORE any write (fetch_module runs before
trust.land_resolved).

**(b) the same, against an already-pinned subscriber (`--force`).** On the
HOME that had resolved successfully (pin seq 1):

```
exit=1, same refusal line
pin after: {"keyid":"458291F4...6637","seq_high_water":1}   (unchanged)
```

The correct bytes were then re-served and the resolve succeeds again - the
refusal was about the bytes, nothing else.

**(c) corrupted block in the LOCAL store.** On the baseline subscriber HOME I
prepended one byte to the stored module block
`.local/share/eyg/blocks/baguqeeralabs...` (my HOME, my file) and used it
three ways:

```
$ eyg-pkg-mgr eval consumer2.eyg          (consumer: let c = @persona3_run / c.format(135000))
error: Aborted with reason: "the block for baguqeeralabs... does not hash to its name"
  (caret on the @persona3_run reference)      exit=1
$ eyg-pkg-mgr check --offline consumer2.eyg
error: missing reference @persona3_run      exit=1   (see P3.7 - cause under-named)
$ eyg-pkg-mgr show baguqeeralabsox4igjwztvfmjgig3b3rmf3ahxnmizo7jimsbjxub4f764sq
the stored block baguqeeralabs... is corrupt: the block for ... does not hash to its name
                                             exit=1
```

No path used the corrupted bytes. The block was restored byte-for-byte and
`eval` prints `"$1350.00"` again.

**Verdict: REFUSED-AND-NAMED** on all three surfaces (anchor-side fresh,
anchor-side pinned, local store). One wording wart on the `check --offline`
path (P3.7).

### Attack 2 note - hyphenated names cannot be referenced

`@persona3-bait` does not parse: "error: unexpected `-` at position 17". The
name charset after `@` is lowercase, digits and underscore (as
`guides/name_resolution.md` states), so the hyphenated record-tier name used
at the anchor is unreferenceable in EYG source. The bundle-track names used
for the use-side tests are underscored (`persona3_run`). Recorded as an
observation under P3.8, not a refusal failure.

### Attack 5 - rollback under a pinned name (my own name)

The publisher released 1.1.0 (release token `1.1.0` = the existing v1.1.0
module CID `baguqeeraarhy...`, bytes already served; GET only):

```
$ HOME=/tmp/eyg-uat-persona-3-pub EYG_ANCHOR_TOKEN=fixture \
  eyg-pkg-mgr package publish persona3-bait --key persona3 \
      --release 1.1.0=baguqeeraarhy... --latest 1.1.0 --anchor http://127.0.0.1:18940
published persona3-bait
  seq: 2
  cid: bafyreic4nglgzfgllvtq6yecpvpytoohwa6l56yhhj2wmooutf2e7hopjm
  releases added:
    1.1.0  baguqeeraarhy54jmw76ldv3so5yrw4ec4c7ev7pzvv4ephnsqc3t55oy4t3a
  placed at: http://127.0.0.1:18940
```

The subscriber took the update (pin high-water 2), then I PUT my pointer back
at the seq-1 record and resolved again with `--force`:

```
$ curl -X PUT --data-binary '{"rec":"bafyreiftdz5e...","key":"458291F4..."}' \
    http://127.0.0.1:18940/_eyg/persona3-bait          (my own path)
{"placed":true}
$ HOME=/tmp/eyg-uat-persona-3-sub EYG_ORIGIN=http://127.0.0.1:1 \
  eyg-pkg-mgr package resolve persona3-bait --anchor http://127.0.0.1:18940 \
      --fingerprint 458291F4...6637 --force
the record is stale: expired, rolled back, or forked against what was seen before
exit=1
pin after: {"keyid":"458291F4...6637","seq_high_water":2}   (unchanged)
witness blocks: both records still present
```

The seq-2 pointer was then restored.

**Verdict: REFUSED-AND-NAMED (class), cause under-named.** The refusal names
the class (stale) and the three conditions it covers, but not WHICH condition
fired - a subscriber who did not cause the rollback cannot tell "rolled back"
from "expired" or "forked" from the message alone. See P3.9. The protection
itself held: the pin did not move, the witness kept the seq-2 record.

### Attack 6 - same-seq fork: NOT-CONSTRUCTIBLE through the CLI, by design

What I tried:

1. **Re-mint genesis in the publisher HOME** (`package init persona3-bait`
   again): refused before anything is signed -
   "a record for persona3-bait already exists locally; `eyg package publish`
   extends it - `eyg package init` makes genesis, once" (exit 1).
2. **Re-mint genesis from a fresh HOME with a fresh signatory**
   (`/tmp/eyg-uat-persona-3-pub2`, signatory `persona3b`): the ceremony SUCCEEDS
   - a second seq-1 record for `persona3-bait` signed by a different key
   (`bafyreidtvrxi...`, key `D3BE4B7D...`), and it re-pointed my anchor path.
   But this is NOT a fork: the two records share a seq, not a key. The pinned
   subscriber's resolve refused it at key selection -
   "the pointer for `persona3-bait` names key D3BE4B7D..., not the fingerprint
   you were told (458291F4...); nothing is pinned" (exit 1, pin unmoved).
   The pin is what protects the subscriber, exactly as designed.
3. **The true fork shape** - two different records, same name, same seq, BOTH
   validly signed by the pinned key - requires signing with the publisher's
   private key. The CLI will not: genesis is one-shot per name per HOME
   (refusal 1), `publish` always bumps seq, and keys never leave the signatory
   store (the credential file exists at a known path under the publisher HOME,
   but copying the private key out is off-limits for this run and is the
   key-compromise scenario the library rules assume away).

What stopped me: refusals 1 and 3 above. The library rules cover the shape
the CLI cannot construct, and I re-ran the suite that pins them:

```
$ cd 1 && gleam test
364 passed, no failures
```

The fork rules are pinned by: `ns_test.gleam` (`a_same_seq_different_cid_record_is_a_fork_test`,
`a_changed_token_cid_mapping_is_a_fork_test`, `a_pruned_token_is_not_a_fork_test`),
`ns_errors_test.gleam` (`same_seq_fork_is_stale_test`), `ns_cache_test.gleam`
(witness-tier fork detection), and `library_team_test.gleam` (a token asked to
name a second CID is refused before anything is signed). The resolver's
runtime shape (split view persisted under `eyg/forks/`, use of either record
refused until the user chooses) is `resolver.gleam`'s fork rule.

**Verdict: NOT-CONSTRUCTIBLE** (CLI-level), with library coverage cited and
re-run. The third-party genesis re-mint (attempt 2) is a separate, real
observation: whoever can write an anchor's pointer can attempt a name swap -
and the pin, not the anchor, is what stops it. See P3.10.

### Attack 7 - bad pointer / missing record (my own pointer path)

Four shapes of a broken anchor, each on a fresh HOME, each refused:

**7a - pointer bytes are not JSON:**

```
$ printf 'this is not json {{{' | curl -X PUT --data-binary @- http://127.0.0.1:18940/_eyg/persona3-bait
{"placed":true}
$ HOME=.../sub7a eyg-pkg-mgr package resolve persona3-bait --anchor http://127.0.0.1:18940 --fingerprint 458291F4...6637
the anchor's pointer for `persona3-bait` is not readable: the pointer does not decode as {rec, key} JSON
exit=1        (fresh HOME: 0 files afterwards)
```

**7b - valid JSON pointer naming a record CID the anchor does not serve**
(a module CID under `rec`; the log shows the GET of `/records/<that>` 404):

```
the anchor carries no record for this name
exit=1        (fresh HOME: 0 files afterwards)
```

This is the `Absent` class. The fresh HOME has no witness tier, so there is
nothing to fall through to - correct. (A HOME that HAS seen the record would
answer through the witness tier; that is the designed offline-with-cache path,
not a bypass.)

**7c - valid JSON, missing the `key` field:**

```
the anchor's pointer for `persona3-bait` is not readable: the pointer does not decode as {rec, key} JSON
exit=1
```

**7d - the name is not at the anchor at all** (`persona3-nonexistent`):

```
the anchor answered 404 for the pointer of `persona3-nonexistent`
exit=1
```

The pointer was restored to the seq-2 record after each variant.

**Verdict: REFUSED-AND-NAMED** on all four shapes; no writes on any refusal.

### Attack 8 - offline pull (dead origin `http://127.0.0.1:1`, fresh HOME)

Every command below ran with `EYG_ORIGIN=http://127.0.0.1:1`, so the only
possible network destination was a dead local port - the real hub was
unreachable by construction, and every refusal came back immediately (no
hangs; `timeout 30` was never hit).

**8a - `eyg run` of a consumer referencing an unpinned name:**

```
$ HOME=.../sub8 EYG_ORIGIN=http://127.0.0.1:1 eyg-pkg-mgr run consumer8.eyg
error: package undefined: @persona3_run
hint: publish the release or pin the reference to an available module
exit=1        (fresh HOME: 0 files afterwards)
```

**8b - `eyg check --offline`** (refuses every network fetch by flag):

```
error: missing reference @persona3_run
hint: the referenced module is not available
exit=1
```

**8c - `package resolve` against a dead anchor:**

```
the anchor could not be reached: a transport failure, and the ceremony has nothing to check the key against
exit=1
```

**8d - `eyg fetch <cid>` with a dead origin:**

```
no origin served the module baguqeeralabs...: http://127.0.0.1:1 (NetworkError2("TypeError: ECONNREFUSED: Unable to connect. Is the computer able to access the url?"))
exit=1
```

**8e - the overclaim check.** A fully pinned name (pin seq 2, witness present)
resolving against a DEAD anchor with `--force`:

```
the anchor could not be reached: a transport failure, and the ceremony has nothing to check the key against
exit=1
```

The resolve summary line ("pinned: later runs resolve offline through the
witness tier") overstates: the ceremony always fetches the pointer and the key
from the anchor FIRST, so a dead anchor stops even a pinned name. The witness
tier answers when the anchor serves the pointer and key but has LOST the
record bytes (the anchor-track transcript's section 6, re-confirmed here).
See P3.11 - this re-confirms the earlier run's finding F4 independently.

**8f - `eyg lock` with a dead origin:**

```
the package @persona3_run could not be resolved: package undefined: @persona3_run
exit=1        (no eyg.lock written)
```

**Verdict: REFUSED-AND-NAMED** everywhere; no silent network (dead port by
construction), no partial state written.

### Attack log addendum - the help surface (found while probing)

The dist binary's top-level `--help` advertises commands that do not exist and
omits one that does:

```
$ eyg-pkg-mgr --help | grep "record init"
  record init <name>     sign the genesis record for <name> and place it at
$ eyg-pkg-mgr record init persona3-bait
error: no such file: /home/chexxor/Git/eyg-pkg-mgr/record     (record is parsed as a file path)
$ eyg-pkg-mgr --help | grep "pack --entry"
  pack --entry <ref> --out <file> [--classes <table>]
$ eyg-pkg-mgr pack --entry ... --out ...
error: no such file: /home/chexxor/Git/eyg-pkg-mgr/pack
```

The real commands are `package init|publish|show` (dispatched; used throughout
this report) and `bundle --entry` (used in attack 1). `package resolve` - the
subscriber-side ceremony, the whole point of the record tier - is missing from
the help entirely. HEAD's `args.gleam` has the same stale help text (the
dispatch is right, the help is not), and the worktree carries UNCOMMITTED
changes to `args.gleam` that fix exactly this (help text record->package,
pack->bundle, `package resolve` added, commands list extended). Those changes
are not mine - I did not touch them (see P3.13). See P3.12.

## Findings

- **P3.1 (attacks 3, 4a, 4b)** - no finding: all key/fingerprint attacks were
  refused, named the cause, and wrote nothing (fresh HOMEs stayed empty; the
  pinned HOME's pin did not move). The trust-on-first-use boundary holds.
- **P3.2 (attacks 1, 2)** - no finding: unkeyed overwrite refused with the
  record unchanged; tampered bytes refused on the anchor side (fresh and
  pinned) and on the local store (eval, show), with recompute-on-read catching
  corruption. No ACCEPTED outcome anywhere.
- **P3.3 (attack 5)** - rollback refused, pin unmoved, witness kept the newer
  record. The security action is correct; see P3.9 for the message wording.
- **P3.4 (attack 6)** - same-seq fork NOT-CONSTRUCTIBLE through the CLI;
  library rules pinned by tests, suite re-run green (364 passed).
- **P3.5 (attacks 7, 8)** - bad pointers, missing records and dead origins all
  refused with the cause named and no writes; the real hub was unreachable by
  construction (dead local port) and nothing silently worked around it.
- **P3.6 (wart, from attack 3)** - `package resolve --key <path>` answers
  "the key is neither PEM (-----BEGIN...) nor the hex of the raw public key
  bytes". True but incomplete: the user passed a path, and the message never
  says a path is not accepted. Suggested disposition: defer-with-named-trigger
  (touch when the next user hits it); the guide's `$(cat ...)` form works.
- **P3.7 (wart, from attack 2c)** - with a corrupted store block,
  `eyg check --offline` reports "missing reference @persona3_run / the
  referenced module is not available", while `eyg eval` and `eyg show` both
  name the real cause ("does not hash to its name"). The refusal is correct
  but the check path flattens corruption into absence. Suggested disposition:
  fix (cheap: carry the store's corrupt reason into the check diagnostic);
  severity wart.
- **P3.8 (observation, from attack 2)** - a record-tier name with a hyphen
  (valid for the anchor record ceremony) cannot be written as an `@name`
  reference; the parser charset is lowercase/digits/underscore. The two tiers'
  name charsets are not aligned, so a name can be publishable but
  unreferenceable. Suggested disposition: defer-with-named-trigger (the
  qualified-names grammar merge, `guides/name_resolution.md` section 8);
  severity wart.
- **P3.9 (wart, from attack 5)** - the rollback refusal
  ("the record is stale: expired, rolled back, or forked against what was seen
  before") names the class but not which of the three conditions fired. The
  resolver knows (it compared seqs); the message could say "the anchor serves
  seq 1; this subscriber has seen seq 2". Suggested disposition: fix
  (diagnostic wording in `trust.class_text` / the resolver's stale path);
  severity wart - the security action itself is correct and non-destructive.
- **P3.10 (observation, from attack 6)** - a third party with write access to
  an anchor can re-mint a genesis for an existing name (fresh HOME, fresh
  signatory, no refusal) and re-point the pointer. Subscribers are protected
  by their pin (the attempt-2 record was refused at key selection), and the
  fixture anchor accepts any bearer token by design, but "anchors are hints,
  never authorities" stays load-bearing: the pin is the only defence, and a
  subscriber with no pin is one fingerprint away from believing the swap.
  Suggested disposition: no change needed (behaviour is by design); severity
  none, recorded for the record.
- **P3.11 (wart, from attack 8e; re-confirms the anchor-track transcript's
  F4)** - the resolve summary line "pinned: later runs resolve offline through
  the witness tier" overstates: with the anchor fully dead, even a pinned name
  refuses at the first fetch (pointer/key come from the anchor). "Offline"
  really means "the anchor serves pointer and key but lost the record bytes".
  Suggested disposition: fix the summary wording (say what the witness tier
  actually answers for); severity wart.
- **P3.12 (friction, help surface)** - the dist binary's top-level help
  advertises `record init|publish|show` and `pack` - neither dispatches (both
  are parsed as file paths) - and omits `package resolve`, the subscriber
  ceremony. A first-time user following the help hits "no such file" twice
  before finding the real command. The fix is already in the worktree as
  uncommitted changes to `args.gleam` (not made by me). Suggested disposition:
  commit the in-progress fix; add a test that asserts every command word in
  the help text dispatches (the d89511be commit message notes no test asserts
  usage text - that gap is how this survived the rename).
- **P3.13 (process observation)** - the worktree carried uncommitted changes
  this run did not make: `languages/gmo/packages/gleam_cli/src/eyg/cli/args.gleam` (the help
  fix, mtime 06:49:45), `languages/gmo/packages/gleam_cli/src/eyg/cli/resolve.gleam`,
  `languages/gmo/packages/gleam_cli/test/eyg/cli/args_test.gleam`,
  `languages/gmo/packages/gleam_cli/test/eyg/cli/command_guide_test.gleam`, six `guides/*.md`
  files, `docs/world/*` (many entity pages), and
  `uat/reports/anchor-track.md` + `findings.md`. Someone is mid-fix on exactly
  the help surface of P3.12 (and possibly its test). This report's claims were
  measured against the dist binary and the committed tree; the uncommitted
  work was left untouched. The operator should know the branch is not clean.

## Final state (for the operator)

- Anchor (`uat/anchor/www/`): committed fixtures (`currency`, `hello`) untouched
  (`git diff` over tracked files: empty). Untracked paths this run created, all
  under my own names: `_eyg/persona3-bait` (pointer, now back at the seq-2
  record), `_eyg/persona3-tamper`, `records/bafyreiftdz5e...` (bait seq 1),
  `records/bafyreic4nglg...` (bait seq 2), `records/bafyreigwc7ow...` (tamper),
  `records/bafyreidtvrxi...` (the attack-6 third-party genesis record - orphan,
  no pointer names it; left in place, delete at will),
  `.well-known/eyg/keys/458291F4...6637` (my PEM, restored to the original
  after attack 4b), `.well-known/eyg/modules/baguqeerax...` (my variant module,
  correct bytes restored after attack 2).
- HOMEs: `/tmp/eyg-uat-persona-3-pub` (signatory `persona3` + record chain),
  `-pub2` (attack-6 signatory), `-sub` (baseline + updates), `-sub1h`, `-sub2a`,
  `-sub2b`, `-sub3`, `-sub4a`, `-sub7a-d`, `-sub8`, `-work` (bundles, blocks,
  scripts). The earlier timed-out run's state is quarantined at
  `/tmp/eyg-uat-persona-3-stale-run1/`. Nothing deleted.
- Private keys: the publisher signatory's credential file is at
  `/tmp/eyg-uat-persona-3-pub/.config/eyg/signatories/persona3.json` (never
  printed; only its public half was extracted, via openssl, to serve it). The
  attack key pair is at `/tmp/eyg-uat-persona-3-work/attacker-*.pem` (throwaway).
- No worktree file was modified by this run except this report.

## What worked well

- **Fetch-before-write discipline.** Every refusal that could have written
  (resolve against wrong key, wrong fingerprint, lying wire, wrong module
  bytes, bad pointer, missing record, dead anchor) left the filesystem
  untouched - verified by listing the fresh HOME after each refusal: zero
  files. The pin of an already-trusted subscriber never moved under any
  attack. This is the design's promise ("every fetch happens before every
  write") holding under real pressure.
- **The refusals name causes.** Fingerprint mismatch, key-hash mismatch,
  "the wire did not say the truth", stale class, absent record, unreadable
  pointer, 404, CID mismatch, block-not-hash-to-its-name: in every case the
  message said what the tool believed and what the wire said instead. The
  exceptions are warts (P3.6, P3.7, P3.9), not silent failures.
- **Content-addressing does the heavy lifting.** The same recompute-on-read
  rule caught tampering on the anchor side (module bytes under a CID), on the
  key transport (served PEM hashing elsewhere), and in the local store (a
  single flipped byte), across eval, show, fetch and resolve. No path trusted
  a location over a hash.
- **The pin is the right primitive.** The rollback attack failed to move the
  pin; the third-party genesis swap failed at key selection. Both times the
  subscriber's own deliberate act - not the anchor, not a cache - was what
  stopped the attack.
- **Offline is genuinely offline.** With `EYG_ORIGIN` pointed at a dead local
  port, every command refused fast (no hangs), named the failure, and wrote no
  partial state; `check --offline` and `lock` both refuse to reach out and
  both name the unresolvable reference.
- **The library tests pin what the CLI cannot construct.** The fork rule is
  not just prose: `ns_test`, `ns_errors_test`, `ns_cache_test` and
  `library_team_test` carry it, and the whole loam suite (364 tests) is green
  at this HEAD.
- **The fixture anchor earned its keep.** Bytes-first-pointer-last write
  order visible in the log, arbitrary bearer token, and file-per-path serving
  made every attack constructible in seconds with full transcripts.
