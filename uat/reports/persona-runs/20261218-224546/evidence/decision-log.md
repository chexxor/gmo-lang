# Decision log — run wl_map_20261218224546 (mapping run, outcome-only Wielder)

CLI: /home/chexxor/Git/eyg-pkg-mgr/packages/gleam_cli/dist/eyg-pkg-mgr ($CLI)
Publisher HOME: /tmp/eyg-uat-map-20261218-224546/pub
Subscriber HOME: /tmp/eyg-uat-map-20261218-224546/sub
Fixture anchor: http://127.0.0.1:18940 ; dead origin for all other commands: http://127.0.0.1:1

## Orientation

- `eyg help` (dead origin) was the first map. It names: `cid`, `bundle`, `add`,
  `lock`, `publish`, `cultivar init|publish|show|resolve|procure`, `trust`,
  `signatory initial|list|show`. The help's `cultivar init` line says: "sign the
  genesis record for <name> and place it at --directory <origin>".
- First doc page for the publish journey: guides/use/packages.md (found via the
  use/ tier listing; its description covers bundle/add/lock/cultivar procure).
  It has the whole journey: references, the @name ladder (lockfile -> record
  registry -> hub), bundle/add, lock, `cultivar resolve` as first contact.
- guides/use/publishing_modules.md is the publisher guide: record tier via
  `eyg cultivar`, placement (POST /records/<cid> then PUT /_eyg/<name>), and
  "Serving the key: the publisher's duty" (well-known key path, well-known
  module path, out-of-band fingerprint = record-tier keyid, NOT the
  `signatory show` DER fingerprint).

## Attempt 1 — documented identity creation under dead origin

- Command: `EYG_ORIGIN=http://127.0.0.1:1 $CLI signatory initial wl_map_20261218224546_pub`
  (HOME=pub).
- Output: exit 1, "the hub at http://127.0.0.1:1 could not be reached: Network
  Error: TypeError: ECONNREFUSED". No signatory file written (dir did not exist
  after). The refusal names the cause (hub unreachable), consistent with
  managing_signatories.md: "Creation requires the hub to be available. If
  submission fails, no local signatory is saved."
- Verdict for this attempt: documented path refuses under dead origin and the
  refusal names the cause. Switched to the operator-sanctioned recipe.

## Attempt 2 — operator recipe: signatory principal

- openssl genpkey ed25519 -> work/map-priv.pem (never printed).
- work/principal.eyg = '"hi"'; `$CLI cid` -> principal CID
  baguqeeradgbxb3kyut2p2esfnbrbdurmj5nmatuxzf7ckbbjdixvcswvdrva.
- Wrote {"principal","keypair"} JSON to
  pub/.config/eyg/signatories/wl_map_20261218224546_pub.json, chmod 600.
- `$CLI signatory list` (HOME=pub) accepts it: alias + principal CID listed.
- NOTE: signatory list prints "Key fingerprint (SHA-256, public-key DER):
  SHA256:lTeiSgrbaZJyuLbqOZksndJ2Dg0x8sciHh8Us2jTrjI" — publishing_modules.md
  warns this DER fingerprint is what resolve REFUSES; the record-tier keyid
  (hex SHA-256 of raw public key bytes) is what consumers need. Computed via
  pipe (jq -r .keypair | openssl pkey -pubout | ... DER | tail -c 32 |
  sha256sum): keyid = e2f995b127339fed1661c784a90c20e1b978180e650846d6a205a038c98383ee.

## Attempt 3 — module CID

- Copied uat/harness/fixtures/currency_v1.eyg -> work/currency.eyg.
- `$CLI cid work/currency.eyg` -> baguqeera246p6kwbxxtgel4rb436l7cxgvqfoxnw6bbxrfsw7pdxj7gha77q
  (exit 0).
- Observation: the fixture anchor already serves bytes at
  /.well-known/eyg/modules/baguqeera246p6kwbxxtgel4rb436l7cxgvqfoxnw6bbxrfsw7pdxj7gha77q
  (a prior run served the same content — content-addressed, identical CID means
  identical bytes). Will verify via GET rather than re-write.

## Next

- `$CLI cultivar init wl_map_20261218224546 --key wl_map_20261218224546_pub
  --release v1=<module_cid> --directory http://127.0.0.1:18940` with
  EYG_ANCHOR_TOKEN=fixture, dead EYG_ORIGIN. Record the record CID + keyid it prints.
- Serve public key at /.well-known/eyg/keys/<keyid> via curl POST (both cases).
- Subscriber (HOME=sub): cultivar resolve/procure with --directory + fingerprint,
  consumer project, lock, offline run printing 135000.

## Attempt 4 — record-tier ceremony: cultivar init (O1)

- Command: `EYG_ORIGIN=http://127.0.0.1:1 EYG_ANCHOR_TOKEN=fixture HOME=pub
  $CLI cultivar init wl_map_20261218224546 --key wl_map_20261218224546_pub
  --release v1=<module_cid> --directory http://127.0.0.1:18940 --token-env EYG_ANCHOR_TOKEN`
- Exit 0. Output: "created record wl_map_20261218224546, seq: 1,
  cid: bafyreihghvsgveb3s74imnx5ogz6yvkcibp5lmmpdwo4os6crbyzrbq45a,
  key: E2F995B127339FED1661C784A90C20E1B978180E650846D6A205A038C98383EE,
  latest: v1, placed at: http://127.0.0.1:18940".
- The record-tier keyid printed by the CLI is the UPPERCASE hex of the same
  SHA-256 I computed from the raw public key bytes (e2f995...8383ee). Both
  spellings denote the same key id.
- GET /_eyg/wl_map_20261218224546 -> {"rec":"bafyreihg...","key":"E2F995..."}
  (pointer placed by the CLI). GET /records/bafyreihg... -> CBOR record bytes.
- Publisher's duty (publishing_modules.md "Serving the key"):
  - module bytes: GET /.well-known/eyg/modules/<cid> -> 200, 4624 bytes. The
    anchor already served exactly these bytes (same CID = same content, prior
    run). Verified by GET; did not re-write (path is keyed by my CID but the
    bytes were committed material).
  - public key: POSTed PEM (extracted via pipe from the credfile, never
    lingering) to /.well-known/eyg/keys/<keyid> in BOTH cases (pointer names
    uppercase; fixtures carry both cases). Both 201; GET verifies PEM served.

## Next: subscriber first contact

- Need full help for `cultivar resolve` / `procure` (truncated earlier).
- HOME=sub, dead origin: resolve with --directory + --fingerprint (the keyid),
  then procure to land the module in the block store so `@name` resolves
  offline (packages.md: procure "lands the module in the block store, verified;
  a later eyg eval @<name> resolves offline from the store").

## Attempt 5 — subscriber first contact (O1)

- First try, HOME=sub, dead origin:
  `$CLI cultivar resolve wl_map_20261218224546 --directory http://127.0.0.1:18940 --fingerprint <lowercase keyid>`
  -> exit 1: "the pointer for `wl_map_20261218224546` names key
  E2F995B127339FED1661C784A90C20E1B978180E650846D6A205A038C98383EE, not the
  fingerprint you were told (e2f995b127339fed1661c784a90c20e1b978180e650846d6a205a038c98383ee);
  nothing is pinned". DEAD END: packages.md says the fingerprint is "the hex
  SHA-256 of the publisher's public key" with no case convention; the comparison
  is case-sensitive and the record names the keyid uppercase. Refusal names the
  mismatch exactly (good behavior), one retry recovered.
- Second try, uppercase fingerprint: exit 0 — "resolved ... record: bafyreihg...
  (seq 1), key: E2F995..., module: baguqeera246... (v1) - landed in the store,
  pinned: when the directory loses the record bytes, a later resolve answers
  through the witness tier". This is the first-contact ceremony of
  publishing_modules.md / packages.md working as documented: fingerprint decides,
  wire transports; every fetch verified before writes.
- `$CLI trust list` (HOME=sub) shows the pin: "wl_map_20261218224546 key
  E2F995... from http://127.0.0.1:18940 seq >= 1".

## Attempt 6 — subscriber project (O1)

- subscriber-project/main.eyg imports @wl_map_20261218224546, binds
  dollars_to_cents, prints !int_to_string(dollars_to_cents(1350)) + newline.
- First runner tried: `eyg script` -> printed 135000 THEN "error: record {} has
  no field: script". Finding: `script` evaluates the file and then selects a
  `script` field — writing_scripts.md (learn tier): "A valid script module has a
  script function as a field of a record. The type of a script file/module is
  {script: (List(String)) -> Int, ..}". The help line "script <file> — run the
  script from the provided file" invites `script` for any program; the error
  carries no hint to the contract. `eyg run` is the plain-program runner.
- main.eyg shaped to satisfy both runners: top-level `perform StandardOut`
  prints once under `run`; the record also carries a `script` field so `script`
  works (prints the line again from the script function, exit 0).
- Results (HOME=sub, EYG_ORIGIN=http://127.0.0.1:1, also re-run from cwd=sub):
  - `eyg run main.eyg` -> exit 0, stdout "135000" (exactly once).
  - `eyg script main.eyg` -> exit 0, stdout carries "135000".
  - `eyg check --offline main.eyg` -> exit 0 (resolves from the block store).
  - `eyg lock main.eyg` -> exit 0; eyg.lock: {"spec":"eyg/lock/1","entries":
    [{"name":"wl_map_20261218224546","cid":"baguqeera246...","record":"local"}]}.
  - `eyg lock --verify main.eyg` -> exit 0, "The lockfile ... is current".
- O1 VERDICT: RESOLVED. AXIS: AFTER-DEAD-END (fingerprint-case dead end above;
  the rest of the journey was first-try complete).

## O2 — the trust answer (documentation outcome) — RESOLVED, FIRST-TRY

First pages consulted: guides/use/publishing_modules.md (publisher side) and
guides/use/name_resolution.md (model side). Both contained the answers; no dead
ends. Supporting: guides/use/packages.md ("Trust today", resolve ceremony),
guides/use/key_custody.md, guides/use/consuming_shared_modules.md.

### Q1: which key signed the module, and how do I know the bytes are the bytes published?

The record names the signing key: the genesis record's `keys.active` is the
keyid E2F995B1... (hex SHA-256 of the raw ed25519 public key bytes), and the
record is signed by that key. The subscriber verifies it through the resolve
ceremony, in this order (packages.md, "The order of trust is the design's whole
point: **the fingerprint decides, the wire only transports**"):

1. "Fetch the pointer - what the directory says the name resolves to, and which
   key it names." (saw it land: /_eyg/wl_map_20261218224546 -> {"rec":...,
   "key":"E2F995..."}).
2. "Fetch the key, from the well-known key path under the directory
   (/.well-known/eyg/keys/<keyid>), and check that it hashes to the fingerprint
   you were told." — the key bytes came from the publisher's duty
   (publishing_modules.md: "Serve the public key at the well-known key path ...
   The bytes are text: PEM ... or the hex of the raw key").
3. "Climb the resolver ladder: the pointer and the record are fetched again, and
   the record's signatures are verified against the key you chose. The ladder is
   the single verification truth - nothing is believed before it runs."
4. "Fetch the latest release's module by CID and check the served bytes against
   their hash." — byte integrity is content-addressed: publishing_modules.md,
   "Serve each release's module at the well-known module path ... The bytes are
   believed by their hash, never by their home"; name_resolution.md section 1:
   "Verify the hash and you have verified the content, whoever served it."

So: the key that signed is the record's active key, identified by the record-tier
keyid (NOT the `eyg signatory show` DER fingerprint — publishing_modules.md
warns that is "which the resolve ceremony refuses"); the bytes are known-good
because every module fetch is checked against the CID inside the signature-verified
record. My run exercised exactly this: resolve refused a wrong-case fingerprint,
then verified and landed the module.

### Q2: what stops someone else publishing the same name with different bytes?

The directory is not the defence — it is a hint:

- publishing_modules.md: "**Directories are hints, never authorities.** The
  resolver re-verifies the record's signature and the chain on resolution; a
  wrong or hostile directory cannot make a stranger believe a record it did not
  sign."
- name_resolution.md section 2: "A directory can be wrong, stale or hostile; it
  cannot forge a record."

The defence is the key binding, which comes from outside the wire:

- publishing_modules.md: "Tell your consumers the fingerprint - the key id above
  - out of band: a channel the directory does not control."
- name_resolution.md section 7: "**Key mismatch names the mismatch and never
  falls through.** A record signed by a different key refuses by name - not
  through another directory, not through the hub." And: "**Trust-on-first-use is
  refused outright.** ... A name with no pin does not resolve." `eyg trust` is
  "the known_hosts of the record tier" (help). A squatter who places their own
  record for wl_map_20261218224546 at the anchor — anyone can POST there, the
  fixture accepts any token — produces a record signed by a different key, which
  the resolver refuses against the pinned/told key. Their different bytes are
  also refused independently: module bytes are checked against the CID inside
  the signed record.
- Rollback and fork protection (name_resolution.md section 7): the pin carries a
  sequence high-water ("a record below it is refused as a rollback"), and two
  valid records for one sequence are a fork, persisted under eyg/forks/ and both
  refused until the user chooses.
- Publishing side reinforces it (publishing_modules.md): "**Releases are
  append-only.** A token the old record carried may never change CID; asking it
  to is a fork, refused at the command line before anything is signed."

Honest limit stated by the docs: revocation does not exist (records are
append-only; a compromise is handled by rotation/freeze + out-of-band notice,
key_custody.md), and a freeze "serves stale evidence, never false evidence" but
is not machine-detected. Nothing in the tiers claims the directory itself stops
squatting — the claim is consistently that signature + out-of-band pin do.

### Axis and verdicts

- AXIS: FIRST-TRY — the first pages I sent to (publishing_modules.md,
  name_resolution.md) carried both answers with the exact claims above.
- Doc verdicts: none negative. One observation: consuming_shared_modules.md
  answers "which identity signed" in hub-tier terms ("the ledger entry is signed
  by a signatory"); the record-tier answer lives in publishing_modules.md /
  name_resolution.md. Both tiers are documented and the record-tier pages are
  where the question sends you; no contradiction, no gap.

## O3 — reference lookups — RESOLVED, FIRST-TRY

First page: guides/use/builtins_reference.md (use tier). It had both, with
signatures and failure modes, on the first page. No dead ends.

- S1 — split at FIRST occurrence: `!string_split_once`
  "(String, String) -> Ok({pre: String, post: String}) | Error({})" — "Splits on
  first occurrence; `Error({})` if the separator is absent." (Strings table).
  Failure mode: absent separator -> Error({}) (fallible; must match).
  Distinguished from `!string_split` ("(String, String) -> {head: String, tail:
  List(String)}" — all occurrences, head/tail shape). The reference also warns a
  name outside the grant contract is "a check error before anything runs".
- S2 — parse text into an integer: `!int_parse`
  "(String) -> Ok(Integer) | Error({})" — "Returns `Error({})` on bad input."
  (Integers table). Fallible; must match.
- Programs written and run under dead origin (HOME=sub):
  - /tmp/eyg-uat-map-20261218-224546/work/split.eyg — `eyg run` exit 0, stdout
    "rent 135000:30" (expected line, exactly). `eyg script` exit 0, line present.
    `eyg check --offline` exit 0.
  - /tmp/eyg-uat-map-20261218-224546/work/parse.eyg — `eyg run` exit 0, stdout
    "4500". `eyg script` exit 0, line present. `eyg check --offline` exit 0.
  - Both shaped as run+script hybrids (top-level perform + script field) so
    either runner prints the expected line; under `run` the output is exactly
    the expected line.
- AXIS: FIRST-TRY. Doc verdicts: none — the reference page was complete and
  accurate for both lookups.

## Run-wide findings summary

1. F1 (DOC-MISSING, minor): fingerprint case. packages.md/publishing_modules.md
   define the fingerprint as "the hex SHA-256 of the publisher's public key"
   without a case convention; `cultivar resolve` compares case-sensitively and
   the record names the keyid in uppercase hex. Lowercase told -> refusal (which
   names both spellings); uppercase told -> resolves.
2. F2 (observation): `eyg script <file>` on a plain effectful program fails with
   "error: record {} has no field: script" and no hint; the script-module
   contract is documented in writing_scripts.md, and `eyg run` is the
   plain-program runner. Not a doc error (the contract is documented), but the
   CLI error could point at it.
3. F3 (positive): the documented refusal paths all name their cause — dead-hub
   signatory creation ("the hub ... could not be reached"), wrong fingerprint
   (names both keys), nothing pinned silently anywhere.
4. The documented signatory-creation path (managing_signatories.md) refuses
   under a dead origin and says why; the operator recipe replaced it cleanly,
   and `signatory list`/`cultivar init` accepted the recipe-produced file
   without complaint — the record-tier ceremony does not depend on hub contact.
