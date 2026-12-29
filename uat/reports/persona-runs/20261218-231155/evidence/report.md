# Integrator persona run — report

**Run:** Integrator persona (embedding / compile-to-target, build tier), 2026-12-18.
**CLI:** `/home/chexxor/Git/eyg-pkg-mgr/packages/gleam_cli/dist/eyg-pkg-mgr` (branch `feat/package-manager`), every call with `EYG_ORIGIN=http://127.0.0.1:1`, `HOME=/tmp/eyg-uat-integ-20261218-231155/home`. No worktree file modified; no forbidden path read; no network reached.

## Summary of outcomes

| Outcome | Verdict | Axis | First doc | Result |
| --- | --- | --- | --- | --- |
| I1 host answer surface | RESOLVED | FIRST-TRY | guides/build/extern.md | All three documented behaviours matched exactly (answers -> pinned output, exit 0; no answers -> todo refusal, exit 1; one answer -> coverage refusal, exit 1) |
| I2 compile to target | RESOLVED | MIS-MAPPED | guides/build/ffi_overview.md | Workflow ran end to end; but the build-tier page misdescribes the compile boundary (DOC-WRONG below) |
| I3 split probe | RESOLVED (recorded) | FIRST-TRY | embedding_in_gleam.md / implementing.md | Both paths traced; recommendation **EXPERIMENTER-SPLIT** |

No FAILED or BLOCKED outcomes; nothing to carry forward as broken. The findings are the mapping verdicts and the doc verdicts below.

## Finding 1 (most valuable) — the build tier misdescribes the compile boundary (I2)

`guides/build/ffi_overview.md` claims, quoted:

> "`compile` does not check at all and emits the JavaScript backend's own handler (a map of `Alert`, `Ask`, `Log`, `StandardOut`)"

and demonstrates a compiled program printing through StandardOut
(`compile ./demo.eyg | bun -e "$(cat)"` -> "9 words / most frequent: the").

This branch's CLI does the opposite. Exact commands and outputs:

```
$ $CLI compile printing.eyg > printing.js 2> printing.compile.err   # printing.eyg = perform StandardOut("x")
exit 1; printing.js empty (matches use/cli.md: refused compile => empty stdout + report on stderr)
first stderr line: error: StandardOut is not an effect this runtime compiles
hint: compiled code has no host: the effects it can perform are Alert, Log - run this program with `eyg run` to use the effects your runtime has

$ $CLI compile -c 'perform Log("x")'   # boundary check
exit 0; emitted handler map contains exactly {Alert, Log}
```

The true boundary IS documented — but only in the use tier: `guides/use/reading_error_messages.md` (UnsupportedEffect) and `guides/use/errors.md` (E2) pin the exact wording this CLI produced. Verdicts: ffi_overview.md **DOC-WRONG** (for this build); use/cli.md, use/reading_error_messages.md, use/errors.md verified.

## Finding 2 — the externs answer surface is exactly as documented (I1)

`guides/build/extern.md` was the first page consulted and contained the whole CLI answer surface. Three runs against the fixture `uat/harness/fixtures/checkout_extern.eyg`:

1. Both production answers -> `[sent] Receipt for ada@example.com | AUTH-2500`, exit 0 — the guide's pinned output, verbatim.
2. No answers -> `error: tried to run a todo`, exit 1 — the guide's "Unfilled modules fail loudly" wording, verbatim (caret on `charge`; line 8 in the fixture vs line 1 in the guide's bare example — fixture comment header, not a doc error).
3. One answer (`charge`) -> `link error: undefined symbol: send_receipt`, exit 1 — the guide's pinned coverage refusal, verbatim.

## Finding 3 — the split probe (I3): recommendation EXPERIMENTER-SPLIT

- **Reader E (Experimenter)** path: `embedding_in_gleam.md` (install `gleam add eyg_analysis eyg_interpreter eyg_parser touch_grass`; pure config program; first effect `Log` via `break.UnhandledEffect` + `r.resume`; Fetch via `touch_grass/fetch`; typing via `eyg/analysis`). Walls: (1) registry fetch + host APIs (`eyg/parser`, `eyg/interpreter/*`, `eyg/analysis/*`) that no tier introduces or pins — verification requires leaving the tiers; (2) the externs seam — `extern.md`'s example imports `loam/link` and calls `link.plan(...)`, but `loam` is introduced nowhere, and the embedding guide extern.md delegates to never mentions externs or linking (one-way cross-reference).
- **Reader I (Integrator)** path: `implementing.md` (conformance bar: four spec suites; five steps) + `ir_backends.md` (10-point backend contract; spikes) + `use/cli.md` + `use/reading_error_messages.md` (diagnostics leg). Walls: (1) `implementing.md` delegates its core content out of the tier — "It assumes the [IR semantics reference](/guides/ir-semantics-reference) is open next to you; this page does not repeat the evaluation rules" — and that reference lives in `guides/internals/`, outside learn/use/build; (2) source/spec pointers (`languages/gmo/packages/`, `languages/gmo/packages/loam/src/loam/platform/computer.gleam`, `languages/gmo/packages/gleam_ir/src/eyg/ir/tree.gleam`, the four spec/ suites, `docs/world/runbooks/adding-an-ir-node.md`). The tier's two backend pages do not even link each other.
- **Shared surface:** exactly one page — `guides/learn/overview.md` (the routing hub naming both audiences). Zero shared build-tier pages; structurally different walls; divergent altitudes (E above the IR, I at/below it: "The language does not have a syntax ... so a backend never parses").
- **Recommendation: `EXPERIMENTER-SPLIT`.** Separate surfaces for embedding (host API, effects, and host-side extern linking with the loader package properly introduced) and toolchain extension (IR contract, semantics, conformance), with the externs seam placed deliberately: host/loader view on the Experimenter surface, the IR-level `Vacant` contract on the Integrator surface.

## Compliance notes

- Every CLI call ran with the dead origin `EYG_ORIGIN=http://127.0.0.1:1`; no hub, registry or network access; bun runs were local.
- No worktree file modified; records written only under the work dir.
- Forbidden paths not read: no uat/reports, packages/src, spec, formal, notes, docs/world, eyg_packages, guides/internals, .ai-work, .env.eyg, shared checkout. Directory listings only for locating; the internals tier was walled, not climbed.

## Progress log
- I1 attempt 1 (both answers): output `[sent] Receipt for ada@example.com | AUTH-2500`, exit 0 — matches guides/build/extern.md's pinned output.
- I1 attempt 2 (no answers): first line `error: tried to run a todo`, exit 1 — matches guides/build/extern.md.
- I1 attempt 3 (one answer): `link error: undefined symbol: send_receipt`, exit 1 — matches guides/build/extern.md.
- **I1 = RESOLVED, axis FIRST-TRY** (first page: guides/build/extern.md; all three documented behaviours matched exactly).
- I2 attempt 1 (compile pure): exit 0, JavaScript artifact on stdout -> pure.js (matches use/cli.md stream rule).
- I2 attempt 2 (bun pure.js): exit 0, no output — pure artifact has no output surface.
- I2 attempt 3 (compile printing program): refused, exit 1, first line `error: StandardOut is not an effect this runtime compiles`, stdout empty — matches use-tier pinned wording (reading_error_messages.md UnsupportedEffect) but CONTRADICTS guides/build/ffi_overview.md (DOC-WRONG: claims compile "does not check at all" and emits a StandardOut handler, shows a compiled demo that prints).
- I2 boundary verification: `compile -c 'perform Log("x")'` exit 0, emitted handler map = {Alert, Log} only.
- **I2 = RESOLVED, axis MIS-MAPPED** — workflow ran end to end; guides/build/ffi_overview.md actively misdescribes the compile boundary (claims compile "does not check at all" and emits an Alert/Ask/Log/StandardOut handler; the branch's CLI refuses StandardOut and emits only Alert/Log). True boundary documented only in use tier.
- I3 Reader E path traced: embedding_in_gleam.md -> extern.md (cross-ref) -> builtins_reference.md (implied). Walls: registry fetch + unintroduced package APIs; extern.md's loam/link example points at a package the embedding tier never introduces.
- I3 traced both readers. Recommendation: **EXPERIMENTER-SPLIT**. Shared pages: 1 (learn/overview.md). Walls: E = registry fetch + unintroduced host APIs + externs/loam seam; I = IR semantics reference lives in internals/ + source/spec pointers. Full evidence in decision-log.md.
