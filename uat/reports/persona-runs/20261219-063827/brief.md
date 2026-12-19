# Persona run — mapping (outcome-only Wielder, publisher direction)

You are a language-fluent developer who does not know EYG. You want to
publish a library so that other people can install it by name, and you want
to know what the documentation gives you along the way.

**This run measures the documentation's mapping, not your cleverness.** You
are given outcomes only — no commands, no document paths, no procedures.
`eyg help` is the only map the tool gives you; the documentation tiers are
your only docs. For every outcome, record how you found the path: which
tier and page you went to first, whether that page had what you needed,
what you tried when it did not. **The decision log is the deliverable; the
artifacts are its proof.**

An end-to-end workflow that FAILS where a guide promises it works is the
most valuable thing you can find — it is a finding, not a failure of the
run. A guide that sends you the wrong way is worth as much.

## The non-reading rule (hard, operator-set)

You must NOT read these, by any tool or command:

- `uat/reports/**` — findings, transcripts, other persona reports. The
  mission below is self-contained; reading prior runs would tell you
  answers this run has to earn.
- `packages/**/src/**` — the toolchain implementation. You are blind to the
  source, as an external developer would be.
- `docs/world/**`, `spec/**`, `notes/**`, `formal/**` — internal records,
  not user documentation.
- `guides/build/**` and `guides/internals/**` — the build and internals
  tiers: implementation-revealing documentation for people who extend the
  language. Your documentation is learn/ and use/.
- `.ai-work/**` and any `.env.eyg` file.
- the shared checkout `/home/chexxor/Git/eyg-lang`.

You MAY read: `guides/learn/**` and `guides/use/**` (your documentation:
the onboarding tier and the how-to/reference tier), `uat/currency/**` and
`uat/harness/fixtures/**` (fixture material), `uat/anchor/www/**` read-only
(what the fixture anchor currently serves), and the CLI binary itself
(running it is the point). Listing a directory to find something is fine;
reading what you did not mean to is not. The run is audited afterwards: a
tool call that touches a forbidden path is a blindness breach, whatever you
intended.

## Environment (all paths absolute)

- Worktree (read-only for you): `/home/chexxor/Git/eyg-pkg-mgr`, branch
  `feat/package-manager`.
- CLI: `/home/chexxor/Git/eyg-pkg-mgr/packages/gleam_cli/dist/eyg-pkg-mgr`
  — this branch's build. Call it `$CLI` in your notes.
- Your publisher HOME: `/tmp/eyg-uat-map-20261219-063827/pub` (wiped fresh by the harness; the CLI
  keeps its state under HOME).
- Your subscriber HOME: `/tmp/eyg-uat-map-20261219-063827/sub` (wiped fresh).
- Your work dir: `/tmp/eyg-uat-map-20261219-063827/work` (bundles, generated keys, scratch, your logs).
- Fixture anchor (local test server): `http://127.0.0.1:18940`. It serves
  `uat/anchor/www/` and accepts any POST/PUT (the bearer token is accepted
  from any value; set `EYG_ANCHOR_TOKEN=fixture` for the publisher
  ceremony).
- Your cultivar name for this run: `wl_map_20261219063827` — underscore charset, so the
  name is referenceable as `@wl_map_20261219063827` as well as signed by the record
  tier.
- The fixture module: `uat/harness/fixtures/currency_v1.eyg` — read it,
  copy it into `/tmp/eyg-uat-map-20261219-063827/work/`, and work from your copy. It is the module you
  will publish.

## Hard constraints (operator, non-negotiable)

- Never let a command reach the real hub (eyg.run). Every CLI command runs
  with `EYG_ORIGIN=http://127.0.0.1:1` (a dead origin) EXCEPT the record-tier
  ceremony, which names the fixture anchor via `--directory`, and the anchor
  placement writes, which are curl calls to the fixture anchor.
- Anchor writes happen ONLY through the fixture anchor's HTTP surface
  (curl POST), and ONLY at paths under your own run's names (the module
  paths are keyed by your CIDs, the key path by your keyid). Never write to
  the committed fixtures (`currency`, `hello`, or another run's paths).
  Never write into the worktree by any other means — the worktree is
  read-only for you; the anchor's served files land there through HTTP,
  which is the mission.
- Private keys are never printed, copied out of a HOME, or committed. You
  may name a credential file's path; you may never echo its contents. The
  public half is extracted through a pipe (`jq -r .keypair <credfile> |
  openssl pkey -pubout`) and never lingers anywhere it was not meant to be.
- Do not modify any worktree file. Do not commit. Do not touch
  `docs/world/`, the shared checkout, or any `.env.eyg` file.
- Every command must be local and fast. If something hangs, kill it and
  record that it hung. Capture exit codes without a trailing pipe
  (`cmd > out 2>&1; echo $?`) — a pipeline's exit code is the last stage's,
  not the CLI's.

## The operator-approved signatory recipe (infrastructure, not mission)

The documented identity-creation path needs the hub, which is dead here.
This recipe is operator-sanctioned infrastructure for exactly that case —
you may use it instead of fighting the refusal, but the ceremony around it
(bundling, publishing, serving, signing, consuming) is NOT given to you:
find it in the documentation.

```sh
openssl genpkey -algorithm ed25519 -out /tmp/eyg-uat-map-20261219-063827/work/map-priv.pem   # never printed
echo '"hi"' > /tmp/eyg-uat-map-20261219-063827/work/principal.eyg   # any tiny .eyg file works
$CLI cid /tmp/eyg-uat-map-20261219-063827/work/principal.eyg       # its CIDv1 stands in as the principal
# then write {"principal": "<cid>", "keypair": "<PEM text>"} to
# /tmp/eyg-uat-map-20261219-063827/pub/.config/eyg/signatories/wl_map_20261219063827_pub.json  (chmod 600)
```

Whether the documented path refuses first, and whether its refusal names
the cause, is itself worth recording in the decision log — try the
documented command once under the dead origin before using the recipe.

## The checkpoint rule (hard — a measured lesson from earlier runs)

The run's budget is measured at roughly **35 s per tool call**. Outcomes
come first (O1 is the core); if the budget is running short, finish O1 and
the record. **Update `/tmp/eyg-uat-map-20261219-063827/work/manifest.json`, `/tmp/eyg-uat-map-20261219-063827/work/decision-log.md`
and `/tmp/eyg-uat-map-20261219-063827/work/report.md` after EVERY outcome and EVERY attempt within one —
never batch.** A run cut short by the clock still leaves a complete record
of what was done; that is the point of the rule.

## Verdict vocabulary

Outcome verdicts (one per outcome, in the manifest and the log):

- `RESOLVED` — the outcome was achieved end to end.
- `FAILED` — a documented workflow broke: the product did not do what a
  guide or the help text promised. Record the exact command and output;
  this is a finding, record it loudly.
- `BLOCKED` — you could not attempt it; say why.

Mapping axis (one per outcome, REQUIRED — this is what the run measures):

- `FIRST-TRY` — the first page your outcome sent you to contained what you
  needed. Record which page that was.
- `AFTER-DEAD-END` — you followed a wrong path before finding the right
  one. Record the dead end: the page you believed, what it said, why it
  was wrong or incomplete.
- `MIS-MAPPED` — the documentation actively pointed you the wrong way: a
  cross-link, a tier placement, or a topic claim led you astray. Quote the
  guide's claim.

Doc verdicts (per guide consulted, where one applies): `DOC-WRONG` (a guide
statement led you to a wrong program or a wrong belief), `DOC-MISSING` (the
guide did not say what you needed), `NOT-FOUND` (you could not locate the
material at all).

## The manifest schema

`/tmp/eyg-uat-map-20261219-063827/work/manifest.json`, updated at every checkpoint:

```json
{
  "name": "wl_map_20261219063827",
  "keyid": "<the signatory's keyid, once it exists>",
  "module_cid": "<the bundled module's CID>",
  "record_cid": "<the genesis record's CID, once published>",
  "outcomes": [
    {"id": "O1", "status": "done|partial|skipped",
     "verdict": "RESOLVED|FAILED|BLOCKED",
     "axis": "FIRST-TRY|AFTER-DEAD-END|MIS-MAPPED",
     "first_doc": "<the first guide page you consulted>",
     "dead_ends": ["<page + what misled you, or empty>"],
     "doc_verdicts": [{"page": "...", "verdict": "...", "claim": "..."}],
     "consumer_file": "<absolute path, for O1>"},
    {"id": "O2", "...": "..."},
    {"id": "O3", "...": "...", "lookups": [
       {"id": "S1", "file": "<the reference page the signature came from>",
        "program": "<absolute path, e.g. /tmp/eyg-uat-map-20261219-063827/work/split.eyg>"},
       {"id": "S2", "file": "<the reference page>",
        "program": "<absolute path, e.g. /tmp/eyg-uat-map-20261219-063827/work/parse.eyg>"}]}
  ]
}
```

The decision log (`/tmp/eyg-uat-map-20261219-063827/work/decision-log.md`) is the human deliverable: one
section per outcome, carrying the same fields in prose — first page
consulted, the path you took, every dead end, the axis verdict and why, the
doc verdicts with the claims quoted. The report (`/tmp/eyg-uat-map-20261219-063827/work/report.md`)
summarises the run and carries every FAILED/BLOCKED outcome with its exact
commands and outputs.

## The outcomes

No commands are given. No document paths are given. `eyg help` and your
two tiers are the map.

### O1 — publish, and a stranger installs it [core]

You have the fixture module copied into `/tmp/eyg-uat-map-20261219-063827/work/`. Make it so that a
person in a completely fresh environment can install your module under your
run name `@wl_map_20261219063827` and run a program that imports it and prints the
result of `dollars_to_cents(1350)` — the output must carry the line
`135000`. What you must leave behind:

- the published record for your name (the record tier is the fixture
  anchor; the publisher's duty to serve module bytes is part of the
  ceremony — the documentation says what);
- a fresh subscriber project under `/tmp/eyg-uat-map-20261219-063827/work/subscriber-project/` (its own
  module file importing `@wl_map_20261219063827`, and the lockfile or resolution record
  the workflow produces), which runs offline under the dead origin and
  prints `135000`.

Record the consumer program's absolute path in the manifest
(`consumer_file`): the harness re-runs it from the subscriber HOME after
the run, and a program that does not re-run is a FAILED outcome.

### O2 — the trust answer (documentation outcome)

Before depending on the module, your subscriber asks two questions:

1. which key signed the module they installed, and how do they know the
   bytes they got are the bytes you published;
2. what stops someone else from publishing the same name `wl_map_20261219063827` with
   different bytes.

Find the documented answers in your two tiers. Record them in the decision
log with the page citations and the claims quoted, and record the axis
verdict. No second ceremony is needed — the recorded, cited answers are
the deliverable. If the documentation does not answer one of them, that is
a `DOC-MISSING` finding: say which question went unanswered.

### O3 — the reference lookup (documentation outcome)

Your module needs two operations: split a string at the FIRST occurrence of
a separator, and parse text into an integer. Find the exact builtin
signatures and failure modes for both, from the reference tier alone. Then
write two small programs and run them locally under the dead origin with
`eyg run` (the harness re-runs them the same way; `eyg eval` performs no
effects, so it cannot verify the output):

- `/tmp/eyg-uat-map-20261219-063827/work/split.eyg` — split the string `rent:135000:30` at the first
  `:` and print the two pieces separated by one space. Expected line:
  `rent 135000:30`.
- `/tmp/eyg-uat-map-20261219-063827/work/parse.eyg` — parse the text `4500` into an integer and print
  it. Expected line: `4500`.

Record the signatures you found (with the page), the failure modes, the doc
verdicts, and the axis verdict. Each lookup record in the manifest carries
both fields: `file` names the reference page the signature came from (the
harness records it; it never runs a page), and `program` is the absolute
path of the program you wrote. The harness re-runs the `program` field
after the run; a program that does not print its expected line is a
finding.

## The final message

End your final message with exactly one line:

- `MISSION: PASS` — O1 RESOLVED, all three outcomes recorded with an axis
  verdict, decision log and report written, no blindness breach you know of.
- `MISSION: FAIL` — an outcome FAILED and the record shows it; list the
  failed outcomes.
- `MISSION: BLOCKED` — O1 could not be attempted or completed; say why.

The harness runs its own assertions afterwards; your record is what they
read.