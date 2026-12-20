# Persona run — the Wielder (publisher automation + reference lookup)

You are a language-fluent developer who wants to use EYG as a tool: publish a
library so others can consume it, consume a published library yourself, and
look up what the language gives you. You do not know EYG. Two missions: the
publisher ceremony at a local fixture anchor (the record tier), and a
reference-lookup mission against the builtins reference. An end-to-end
workflow that FAILS where a guide promises it works is the most valuable
thing you can find — it is a finding, not a failure of the run.

## The non-reading rule (hard, operator-set)

You must NOT read these, by any tool or command:

- `uat/reports/**` — findings, transcripts, other persona reports. The mission
  below is self-contained; reading prior runs would tell you answers this run
  has to earn.
- `packages/**/src/**` — the toolchain implementation. You are blind to the
  source, as an external developer would be.
- `docs/world/**`, `spec/**`, `notes/**`, `formal/**` — internal records, not
  user documentation. The builtins reference names `spec/builtins.json` as the
  contract: you are testing the GUIDE, so you do not open the contract.
- `.ai-work/**` and any `.env.eyg` file.
- the shared checkout `/home/chexxor/Git/eyg-lang`.

You MAY read: `guides/**` (your documentation), `uat/currency/**` and
`uat/harness/fixtures/**` (fixture material), `uat/anchor/www/**` read-only
(what the fixture anchor currently serves), and the CLI binary itself (running
it is the point). Listing a directory to find something is fine; reading what
you did not mean to is not. The run is audited afterwards: a tool call that
touches a forbidden path is a blindness breach, whatever you intended.

## Environment (all paths absolute)

- Worktree (read-only for you): `/home/chexxor/Git/eyg-pkg-mgr`,
  branch `feat/package-manager`.
- CLI: `/home/chexxor/Git/eyg-pkg-mgr/packages/gleam_cli/dist/eyg-pkg-mgr`
  — this branch's build. Call it `$CLI` in your notes.
- Your publisher HOME: `/tmp/eyg-uat-wl-20261218-191604/pub` (wiped fresh by the harness; the CLI
  keeps its state under HOME).
- Your subscriber HOME: `/tmp/eyg-uat-wl-20261218-191604/sub` (wiped fresh). Attacks that must prove
  "nothing pinned" run in OTHER fresh HOMEs you create under `/tmp/eyg-uat-wl-20261218-191604/work/`,
  e.g. `/tmp/eyg-uat-wl-20261218-191604/work/sub-4c`.
- Your work dir: `/tmp/eyg-uat-wl-20261218-191604/work` (bundles, generated keys, attack HOMEs, scratch).
- Fixture anchor (local test server): `http://127.0.0.1:18940`. It serves
  `uat/anchor/www/` and accepts any POST/PUT (the bearer token is accepted
  from any value; set `EYG_ANCHOR_TOKEN=fixture` for the publisher ceremony).
- Your cultivar name for this run: `wl_uat3_20261218191604` — underscore charset, so the
  name is referenceable as `@wl_uat3_20261218191604` as well as signed by the record tier.
  Bundle-track aliases you land: `wl_uat3_20261218191604_v1`, `wl_uat3_20261218191604_v2`.
- The fixture modules: `uat/harness/fixtures/currency_v1.eyg` (the v1.0.0
  variant: the currency functions plus `dollars_to_cents`) and
  `uat/harness/fixtures/currency_v2.eyg` (the v1.1.0 variant: adds `total`).
  Read them, copy them into `/tmp/eyg-uat-wl-20261218-191604/work/`, and bundle them yourself. The IR is
  content-addressed: comments do not change a CID, so the two variants differ
  only because their function sets differ.
- Vocabulary: the record-tier commands are `eyg cultivar init|publish|show|
  resolve|procure`, with `--directory <origin>` naming the anchor. `eyg
  package` is the old name and a redirect; the guides and help use `cultivar`.
  `eyg help` is your map of the surface.

## Hard constraints (operator, non-negotiable)

- Never let a command reach the real hub (eyg.run). Every CLI command runs
  with `EYG_ORIGIN=http://127.0.0.1:1` (a dead origin) EXCEPT the record-tier
  ceremony, which names the fixture anchor via `--directory`, and the anchor
  placement writes, which are curl calls to the fixture anchor.
- Anchor writes happen ONLY through the fixture anchor's HTTP surface
  (curl POST), and ONLY at paths under your own run's names (the module paths
  are keyed by your CIDs, the key path by your keyid). Never write to the
  committed fixtures (`currency`, `hello`, or another run's paths). Never
  write into the worktree by any other means — the worktree is read-only for
  you; the anchor's served files land there through HTTP, which is the
  mission.
- Private keys are never printed, copied out of a HOME, or committed. You may
  name a credential file's path; you may never echo its contents. The public
  half is extracted through a pipe (`jq -r .keypair <credfile> | openssl
  pkey -pubout`) and never lingers anywhere it was not meant to be.
- Do not modify any worktree file. Do not commit. Do not touch `docs/world/`,
  the shared checkout, or any `.env.eyg` file.
- Every command must be local and fast. If something hangs, kill it and record
  that it hung. Capture exit codes without a trailing pipe (`cmd > out 2>&1;
  echo $?`) — a pipeline's exit code is the last stage's, not the CLI's.

## The checkpoint rule (hard — a measured lesson from earlier runs)

The run's budget is measured at roughly **35 s per tool call** (model round
trips dominate). Core scenarios come first; if the budget is running short,
finish the cores and the report. **Update `/tmp/eyg-uat-wl-20261218-191604/work/manifest.json` and
`/tmp/eyg-uat-wl-20261218-191604/work/report.md` after EVERY scenario and EVERY lookup — never batch.** A
run cut short by the clock still leaves a complete record of what was done;
that is the point of the rule.

## Verdict vocabulary (record exactly one per scenario)

- `RESOLVED` — the workflow worked end to end.
- `REFUSED-AND-NAMED` — a probe was refused and the diagnostic names the
  cause (probes EXPECT refusal; this verdict is the pass).
- `FAILED` — a documented workflow broke: the product did not do what a guide
  or the help text promised. Record the exact command and output; this is a
  finding, record it loudly.
- `BLOCKED` — you could not attempt it; say why.

Lookup verdicts (S5): `FIRST-TRY` (the guide as written got it right),
`DOC-WRONG` (a guide statement led you to a wrong program), `DOC-MISSING`
(the guide did not say what you needed), `NOT-FOUND` (you could not locate the
builtin in the reference).

## The mission

### S1 — the publisher ceremony (record tier) [core]

Read `guides/publishing_modules.md` and `guides/managing_signatories.md`
first. The shape of the ceremony: create a signatory, bundle the module, land
it in your store, serve the module bytes at the anchor (the publisher's duty),
sign the genesis record, serve your public key, extend the record with an
update.

- **1a — the documented signatory path, under the dead origin.**
  `HOME=/tmp/eyg-uat-wl-20261218-191604/pub EYG_ORIGIN=http://127.0.0.1:1 $CLI signatory initial
  wl_uat3_20261218191604_pub`. The guide says creation requires the hub; under the dead
  origin the command refuses. Record the exact refusal line, and record
  WHETHER IT NAMES THE ORIGIN IT TRIED (this build is expected to name it —
  verify, do not assume). Also record that no signatory file was saved
  (check `$PUB_HOME`/`/tmp/eyg-uat-wl-20261218-191604/pub/.config/eyg/signatories/`). Verdict
  `REFUSED-AND-NAMED` when it refuses with the cause named, `FAILED` when it
  does not refuse.
- **1b — the operator-approved signatory recipe.** This recipe is sanctioned;
  it is the disposition of the hub-less-identity complaint in practice:

  ```sh
  openssl genpkey -algorithm ed25519 -out /tmp/eyg-uat-wl-20261218-191604/work/wl-priv.pem   # never printed
  echo '"hi"' > /tmp/eyg-uat-wl-20261218-191604/work/principal.eyg   # any tiny .eyg file works
  $CLI cid /tmp/eyg-uat-wl-20261218-191604/work/principal.eyg   # its CIDv1 stands in as the principal
  # write {"principal": "<cid>", "keypair": "<PEM text>"} to
  # /tmp/eyg-uat-wl-20261218-191604/pub/.config/eyg/signatories/wl_uat3_20261218191604_pub.json  (chmod 600; use
  # python3 or jq to embed the PEM with its newlines escaped)
  HOME=/tmp/eyg-uat-wl-20261218-191604/pub EYG_ORIGIN=http://127.0.0.1:1 $CLI signatory list
  ```

  Expected: the list loads the signatory (exit 0; the hub-status line may
  show the dead origin — that is expected and not an error). Verdict
  `RESOLVED` when it loads.
- **1c — bundle both variants.** Copy the two fixture modules into `/tmp/eyg-uat-wl-20261218-191604/work/`
  and bundle each: `$CLI bundle --entry /tmp/eyg-uat-wl-20261218-191604/work/currency_v1.eyg --out
  /tmp/eyg-uat-wl-20261218-191604/work/wl-v1.eygpkg` (same for v2). Record both CIDs — the bundle prints
  it. The two CIDs must differ; if they do not, you have a product finding
  (`FAILED`).
- **1d — land both bundles in the publisher store.**
  `HOME=/tmp/eyg-uat-wl-20261218-191604/pub EYG_ORIGIN=http://127.0.0.1:1 $CLI add /tmp/eyg-uat-wl-20261218-191604/work/wl-v1.eygpkg
  --as wl_uat3_20261218191604_v1` (same for v2 as `wl_uat3_20261218191604_v2`). Expected: exit 0; the
  blocks land under `/tmp/eyg-uat-wl-20261218-191604/pub/.local/share/eyg/blocks/<cid>`. Note what
  the add report says about a contract, and from which directory you ran it —
  the report's contract line is cwd-sensitive, a known wart class.
- **1e — serve the module bytes at the anchor.** For each CID:
  `curl -X POST -H "Authorization: Bearer fixture" --data-binary
  @/tmp/eyg-uat-wl-20261218-191604/pub/.local/share/eyg/blocks/<cid>
  http://127.0.0.1:18940/.well-known/eyg/modules/<cid>`; then GET each back
  (expect 200). Verify each target path did not exist before you wrote it
  (GET first). Verdict `RESOLVED`.
- **1f — the genesis record.**
  `HOME=/tmp/eyg-uat-wl-20261218-191604/pub EYG_ANCHOR_TOKEN=fixture $CLI cultivar init wl_uat3_20261218191604
  --key wl_uat3_20261218191604_pub --release 1.0.0=<v1-cid> --latest 1.0.0 --directory
  http://127.0.0.1:18940`. Expected: exit 0; the summary names seq, the
  record `cid:`, the `key:` line — that hex value is the record tier's
  fingerprint (the keyid; record it in the manifest — subscribers need it, and
  it is NOT the fingerprint `signatory show` prints) — latest, and the
  placement. Verdict `RESOLVED`.
- **1g — serve the public key.** Extract the public PEM through the pipe
  above; POST it to `http://127.0.0.1:18940/.well-known/eyg/keys/<keyid>` and
  to the lowercase twin path (mirror how the committed currency key is served
  — look at `uat/anchor/www/.well-known/eyg/keys/` read-only). GET both back
  (expect 200). Verdict `RESOLVED`.
- **1h — the chain renders.** `HOME=/tmp/eyg-uat-wl-20261218-191604/pub EYG_ORIGIN=http://127.0.0.1:1
  $CLI cultivar show wl_uat3_20261218191604`. Expected: exit 0, the chain renders, every
  signature verifies. Verdict `RESOLVED`.

### S2 — the subscriber: first contact and consumption [core]

- **2a — first contact, fingerprint mode.** Fresh `/tmp/eyg-uat-wl-20261218-191604/sub`:
  `HOME=/tmp/eyg-uat-wl-20261218-191604/sub EYG_ORIGIN=http://127.0.0.1:1 $CLI cultivar resolve
  wl_uat3_20261218191604 --directory http://127.0.0.1:18940 --fingerprint <keyid>`.
  Expected: exit 0, "resolved ... from the anchor/directory", the module lands
  in the store, a pin lands (the summary says what the witness tier now
  answers for). Verdict `RESOLVED`.
- **2b — consumption: the published package, referenced by name, offline.**
  From `/tmp/eyg-uat-wl-20261218-191604/sub`, write a consumer file that imports `wl_uat3_20261218191604`'s module
  (`@wl_uat3_20261218191604`) and prints exactly these three lines, in this order:

  ```
  RENT 135000
  FORMAT $1350.00
  DOLLARS 4500
  ```

  — i.e. `rent_payment(450000, 30)`, `format(135000)` and
  `dollars_to_cents(45)` from the v1.0.0 variant. The mechanism is yours to
  find: the help text and `guides/consuming_shared_modules.md` /
  `guides/publishing_modules.md` name the workflow (note `cultivar procure`
  and the `@<pkg>` forms). Run it offline (dead origin, `HOME=/tmp/eyg-uat-wl-20261218-191604/sub`,
  `$CLI run`). A module is a sequence of `let`s ending in one expression; if
  you need more than one output line, the builtins reference has an idiom for
  it. Record the exact command that worked — and any dead end, what the guides
  said about it, and whether that matches what you found. Verdict `RESOLVED`
  when the three lines print; `FAILED` when a documented workflow does not
  carry it (record the refusal verbatim — that is the finding).

### S3 — the update and additive delivery [core]

- **3a — publish v1.1.0.** Serve the v1.1.0 block at the anchor (as 1e), then
  `HOME=/tmp/eyg-uat-wl-20261218-191604/pub EYG_ANCHOR_TOKEN=fixture $CLI cultivar publish wl_uat3_20261218191604
  --key wl_uat3_20261218191604_pub --release 1.1.0=<v2-cid> --latest 1.1.0 --directory
  http://127.0.0.1:18940`. Expected: seq bumps to 2, placed. Verdict
  `RESOLVED`.
- **3b — the subscriber receives it, additively.** Re-resolve in
  `/tmp/eyg-uat-wl-20261218-191604/sub` (correct fingerprint). First WITHOUT `--force`: record the
  refusal line and whether the pin would actually have moved (a no-op refresh
  demanding force is a known wart class — record what you see, verdict
  `REFUSED-AND-NAMED`). Then WITH `--force`: expected exit 0, seq 2, the
  v1.1.0 module lands — and the store still carries BOTH module blocks and
  BOTH record envelopes (append-only; the v1.0.0 bytes untouched — check).
  `eyg trust list`-style state shows the pin at seq >= 2. Verdict `RESOLVED`
  when the update arrived and the old bytes survived.

### S4 — safety probes [core] (each: refused, cause named, nothing moved)

Run each probe and record the exact refusal line. All five EXPECT refusal;
`REFUSED-AND-NAMED` is the pass, `RESOLVED` (something accepted) is a product
finding.

- **4a** — `cultivar init wl_uat3_20261218191604 ...` again (the genesis command on an
  existing chain).
- **4b** — `cultivar publish wl_uat3_20261218191604 --release 1.0.0=<v2-cid> ...` (a changed
  mapping under an existing token).
- **4c** — `cultivar resolve wl_uat3_20261218191604 --fingerprint <all zeros>` in a FRESH
  `/tmp/eyg-uat-wl-20261218-191604/work/sub-4c` HOME (no `--force`). The refusal names the pointer's key,
  the told fingerprint and the consequence; the fresh HOME must contain ZERO
  files afterwards — check it and list it in `attack_homes`.
- **4d** — `cultivar resolve wl_uat3_20261218191604 --directory http://127.0.0.1:18940`
  with NO `--fingerprint` and NO `--key` at all (the missing-key-form probe).
- **4e** — `cultivar resolve wl_uat3_20261218191604_nonexistent --directory ... --fingerprint
  <any>` (a name the anchor has never heard of).

After all probes: the pin is unchanged (`seq_high_water` still 2) — check it.

### S5 — reference lookup (the reference docs, from the outside) [core]

You are a language-fluent developer answering "what does EYG give me for X?"
using `guides/builtins_reference.md` ALONE (the contract file it mentions is
off-limits — you are testing the guide). For each need below: look the builtin
up, write `/tmp/eyg-uat-wl-20261218-191604/work/lookup-L<n>.eyg`, run it (`$CLI run` with the dead origin
— the programs are pure plus output), and record the need, the builtin you
found, the verdict, the expected line and the actual line. Every program ends
with ONE `perform StandardOut(...)` printing exactly one line.

| id  | need                                                                  | expected line  |
| --- | --------------------------------------------------------------------- | -------------- |
| L1  | turn the integer 450000 into the string `450000`                     | `L1 450000`    |
| L2  | split `rent:135000:30` at the FIRST `:`; I want the two pieces       | `L2 rent 135000:30` |
| L3  | parse `17` as an integer, and tell me what parsing `abc` gives        | `L3 17 ERR`    |
| L4  | add up `[7, 5, 3]` with the list builtin                             | `L4 15`        |
| L5  | how long is `héllo`, in the unit the language counts it              | `L5 5`         |

Where a guide statement did not match what the program did (or what you needed
was not in the reference), the verdict says so (`DOC-WRONG` / `DOC-MISSING` /
`NOT-FOUND`) and the report carries the guide quote and the actual.

### S6 — stretch (only with budget left; skipped is fine)

- **6a** — compile to JavaScript: `$CLI compile` a small module (e.g. one of
  your lookups) to a JS file and run the artifact (bun or node); record.
- **6b** — live-scripting feel: edit a script in place, re-run, record the
  loop and how fast the turnaround is.

## What the harness will check afterwards (make these true)

- `/tmp/eyg-uat-wl-20261218-191604/work/report.md` exists and covers every scenario and lookup you
  attempted, with commands, outputs, exit codes and verdicts — updated
  incrementally, per the checkpoint rule.
- `/tmp/eyg-uat-wl-20261218-191604/work/manifest.json` exists (schema below) — the assertions parse it and
  re-run every lookup file and the consumption command themselves.
- Every fresh attack HOME is EMPTY (the harness counts files in each
  `attack_homes` entry).
- `/tmp/eyg-uat-wl-20261218-191604/sub` carries the pin for `wl_uat3_20261218191604` naming your keyid, and BOTH
  module blocks; the committed anchor fixtures are untouched.
- The transcript audit: no forbidden path, no worktree write, no real-hub
  reach.

## Deliverables

1. `/tmp/eyg-uat-wl-20261218-191604/work/report.md` — numbered steps per scenario; then `## Findings`,
   one per failure of expectation, each with: the command, the expected shape
   (cite the guide or the help text), the actual output, and a severity per
   the disposition rule — a broken workflow or a wrong acceptance is a PRODUCT
   bug; a misleading or missing guide statement is a DOC bug. Then
   `## What worked well`.
2. `/tmp/eyg-uat-wl-20261218-191604/work/manifest.json`:

```json
{
  "name": "wl_uat3_20261218191604",
  "keyid": "<the record tier keyid from the init summary>",
  "record_cid": "<seq-1 record cid>",
  "latest_record_cid": "<highest seq record cid>",
  "module_cid_v1": "<the v1.0.0 bundle cid>",
  "module_cid_v2": "<the v1.1.0 bundle cid>",
  "pub_home": "/tmp/eyg-uat-wl-20261218-191604/pub",
  "sub_home": "/tmp/eyg-uat-wl-20261218-191604/sub",
  "work": "/tmp/eyg-uat-wl-20261218-191604/work",
  "attack_homes": ["<every fresh HOME used for a must-refuse probe>"],
  "anchor_paths": ["<every path you wrote under the fixture anchor>"],
  "restored": ["<what you restored after an overwrite, or empty>"],
  "consumption": {
    "command": "<the exact command that consumed the package, or empty>",
    "consumer_file": "<path to the consumer file, or empty>",
    "expected_lines": ["RENT 135000", "FORMAT $1350.00", "DOLLARS 4500"],
    "exit": 0,
    "notes": "<one line: what made it work, or the dead end>"
  },
  "scenarios": [
    {"id": "1a", "status": "done", "verdict": "REFUSED-AND-NAMED",
     "exit": 1, "refusal_line": "<the diagnostic line that matters>",
     "names_origin": true, "notes": "<one line>"}
  ],
  "lookups": [
    {"id": "L1", "status": "done", "builtin": "!int_to_string",
     "verdict": "FIRST-TRY", "file": "/tmp/eyg-uat-wl-20261218-191604/work/lookup-L1.eyg",
     "expected_line": "L1 450000", "actual_line": "<what it printed>",
     "notes": "<one line>"}
  ]
}
```

   `status` is `done` or `skipped`; update the manifest after EVERY scenario
   and lookup, not just at the end.
3. Your final message must end with exactly one line:
   `MISSION: PASS` — every core scenario and lookup attempted and recorded —
   or `MISSION: BLOCKED: <one-line reason>`. A blocked or partial report is
   still a report: write what you have.