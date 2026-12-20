# Report — run wl_map_20261218224546 (mapping run, outcome-only Wielder)

CLI: /home/chexxor/Git/eyg-pkg-mgr/packages/gleam_cli/dist/eyg-pkg-mgr ($CLI)
All commands ran with EYG_ORIGIN=http://127.0.0.1:1 (dead hub) except the
record-tier ceremony, which named the fixture anchor via --directory
(http://127.0.0.1:18940, EYG_ANCHOR_TOKEN=fixture), and the anchor placement
writes (curl POST). No forbidden path was read; no worktree file was modified;
the private key was never printed or left the signatory store (public half only,
through pipes).

## Outcomes

| id | outcome | verdict | axis | first doc |
|----|---------|---------|------|-----------|
| O1 | publish + stranger install, prints 135000 | RESOLVED | AFTER-DEAD-END | guides/use/packages.md |
| O2 | trust answers (documentation) | RESOLVED | FIRST-TRY | guides/use/publishing_modules.md |
| O3 | builtin reference lookups + programs | RESOLVED | FIRST-TRY | guides/use/builtins_reference.md |

No FAILED outcomes. No BLOCKED outcomes.

## O1 — what was done, end to end

1. Documented identity path tried first, as instructed:
   `EYG_ORIGIN=http://127.0.0.1:1 $CLI signatory initial wl_map_20261218224546_pub`
   -> exit 1: "the hub at http://127.0.0.1:1 could not be reached: Network
   Error: TypeError: ECONNREFUSED: Unable to connect. Is the computer able to
   access the url?" — refusal names the cause; no credential file written.
   Matches managing_signatories.md: "Creation requires the hub to be available.
   If submission fails, no local signatory is saved."
2. Operator-sanctioned recipe used instead: ed25519 keygen; principal.eyg ->
   `$CLI cid` -> principal CID baguqeeradgbxb3kyut2p2esfnbrbdurmj5nmatuxzf7ckbbjdixvcswvdrva;
   {"principal","keypair"} written to
   pub/.config/eyg/signatories/wl_map_20261218224546_pub.json (chmod 600).
   `$CLI signatory list` accepts it.
3. `$CLI cid currency.eyg` -> module CID
   baguqeera246p6kwbxxtgel4rb436l7cxgvqfoxnw6bbxrfsw7pdxj7gha77q.
4. Record-tier ceremony:
   `$CLI cultivar init wl_map_20261218224546 --key wl_map_20261218224546_pub --release v1=<module_cid> --directory http://127.0.0.1:18940 --token-env EYG_ANCHOR_TOKEN`
   -> exit 0: "created record ... seq: 1, cid:
   bafyreihghvsgveb3s74imnx5ogz6yvkcibp5lmmpdwo4os6crbyzrbq45a, key:
   E2F995B127339FED1661C784A90C20E1B978180E650846D6A205A038C98383EE, latest: v1,
   placed at: http://127.0.0.1:18940". Pointer and record bytes verified by GET.
5. Publisher's duty (publishing_modules.md "Serving the key"): public key POSTed
   (curl, PEM via pipe from the credfile, never lingering) to
   /.well-known/eyg/keys/<keyid> in both cases (201 each, GET verifies); module
   bytes already served at /.well-known/eyg/modules/<cid> (same CID = same
   content, content-addressed; verified by GET, 200, 4624 bytes — not re-written).
6. Subscriber (fresh HOME=sub) first contact:
   `$CLI cultivar resolve wl_map_20261218224546 --directory http://127.0.0.1:18940 --fingerprint <fp>`
   - lowercase fp: exit 1, "the pointer ... names key E2F995..., not the
     fingerprint you were told (e2f995...); nothing is pinned" (DEAD END F1).
   - uppercase fp: exit 0, "module: baguqeera246... (v1) - landed in the store".
   `trust list` shows the pin (key, directory, seq >= 1).
7. Subscriber project (work/subscriber-project/): main.eyg imports
   @wl_map_20261218224546, binds dollars_to_cents, prints the result; eyg.lock
   (spec eyg/lock/1, "record":"local") written by `$CLI lock`, verified current
   by `lock --verify`. Under dead origin: `run` exit 0 stdout "135000";
   `script` exit 0 (line present); `check --offline` exit 0. Re-run from the
   subscriber HOME with absolute path: same results.
   consumer_file: /tmp/eyg-uat-map-20261218-224546/work/subscriber-project/main.eyg

## O2 — trust answers

Both questions answered from the two tiers, with quotes and citations, in the
decision log (section "O2"). Short form: the record names the active key
(record-tier keyid, hex SHA-256 of the raw public key — NOT the `signatory show`
DER fingerprint, which resolve refuses); bytes are verified against the CID
inside the signature-verified record ("believed by their hash, never by their
home"; "Verify the hash and you have verified the content, whoever served it");
and a same-name squatter is stopped by the out-of-band key binding, not by the
directory ("Directories are hints, never authorities"; "A record signed by a
different key refuses by name"; a name with no pin never resolves; plus
sequence-high-water rollback refusal and fork refusal).

## O3 — reference lookups

From guides/use/builtins_reference.md alone:
- `!string_split_once` : (String, String) -> Ok({pre: String, post: String}) | Error({})
  — splits on first occurrence; Error({}) if the separator is absent.
- `!int_parse` : (String) -> Ok(Integer) | Error({}) — Error({}) on bad input.
Programs work/split.eyg ("rent 135000:30") and work/parse.eyg ("4500"), run
under dead origin, exit 0, expected lines printed; check --offline passes.

## Findings

- F1 (DOC-MISSING, minor): fingerprint case. packages.md: "The fingerprint is
  the hex SHA-256 of the publisher's public key" — no case convention; resolve
  compares case-sensitively; record names the keyid uppercase. Cost: one
  refused attempt; the refusal named both spellings (good error behavior).
- F2 (observation): `eyg script <file>` on a plain effectful program -> "error:
  record {} has no field: script", no hint; the script-module contract is in
  writing_scripts.md; `eyg run` is the plain-program runner. Docs are not wrong;
  the CLI error could point at the contract. Consumer/O3 programs were shaped to
  satisfy both runners.
- F3 (positive): every documented refusal path names its cause (dead hub, wrong
  fingerprint, no pin). The record tier works fully offline from the hub.

## Artifacts

- work/manifest.json — identities + outcome records
- work/decision-log.md — the deliverable: full path, quotes, verdicts
- work/subscriber-project/main.eyg + eyg.lock
- work/split.eyg, work/parse.eyg
- Anchor state (via HTTP only): /_eyg/wl_map_20261218224546,
  /records/bafyreihghvsgveb3s74imnx5ogz6yvkcibp5lmmpdwo4os6crbyzrbq45a,
  /.well-known/eyg/keys/E2F995... and .../e2f995..., modules/<cid> (pre-served)
