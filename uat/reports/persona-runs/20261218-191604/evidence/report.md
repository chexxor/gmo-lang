# UAT Run 3 — the Wielder (publisher automation + reference lookup)

CLI: /home/chexxor/Git/eyg-pkg-mgr/packages/gleam_cli/dist/eyg-pkg-mgr (call it $CLI)
Cultivar: wl_uat3_20261218191604
Anchor: http://127.0.0.1:18940 (fixture)
Every command below runs with EYG_ORIGIN=http://127.0.0.1:1 (dead origin) except record-tier ceremony (--directory fixture anchor) and curl anchor writes.

## S1 — publisher ceremony (record tier)

### S1a — documented signatory path under the dead origin — REFUSED-AND-NAMED
```
$ HOME=$PUB EYG_ORIGIN=http://127.0.0.1:1 $CLI signatory initial wl_uat3_20261218191604_pub
exit 1
the hub at http://127.0.0.1:1 could not be reached: Network Error: TypeError: ECONNREFUSED: Unable to connect. Is the computer able to access the url?
```
- Names the origin it tried: **YES** (`http://127.0.0.1:1` in the refusal line).
- No signatory file saved: `/tmp/eyg-uat-wl-20261218-191604/pub/.config/eyg/signatories/` does not exist; no files under `$PUB` at all. Matches the guide ("If submission fails, no local signatory is saved").

### S1b — operator-approved signatory recipe — RESOLVED
- `openssl genpkey -algorithm ed25519 -out $W/wl-priv.pem` (never printed).
- `echo '"hi"' > $W/principal.eyg`; `$CLI cid $W/principal.eyg` → principal CID `baguqeeradgbxb3kyut2p2esfnbrbdurmj5nmatuxzf7ckbbjdixvcswvdrva`.
- Wrote `{"principal": "<cid>", "keypair": "<PEM>"}` to `$PUB/.config/eyg/signatories/wl_uat3_20261218191604_pub.json`, chmod 600 (python3 json.dump embeds PEM with escaped newlines).
- `$CLI signatory list` → exit 0; alias, principal CID, credential file path shown. Hub status line shows the dead origin (expected, not an error).
- Note: the "Key fingerprint (SHA-256, public-key DER)" this prints is the hub-tier fingerprint over DER — the guides warn this is NOT the record-tier keyid consumers need.

### S1c — bundle both variants — RESOLVED
- `$CLI bundle --entry $W/currency_v1.eyg --out $W/wl-v1.eygpkg` → exit 0, CID `baguqeera246p6kwbxxtgel4rb436l7cxgvqfoxnw6bbxrfsw7pdxj7gha77q`
- `$CLI bundle --entry $W/currency_v2.eyg --out $W/wl-v2.eygpkg` → exit 0, CID `baguqeeraglqraz5ogomzu25dim2u4dcqmarpfrccmd5nvu6f7sbs2kqanx6q`
- CIDs differ as required (function sets differ; comments do not affect CID).

### S1d — land both bundles in the publisher store — RESOLVED
- `$CLI add $W/wl-v1.eygpkg --as wl_uat3_20261218191604_v1` → exit 0; `$CLI add ... --as wl_uat3_20261218191604_v2` → exit 0.
- Blocks landed under `$PUB/.local/share/eyg/blocks/<cid>` (both CIDs present).
- Contract line in both reports: "contract: none reachable - the checker's default table". Run from cwd `/tmp/eyg-uat-wl-20261218-191604/work` (no `spec/builtins.json` there) — the cwd-sensitive wart the mission flags; recorded.

### S1e — serve the module bytes at the anchor — RESOLVED
- Pre-GET both target paths: 404 (did not exist before the write).
- `curl -X POST -H "Authorization: Bearer fixture" --data-binary @<block> .../modules/<cid>` → 201 for both CIDs.
- GET back → 200 for both. Paths: `/.well-known/eyg/modules/baguqeera246...77q`, `/.well-known/eyg/modules/baguqeeraglq...x6q` (under the fixture anchor www).

### S1f — the genesis record — RESOLVED
```
$ HOME=$PUB EYG_ORIGIN=http://127.0.0.1:1 EYG_ANCHOR_TOKEN=fixture $CLI cultivar init wl_uat3_20261218191604 --key wl_uat3_20261218191604_pub --release 1.0.0=<v1-cid> --latest 1.0.0 --directory http://127.0.0.1:18940
exit 0
created record wl_uat3_20261218191604
  seq: 1
  cid: bafyreiefuy3fxzadmzkwfnytcje5mr35tu57ld5vmticdcn3zqkvaenary
  key: F78E27955C80598807EC28A4FC6D1AA172FD4E796F3732259361BF5821481E5A
  latest: 1.0.0
  placed at: http://127.0.0.1:18940
```
- keyid (record-tier fingerprint, NOT the signatory-show DER fingerprint): `F78E27955C80598807EC28A4FC6D1AA172FD4E796F3732259361BF5821481E5A`. Recorded in manifest.

### S1g — serve the public key — RESOLVED
- Public PEM extracted through the pipe only: `jq -r .keypair <credfile> | openssl pkey -pubout` (private key never printed, never copied out of the HOME).
- Pre-GET both paths: 404. POST (Bearer fixture) → 201 for both; GET back → 200 for both.
- Paths: `/.well-known/eyg/keys/F78E2795...E5A` and the lowercase twin `/.well-known/eyg/keys/f78e2795...e5a` (mirrors how the committed currency keys are served — both cases present there).

### S1h — the chain renders — RESOLVED
```
$ HOME=$PUB EYG_ORIGIN=http://127.0.0.1:1 $CLI cultivar show wl_uat3_20261218191604
exit 0
name: wl_uat3_20261218191604
chain: 1 record(s), verified
seq 1  bafyreiefuy3fxzadmzkwfnytcje5mr35tu57ld5vmticdcn3zqkvaenary
  latest: 1.0.0
  keys:   active=F78E2795...E5A threshold=1 next=-
  sigs:   verifies
  releases:
    1.0.0  baguqeera246...77q  accepts: []
```

### S2a — first contact, fingerprint mode — RESOLVED
```
$ HOME=$SUB EYG_ORIGIN=http://127.0.0.1:1 $CLI cultivar resolve wl_uat3_20261218191604 --directory http://127.0.0.1:18940 --fingerprint F78E2795...E5A
exit 0
resolved wl_uat3_20261218191604 from the directory
  record: bafyreiefuy...nary (seq 1)
  key: F78E2795...E5A
  module: baguqeera246...77q (1.0.0) - landed in the store
  pinned: when the directory loses the record bytes, a later resolve answers through the witness tier
```
- Uppercase keyid accepted. Pin at `$SUB/.config/eyg/trust/wl_uat3_20261218191604.json`; module block, record registry, name file and record-block all present under `$SUB/.local/share/eyg/`.

### S2b — consumption by name, offline — RESOLVED
- Consumer file `$SUB/consume.eyg`: `let {rent_payment, format, dollars_to_cents} = @wl_uat3_20261218191604` then three `perform StandardOut(...)` lines with explicit `"\n"` (the builtins-reference idiom; StandardOut prints the string verbatim).
- Command: `cd $SUB && HOME=$SUB EYG_ORIGIN=http://127.0.0.1:1 $CLI run consume.eyg` → exit 0, offline (dead origin):
```
RENT 135000
FORMAT $1350.00
DOLLARS 4500
```
- Dead end recorded: first attempt omitted the `"\n"` and the three lines concatenated (`RENT 135000FORMAT $1350.00DOLLARS 4500`). The guides were right about this — the builtins idiom and first_program.md both carry the newline inside the string; my first pass dropped it. Not a guide bug.
- DOC divergence (see Findings): `guides/packages.md` says resolve does NOT land a record-registry entry and an app importing by name "still lands a bundle with `eyg add`". In fact `cultivar resolve` landed `$SUB/.local/share/eyg/names/wl_uat3_20261218191604.json` ({seq, record_cid, key}) and `@wl_uat3_20261218191604` resolved offline with no `eyg add` at all. The guide under-promises what the product does.

### S3a — publish v1.1.0 — RESOLVED
- v2 module block was already served at the anchor in 1e (GET 200 re-verified).
```
$ HOME=$PUB EYG_ORIGIN=http://127.0.0.1:1 EYG_ANCHOR_TOKEN=fixture $CLI cultivar publish wl_uat3_20261218191604 --key wl_uat3_20261218191604_pub --release 1.1.0=<v2-cid> --latest 1.1.0 --directory http://127.0.0.1:18940
exit 0
published wl_uat3_20261218191604
  seq: 2
  cid: bafyreif5xxc3opgejxbwla362u7qexy6wk2uvtiztfhnl2qz5tnna4f754
  releases added:
    1.1.0  baguqeeraglqraz5ogomzu25dim2u4dcqmarpfrccmd5nvu6f7sbs2kqanx6q
  placed at: http://127.0.0.1:18940
```

### S3b — the subscriber receives it, additively — RESOLVED
- WITHOUT --force: exit 1, refusal: "`wl_uat3_20261218191604` is already pinned to key F78E2795...E5A; resolve will not overwrite a pin - pass --force to overwrite it". The pin WOULD have moved (seq 1 -> 2, new latest module), so this is a real update behind the pin-overwrite guard, not a no-op refresh demanding force. The refusal names the pin's key and the flag.
- WITH --force: exit 0 — "resolved ... from the directory, record bafyreif5xx...754 (seq 2), module baguqeeraglq...x6q (1.1.0) - landed in the store".
- Append-only verified: blocks/ carries BOTH module CIDs; record-blocks/ carries BOTH record envelopes; the v1.0.0 module block is byte-identical to the publisher's copy (`cmp` IDENTICAL).
- Pin state: trust file `seq_high_water: 2`; `eyg trust list` → "wl_uat3_20261218191604 key F78E2795...E5A from http://127.0.0.1:18940 seq >= 2". names/ file now seq 2.

### S4a — genesis again on an existing chain — REFUSED-AND-NAMED
```
$ HOME=$PUB EYG_ORIGIN=http://127.0.0.1:1 EYG_ANCHOR_TOKEN=fixture $CLI cultivar init wl_uat3_20261218191604 --key ... --release 1.0.0=<v1-cid> --latest 1.0.0 --directory <anchor>
exit 1
a record for wl_uat3_20261218191604 already exists locally; `eyg cultivar publish` extends it - `eyg cultivar init` makes genesis, once
```
Cause named; nothing moved (chain still seq 2, verified after probes).

### S4b — changed mapping under an existing token — REFUSED-AND-NAMED
```
$ HOME=$PUB ... $CLI cultivar publish wl_uat3_20261218191604 --key ... --release 1.0.0=<v2-cid> --directory <anchor>
exit 1
the token 1.0.0 already names a different CID: releases are append-only, and a changed mapping is a fork
```
Cause named; refused before signing, per the guide's "a token the old record carried may never change CID".

### S4c — wrong fingerprint in a fresh HOME — REFUSED-AND-NAMED
```
$ HOME=$W/sub-4c EYG_ORIGIN=http://127.0.0.1:1 $CLI cultivar resolve wl_uat3_20261218191604 --directory <anchor> --fingerprint 000...000
exit 1
the pointer for `wl_uat3_20261218191604` names key F78E27955C80598807EC28A4FC6D1AA172FD4E796F3732259361BF5821481E5A, not the fingerprint you were told (0000000000000000000000000000000000000000000000000000000000000000); nothing is pinned
```
Names the pointer's key, the told fingerprint, and the consequence. Fresh HOME `sub-4c` contains ZERO files (only the directory itself; `find` lists nothing inside).

### S4d — missing-key form (no --fingerprint, no --key) — REFUSED-AND-NAMED
```
$ HOME=$SUB EYG_ORIGIN=http://127.0.0.1:1 $CLI cultivar resolve wl_uat3_20261218191604 --directory <anchor>
exit 1
resolve needs the key, one way or another: --fingerprint <fp> for the out-of-band form, --key <pubkey> to supply the key directly
```

### S4e — name the anchor has never heard of — REFUSED-AND-NAMED
```
$ HOME=$SUB EYG_ORIGIN=http://127.0.0.1:1 $CLI cultivar resolve wl_uat3_20261218191604_nonexistent --directory <anchor> --fingerprint 111...111
exit 1
the directory answered 404 for the pointer of `wl_uat3_20261218191604_nonexistent`
```

### After all probes
- Pin unchanged: trust file `seq_high_water` still **2**; chain still seq 2.

## S5 — reference lookup (guides/builtins_reference.md alone)

### L1 — turn integer 450000 into the string "450000" — FIRST-TRY
- Builtin: `!int_to_string` — guide signature `(Integer) -> String` (Integers table).
- Program: `perform StandardOut(!string_append("L1 ", !int_to_string(450000)))`
- Expected: `L1 450000` — Actual: `L1 450000` (exit 0)

### L2 — split "rent:135000:30" at the FIRST ":" — FIRST-TRY
- Builtin: `!string_split_once` — guide: "Splits on first occurrence; `Error({})` if the separator is absent", result `Ok({pre, post})`. (The other split, `!string_split`, returns {head, tail} — wrong shape for this need; the guide distinguishes them.)
- Program: match on `Ok({pre, post})`, one `perform StandardOut`.
- Expected: `L2 rent 135000:30` — Actual: `L2 rent 135000:30` (exit 0)

### L3 — parse "17" as integer; what does "abc" give — FIRST-TRY
- Builtin: `!int_parse` — guide: `(String) -> Ok(Integer) | Error({})`, "Returns `Error({})` on bad input."
- Program: two `match` expressions bound by `let`, one `perform StandardOut`.
- Expected: `L3 17 ERR` — Actual: `L3 17 ERR` (exit 0)

### L4 — add up [7, 5, 3] with the list builtin — FIRST-TRY
- Builtin: `!list_fold` — guide: `(List(a), b, (a, b) -> b) -> b`, "Standard left-fold. There is no map or each builtin."
- Program: `!list_fold([7, 5, 3], 0, (a, acc) -> { !int_add(acc, a) })`, one `perform StandardOut`.
- Expected: `L4 15` — Actual: `L4 15` (exit 0)

### L5 — how long is "héllo", in the unit the language counts — FIRST-TRY
- Builtin: `!string_length` — guide: `(String) -> Integer`, note "Length in graphemes." (Not bytes: `!binary_size` after `!string_to_binary` would give 6 for the UTF-8 encoding.)
- Program: `perform StandardOut(!string_append("L5 ", !int_to_string(!string_length("héllo"))))`
- Expected: `L5 5` — Actual: `L5 5` (exit 0)

## Findings

### F1 — DOC bug: `guides/packages.md` says `cultivar resolve` does not make `@name` resolve; it does
- **Guide statement** (guides/packages.md, "What lands" for first contact): "What does not land: a record-registry entry - `@hello` in a program still rides the lockfile, record-registry and hub ladder at the top of this page, so an app that imports the cultivar by name still lands a bundle with `eyg add`".
- **Actual**: after `cultivar resolve --directory <anchor> --fingerprint <keyid>` in a fresh subscriber HOME (no `eyg add` ever run there), a consumer file whose only reference is `@wl_uat3_20261218191604` ran offline (dead origin) and printed the correct three lines. The resolve landed `$SUB/.local/share/eyg/records/<name>.json`, `names/<name>.json` and `record-blocks/<cid>` alongside the module block. Ladder probe: moving `names/<name>.json` aside did not break the run either (restored afterwards) — the record-tier landing carries `@name` resolution without the bundle track.
- **Severity**: DOC bug (misleading guide statement — it tells a developer they must still `eyg add` a bundle to consume by name, while the product resolves the name from the record-tier landing). The product over-delivers; the guide under-promises.

### Observations (not findings)
- **1d contract line is cwd-sensitive, as flagged**: run from `/tmp/.../work` the add report said "contract: none reachable - the checker's default table". The guide documents this exactly ("the override, then `$EYG_BUILTINS`, then the repository's `spec/builtins.json`. With no file reachable... the report says so"), and the report was explicit about the premise it used. Documented behavior, explicitly reported — no severity.
- **3b no-force refusal wording**: "resolve will not overwrite a pin - pass --force to overwrite it". The pin's KEY did not change; what would have moved is the record seq (1 -> 2) and the latest module. A developer could read "will not overwrite a pin" as "nothing would change" and skip the update. The flag is named and the pin's key is named, so the pass verdict stands; noted as wording polish.
- **2b first attempt** omitted the `"\n"` in `perform StandardOut` and the lines concatenated; the guides (builtins idiom, first_program.md) were right — the newline is part of the printed string. No severity.

## What worked well
- The whole record-tier ceremony ran end to end against the fixture anchor with nothing but the guides: signatory recipe, bundle, add, module serving, genesis record, key serving, chain render, resolve, update, additive delivery.
- Every refusal named its cause: dead-origin signatory creation (naming the origin it tried), fork attempt ("a changed mapping is a fork"), wrong fingerprint (names the pointer's key, the told fingerprint, and "nothing is pinned"), missing key form (names both accepted forms), unknown name (the directory's 404).
- Append-only delivery held: after the seq-2 update the subscriber store carries both module blocks and both record envelopes, and the v1.0.0 block is byte-identical to the publisher's copy.
- The fingerprint trap is well signposted: the publishing guide explicitly warns that `signatory show` prints a DIFFERENT fingerprint (hub tier, over DER) than the record-tier keyid consumers need — following it, the init summary's `key:` hex was the right value and resolve accepted it.
- All five builtin lookups were FIRST-TRY from `guides/builtins_reference.md` alone: signatures, the Ok/Error conventions, the graphemes note, and the "no map/each — fold" idiom were all accurate.
- `perform StandardOut` prints verbatim, matching every guide example; module destructuring (`let {rent_payment, ...} = @name`) matches the guide's worked form.

## S6 — stretch

### S6a — compile to JavaScript — RESOLVED
- `compile --out` is not a flag (usage refusal); plain `compile <file>` emits the JS on stdout.
- `compile lookup-L4.eyg` REFUSED with cause named: "StandardOut is not an effect this runtime compiles / hint: compiled code has no host: the effects it can perform are Alert, Log - run this program with `eyg run`..." — accurate diagnostic, names the allowed effects.
- `compile -c '!int_multiply(6, 7)'` → `(6 * 7)` — exactly what the builtins reference promises.
- Wrote `$W/s6mod.eyg` (list_fold + `perform Log`), `compile s6mod.eyg > s6mod.mjs` (70 lines), ran the artifact: **bun → `L4 15`, exit 0; node → `L4 15`, exit 0.**

### S6b — live-scripting feel — RESOLVED
- `$W/s6live.eyg`: run → `answer 42` (123 ms), `sed -i` change 21→58 in place, re-run → `answer 116` (103 ms). Edit/re-run loop is sub-150 ms; no state to reset between runs.
