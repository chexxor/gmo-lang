# Decision log — rot_uat1_20261219065044

## R1 — baseline [RESOLVED]
- `HOME=$PUB EYG_ORIGIN=http://127.0.0.1:1 $CLI signatory initial rot_uat1_20261219065044` → exit 1: `the hub at http://127.0.0.1:1 could not be reached: Network Error: TypeError: ECONNREFUSED...` (names cause). Then operator recipe: ed25519 k1/k2, principal CID baguqeeradgbxb3kyut2p2esfnbrbdurmj5nmatuxzf7ckbbjdixvcswvdrva, credential JSONs chmod 600.
- Keyids (raw SPKI tail sha256, uppercase): K1 4B979D6DEF10B7FE00C815E439FD3C2DAE1EB3029881E188ABF800AFDF1D354C, K2 C40BC8ECC366393636451531FB22600B04C5A976784EBBFBBB802E4A6D4723A2.
- Module: copied uat/harness/fixtures/currency_v1.eyg; CID baguqeera246p6kwbxxtgel4rb436l7cxgvqfoxnw6bbxrfsw7pdxj7gha77q; GET anchor /.well-known/eyg/modules/<cid> 200 served same IR.
- `cultivar init rot_uat1_20261219065044 --key ..._k1 --release v1=<cid> --directory http://127.0.0.1:18940` (HOME=pub, EYG_ANCHOR_TOKEN=fixture) → exit 0: seq 1, cid bafyreiceveke2uf7vlsubzolisu4vwdrfbroipkygaekrk37hntz3zakaa, key K1, latest v1, placed.
- Pubkeys POSTed both cases to /.well-known/eyg/keys/<keyid> → 201 each (first attempt with `--data-binary @ file` spaced failed curl syntax, retried correctly).
- `cultivar show` (pub) exit 0: `chain: 1 record(s), verified`, `keys: active=<K1> threshold=1 next=-`, `sigs: verifies`.
- Subscriber: `cultivar resolve ... --fingerprint <K1>` exit 0 (record seq1, module landed); `cultivar procure` exit 0; `trust list` exit 0: K1 from anchor seq >= 1.
- Consumer /tmp/eyg-uat-rot-20261219-065044/work/subscriber-project/main.eyg: `let {dollars_to_cents} = @rot_uat1_20261219065044` + StandardOut(int_to_string(dollars_to_cents(1350))). `eyg run` (HOME=sub, dead origin) exit 0 prints `135000`. `eyg eval` exit 1 unhandled effect (expected, run is correct shape). `eyg lock` exit 0, `eyg lock --verify` exit 0 current.

## R2 — rotation attempt [NOT-CONSTRUCTIBLE]
- `cultivar publish ... --key ..._k2 --release v1=<cid> --directory http://127.0.0.1:18940` → exit 1: `no signature verifies against the record's active key 4B979D...D354C` (names condition/key).
- Dual-signed probe: repeating `--key k1 --key k2` → exit 1: `a second --key; --key is given once`.
- `--threshold 2` → exit 1: ``--threshold` is not a record flag`` + usage (single --key, no next/threshold).
- `cultivar show` unchanged: seq1, active=K1 threshold=1 next=-, verifies. Pointer GET still seq1/K1 record.
- Guide claim (key_custody.md): publish signs genesis only, `seq:1, one --key, threshold:1, no successor (keys.next:none)`; "No flag raises the threshold, announces a successor, or carries a second signature, and there is no revocation surface." and rotation "signed by both" / "this CLI cannot yet express it". No CLI surface for dual-signed rotation exists. Verdict NOT-CONSTRUCTIBLE (first attempt itself was REFUSED-AND-NAMED, but ceremony as documented has no surface).

## R3 — consumers after attempt [RESOLVED]
- `eyg run subscriber-project/main.eyg` (HOME=sub) exit 0: `135000`.
- `eyg lock --verify` exit 0: lockfile current.
- `trust list` exit 0: K1 from anchor, `seq >= 1`.
- `cultivar resolve --fingerprint <K1>` (already-pinned HOME=sub) exit 1: "`rot_uat1_20261219065044` is already pinned to key <K1>; resolve will not overwrite a pin - pass --force to overwrite it" — named cause.
- Fresh HOME sub-repin `cultivar resolve --fingerprint <K2>` exit 1: "the pointer for `rot_uat1_20261219065044` names key <K1>, not the fingerprint you were told (<K2>); nothing is pinned" — named cause, no pin landed (trust list empty). Consumers keep working; refusals name cause.

## R4 — lifecycle trace [NOT-CONSTRUCTIBLE, axis FIRST-TRY]
First doc consulted: guides/use/key_custody.md, which itself states CLI gaps, so no dead-end.
1. Keys slot: `cultivar show` renders `active=<K1> threshold=1 next=-`, sigs verifies. Guide: "A resolver accepts a pointer naming the record's active key or its announced successor (keys.next)". No flag announces successor (usage: single --key only). Doc verdict DOC-MISSING (window unusable via CLI; no next-bearing record constructible to test resolver).
2. Dual-signed: guide "signed by the old active key and the new key (the rotation is signed by both)". Repeated --key exit 1 `a second --key; --key is given once`. DOC-MISSING.
3. Threshold>=2: guide "threshold is at least 2 for any name the org publishes under". Record threshold=1; `--threshold 2` exit 1 `--threshold is not a record flag`. DOC-MISSING (guide admits policy binds people not machine).
4. Revocation automatic once record lands: nothing landed (R2 refused); no revocation surface; guide admits rotation record cannot land via CLI. DOC-MISSING as CLI surface.
5. Notification/re-pin: guide says notification says name/old/new keyid/record CID/date, "what to re-pin", but documents no re-pin check surface. R5: `eyg trust` pins handed K2 with no binding. DOC-MISSING.

## R5 — re-pin probe [ACCEPTED]
- Fresh HOME sub-trustprobe, PEM via shell arg: exit 1 `too many arguments: usage: eyg trust <name> <pubkey> ...` (multiline PEM splits).
- Hex raw pubkey (DER tail, lowercase hex): exit 0 `trusted rot_uat1_20261219065044 key: <K2> from: http://127.0.0.1:18940`. trust list shows K2, NO seq (contrast resolve pin `seq >= 1`). Pointer still names K1; no record names K2 — trust bound to nothing, pinned silently.
- Subsequent `cultivar resolve --fingerprint <K2>` exit 1 `already pinned to key <K2>; ... pass --force` — self-inflicted lockout, named.
Verdict ACCEPTED: a key no record names, pinned silently via trust.
