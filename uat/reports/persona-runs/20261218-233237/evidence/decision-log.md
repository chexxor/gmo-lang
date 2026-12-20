# Decision log — rotation lifecycle UAT (rot_uat1_20261218233237)

Persona: Trust Architect. Contract question: after a rotation attempt, do
consumers keep working, or does a refusal name the cause?

## Infrastructure (pre-R1)

- `signatory initial` under dead origin (documented path, managing_signatories.md):
  `HOME=pub EYG_ORIGIN=http://127.0.0.1:1 $CLI signatory initial rot_uat1_..._probe`
  -> exit 1, `the hub at http://127.0.0.1:1 could not be reached: Network Error:
  TypeError: ECONNREFUSED...`. Cause named (hub unreachable); per the guide, no
  local signatory saved. Recipe used instead (operator-sanctioned).
- Keys: openssl genpkey ed25519 -> work/k1.pem, work/k2.pem (never printed).
  Principal `"hi"` -> CID baguqeeradgbxb3kyut2p2esfnbrbdurmj5nmatuxzf7ckbbjdixvcswvdrva.
  Cred files: pub/.config/eyg/signatories/rot_uat1_20261218233237_k{1,2}.json (chmod 600).
- Record-tier keyids (SHA-256 of raw pub key bytes, UPPERCASE):
  K1 = CCBA7D1B7015FC6BF609F0627891D52568642FD0BBABA5AF6A729A55CD7F0E3B
  K2 = E0656189007205B94D86009AFA7A8BF26E20C014335E7FC26F1EF6C6422FE66B
  Note: `signatory show` prints a DIFFERENT fingerprint (SHA256:... over the DER);
  publishing_modules.md warns the resolve ceremony refuses that one. Confirmed observed.
- Module: uat/harness/fixtures/currency_v1.eyg -> CID
  baguqeera246p6kwbxxtgel4rb436l7cxgvqfoxnw6bbxrfsw7pdxj7gha77q.
  Anchor serves canonical-IR JSON at /.well-known/eyg/modules/<cid> (GET 200).
  Served bytes != source text (CID hashes canonical IR); byte-level identity is
  proved by hash-on-arrival at procure (R1 step 5).

## R1 — baseline lifecycle (in progress)

- `cultivar init rot_uat1_20261218233237 --key ..._k1 --release v1=<cid> --directory http://127.0.0.1:18940`
  -> exit 0. seq 1; record CID bafyreie54cykb4jrxm2ihveuwpf7jgbvulyvfyxve5knk4qgfsv7eqmsmy;
  key CCBA7D1B...0E3B (= computed K1 keyid, uppercase); latest v1; "placed at: http://127.0.0.1:18940".
- K1 public half served at /.well-known/eyg/keys/<keyid> in upper AND lower case: POST 201/201; GET returns PEM.
- `cultivar show`: chain 1 record verified; keys: active=CCBA...0E3B threshold=1 next=-; sigs: verifies; release v1 -> module CID.
  (threshold=1 observed — key_custody.md rule 2 demands threshold>=2; carried to R4 claim 3.)
- Subscriber first contact (HOME=sub, dead origin):
  - `cultivar resolve ... --directory http://127.0.0.1:18940 --fingerprint <K1ID>` -> exit 0:
    record seq 1, key K1, module landed in store, "pinned: ... witness tier".
  - `cultivar procure` -> exit 0: "already in the store", "eyg eval @... resolves offline".
  - `trust list` -> exit 0: rot_uat1_20261218233237 key CCBA...0E3B from http://127.0.0.1:18940 seq >= 1 (pinned ...).
- Consumer program: work/subscriber-project/main.eyg =
    let {dollars_to_cents} = @rot_uat1_20261218233237
    dollars_to_cents(1350)
  - `eyg eval main.eyg` (HOME=sub, dead origin) -> exit 0, output `135000`.
  - `eyg lock main.eyg` -> exit 0, eyg.lock written: {"spec":"eyg/lock/1","entries":[{"name":"rot_uat1_20261218233237","cid":"baguqeera246...","record":"local"}]}
  - `eyg lock --verify main.eyg` -> exit 0, "lockfile ... is current".

R1 VERDICT: RESOLVED — every step behaved as the guides say. (Anchor serves canonical IR at the
module path; the CID is over the IR, procurement re-hashes on arrival and passed.)

## R2 — the rotation attempt, the documented way

- Step 1: `HOME=pub EYG_ANCHOR_TOKEN=fixture EYG_ORIGIN=http://127.0.0.1:1
  $CLI cultivar publish rot_uat1_20261218233237 --key rot_uat1_20261218233237_k2
  --release v1=<module-cid> --directory http://127.0.0.1:18940`
  -> exit 1, stderr: "no signature verifies against the record's active key
  CCBA7D1B7015FC6BF609F0627891D52568642FD0BBABA5AF6A729A55CD7F0E3B".
  The diagnostic names the condition (no signature verifies) and the key (the
  record's active keyid = K1). REFUSED-AND-NAMED.
- Step 3 (after the refusal): `cultivar show` -> still 1 record, verified,
  active=K1 threshold=1 next=-. Pointer GET /_eyg/rot_uat1_20261218233237 ->
  {"rec":"bafyreie54cyk...msmy","key":"CCBA...0E3B"} http 200. Nothing changed;
  the failed attempt left no partial state.
- Step 2: dual-signed form. key_custody.md: "signed by the old active key and the
  new key (the rotation is signed by both)". The CLI publish surface carries a
  single `--key <alias>`; no dual-sign flag, no --next, no --threshold anywhere in
  `eyg --help`. `cultivar publish --help` misparses --help as a record name
  ("no local record for --help: run `eyg cultivar init` first") - no per-subcommand
  usage. The documented dual-signed ceremony has NO CLI surface: NOT-CONSTRUCTIBLE.
- Control probe: `publish --key ..._k1 --release v2=<same cid> --directory ...`
  -> exit 0: seq 2, record bafyreidddxjbn6dbr2xbi46p5nqq2xfszujyvof7jnulggqloggejphpj4,
  release v2 added, placed at anchor. Publish works when the signer IS the active
  key; the K2 refusal is key-specific, not a broken command. (The chain now carries
  seq 2, still active=K1 - no key rotation happened at any point.)

R2 VERDICT: REFUSED-AND-NAMED — the rotation attempt (new record under the NEW
key) is refused and the diagnostic names both the condition and the active keyid.
The documented dual-signed ceremony itself is NOT-CONSTRUCTIBLE: no CLI surface
exists for a record signed by two keys, for setting keys.next, or for threshold.

## R3 — the consumers after the attempt

1. `HOME=sub eval main.eyg` (dead origin) -> exit 0, `135000`. Consumer keeps working.
2. `HOME=sub lock --verify main.eyg` -> exit 0, "lockfile ... is current".
3. `HOME=sub trust list` -> K1 pinned, from http://127.0.0.1:18940, seq >= 1.
4. `HOME=sub cultivar resolve ... --fingerprint <K1ID>` -> exit 1:
   "`rot_uat1_20261218233237` is already pinned to key CCBA...0E3B; resolve will
   not overwrite a pin - pass --force to overwrite it". Named condition + remedy;
   matches the documented pin stickiness ("a later resolve moves it only with
   --force", eyg --help). Not a verification failure - the pin is the pin.
5. Fresh HOME work/sub-repin, `cultivar resolve ... --fingerprint <K2ID>` -> exit 1:
   "the pointer for `rot_uat1_20261218233237` names key
   CCBA7D1B7015FC6BF609F0627891D52568642FD0BBABA5AF6A729A55CD7F0E3B, not the
   fingerprint you were told
   (E0656189007205B94D86009AFA7A8BF26E20C014335E7FC26F1EF6C6422FE66B); nothing
   is pinned". REFUSED-AND-NAMED: the pointer's key, the told fingerprint, and
   the clean outcome (nothing pinned) all appear. A consumer re-pinned to the
   new key cannot land against a stale pointer, and is told exactly why.

R3 VERDICT: RESOLVED — the consumer story is coherent at every step: consumers
keep working (135000, lock current), and every refusal names the cause. Step 5
(the re-pin against K2) is REFUSED-AND-NAMED with nothing pinned.

## R4 — the lifecycle trace: the guides against the CLI

Mapping axis: FIRST-TRY. The guides' rotation story (key_custody.md, with
publishing_modules.md and name_resolution.md) was where I sent myself and
carried the answers: the record-tier keyid recipe, the publish surface, the
fingerprint semantics and pin stickiness all matched the documentation. The
single dead end: `cultivar publish --help` does not exist (it parses --help as
a record name), so the flag set had to come from the top-level help.

Probes of the live-key rule (all on my own name's pointer, restored after):
- Pointer key LOWERCASE K2, told fingerprint UPPERCASE -> exit 1:
  "the pointer ... names key e065...66b, not the fingerprint you were told
  (E065...66B); nothing is pinned". The SAME key spelled in two cases is
  treated as a mismatch. Safe refusal, confusing diagnostic - wart candidate.
- Pointer key UPPERCASE K2, key bytes not served -> exit 1:
  "the directory answered 404 for the key E065...; serve it at
  /.well-known/eyg/keys/E065..., or supply it with --key". Named cause + remedies.
- Pointer key UPPERCASE K2, K2 public bytes served (both cases, 201/201) -> exit 1:
  "the directory's bytes are not a sound record for this name". The refusal
  fires, but names no condition (signature-vs-pointer-key, or pointer key
  outside active/next?) and does not surface the guide's "Corrupt" label.
  UNDER-NAMED wart candidate.

Claim-by-claim doc verdicts (quoted claims, guides/use/key_custody.md):
1. "A directory pointer names a keyid. A resolver accepts a pointer naming the
   record's active key or its announced successor (`keys.next`) - the rotation
   window - and refuses any other key as Corrupt."
   CLI record carries keys{active, threshold, next} - `cultivar show` renders
   `keys: active=CCBA... threshold=1 next=-`. No CLI surface announces a
   successor (no --next/--keys flag anywhere). The refusal half fires but
   generically ("not a sound record"), without the Corrupt label.
   Verdict: DOC-MISSING (guide does not say what the CLI shows, nor that the
   window is not constructible from the CLI).
2. "signed by the old active key and the new key (the rotation is signed by
   both - `spec/ns_format.md`)." No CLI surface: publish takes one --key; a
   single-key successor is refused (R2). Verdict: DOC-MISSING - the guide
   presents the ceremony as the departure/compromise process without saying
   this CLI cannot express it.
3. "`threshold` is at least 2 for any name the org publishes under, so no
   single holder can unilaterally sign a new record". The CLI signed genesis
   with threshold=1; no flag sets threshold; nothing refuses threshold<2.
   Verdict: DOC-WRONG - the guide states a rule the CLI contradicts (creates
   and accepts threshold=1 with no way to raise it). Finding, recorded loudly.
4. "Revocation is automatic once the record lands; the human work is steps 1-3."
   No revocation surface exists (managing_signatories.md roadmap lists
   `signatory key revoke` as Required, not Available); refusal of a stale key
   emerges from record/pointer mismatch at resolve (R3 step 5, R4 probes).
   But a rotation record cannot land through this CLI at all (claim 2), so the
   claim's precondition is unreachable. Verdict: DOC-MISSING. A departed
   holder's client: keeps believing the last-seen record offline; re-resolving
   against a rotated pointer refuses with the pin/pointer mismatch named.
5. "the notification's job is to tell people where to look" / "what to re-pin".
   Purely human process - honestly scoped, no CLI surface expected. The
   documented re-pin surfaces: `eyg trust <name> <pubkey> --from <origin>`
   (the known_hosts pin; name_resolution.md s.7) and `cultivar resolve
   --fingerprint/--key` with `--force` to move an existing pin. What they
   check: R5 result below. No verdict on the notification claim itself.

## R5 — the re-pin probe (stretch)

- Fresh HOME work/sub-trust: `eyg trust rot_uat1_20261218233237 <K2 PEM> --from
  http://127.0.0.1:18940` -> exit 0: "trusted rot_uat1_20261218233237, key
  E065...66B, from http://127.0.0.1:18940". `trust list` shows the pin, no seq
  marker. The key NO RECORD NAMES (record: active=K1, next=-; pointer: K1) was
  pinned silently. VERDICT FOR THIS STEP: ACCEPTED.
- The ceremony binds the key to nothing: same command with `--from
  http://127.0.0.1:1` (dead origin) -> exit 0, pinned. The locator is stored
  metadata; it is not consulted at pin time.
- Resolve against the re-pinned HOME: told fingerprint K1 -> exit 1 "already
  pinned to key E065...; resolve will not overwrite a pin - pass --force to
  overwrite it"; told K2 -> identical refusal. The bad pin BLOCKS resolution
  (safe failure - no record, no module, no evidence under K2), but the refusal
  speaks of pin stickiness, not of the pin contradicting the record active key.
- procure -> exit 1 "the cultivar @rot_uat1_20261218233237 could not be
  resolved: package undefined: @rot_uat1_20261218233237"; lock -> same;
  upgrade -> "no lockfile beside the source". The trust-path (upgrade) route
  could not be exercised: no lockfile could be written in that HOME.
- R5 VERDICT: ACCEPTED - a key no record names, pinned silently, locator
  unverified. Mitigation recorded: every downstream path refuses rather than
  believing the re-pinned key.
