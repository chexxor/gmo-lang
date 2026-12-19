# grout V6 — the interaction-latency finding (one page, D6)

Date: 2026-12-19. Worktree `/home/chexxor/Git/eyg-structured-editors`, branch
`feat/structured-editors`. Host: the dev box (loaded — the numbers are wall
time under an arbitrary host load; that is the point of slowest-of-N).

**Commands** (the evidence is re-runnable — the probe stays in the suite):

```
cd packages/grout
gleam test --target javascript --runtime bun   # the two bun runs below
gleam test --target erlang                     # the beam cross-check
```

The probe is `test/grout/v6_perf_probe.gleam`; the timer is the V4 FFI
(`src/grout_v4_timer_ffi.erl` + `test/grout/v4_timer.mjs`), reused per
O-G4-A.

## The unit and the protocol

One keystroke's interaction latency = the three passes every edit pays:
**P_project** (the shard layout rebuild), **P_expect** (the expect map — the
state caches no analysis, V4), **P_apply** (the command pass, which
re-projects in and out; the Delete at the last shard is the always-legal,
heaviest-honest edit). One pass runs all three; the per-pass sum is the
interaction, slowest-of-10, after one discarded warm pass — the editors/perf
+ LR11 W1.3 shape (warm, slowest-of-10, wall). The probe asserts structure,
not timing (V4's governance: a ceiling assertion would fail the gate on the
load, not on the ceiling); the walls are printed and read.

## The numbers (ms, slowest-of-10, wall)

| tier | run 1 worst interaction | run 2 worst interaction | beam worst | typical (ex-blip) |
|---|---|---|---|---|
| small (14) | 1.84 (`12_tag_match`) | — | — | 0.07–0.43 |
| medium (10) | **22.70** (`05_string_join`, apply blip) | **14.20** (`08_oldest_person`, expect blip) | 1.0 | 0.3–3.7 |
| large (5) | 286.40 (`02_record`) | 381.27 (`02_record`) | — | — (stress tier) |
| realistic (3) | 1.03 | — | — | 0.54–1.03 |

Phase shape: in the medium tier **expect dominates** (the ONE checker); in the
large tier both expect (up to 336.6) and apply (up to 173.0) dominate; in the
realistic tier expect stops at the import boundary (Lookup) in < 0.06 ms —
the boundary is fast, project + apply carry the 0.5–1.0 ms.

## The kill datum (grout.md §8 V6)

> if medium-tier interaction latency exceeds the V4 ceiling (≤16 ms) by more
> than 2× after the measurement pass, the visual surface is not interactive;
> stop and re-scope toward a read-mostly tool.

**Kill line: 32 ms. Medium worst interaction: 22.70 ms (run 1), 14.20 ms
(run 2), 1.0 ms (beam). The kill rule does NOT fire** — every measured
medium-tier interaction sits under the line, and the typical medium
interaction (0.3–3.7 ms) sits under the V4 ceiling itself, with ~10× margin.

The outliers are host-load blips, not structure: run 1's medium/05 apply
(22.23 ms) measures 0.15 ms in run 2 — a 150× swing between runs on the same
code, the same class as V4's 9.05 ms GC/load blip (its program measured
1.62 ms next run). Slowest-of-10 captures within-run variance; the variance
BETWEEN runs is the host's, and it is why the verdict is read from the
printed number, never asserted.

## Findings

(i) **The blip moves.** Run 1's worst was an apply-phase blip; run 2's was an
expect-phase blip. No phase is consistently slow; the medium tier's structure
is uniform (project ≤ 1.6 ms, expect 0.5–3.4 ms typical, apply ≤ 2.4 ms
typical). A future session that sees one phase spike should re-run before
believing it.
(ii) **The large tier is a recorded boundary, not a failure.** Interaction
153–381 ms on the 5 large programs: the visual surface is not interactive on
large documents. The kill rule is medium-tier by its own letter (grout.md
§8), so this is evidence, not a kill — recorded with its trigger: the first
milestone that needs large-doc interactivity (a V7 UAT task on a large
program, or a surface milestone that debounces). The cost lives in the
checker (expect) and the surgery re-projection (apply), both single-pass —
the shape is size-linear in the corpus's worst chain, not quadratic (V3.5's
dedup bug family is gone; `large/01_chain` projects in 54–69 ms, not the
16 minutes the pre-fix sweep took).
(iii) **The realistic tier's analysis boundary is fast.** The 3 importing
programs fail `expect_all` at the import Lookup in < 0.06 ms — the surface
shows "cannot analyse" without paying for a check. The interaction cost
(0.5–1.0 ms) is project + apply. The boundary matches V4's (3 Lookup) and
V5's (3 UndefinedReference) — the same three programs, the same honesty.
(iv) **Keystroke metric: 47** — the V2 baseline (small/06_let_block from the
empty root hole, asserted by `create_test`'s acceptance test so the number
cannot drift). Render/analysis timings per tier are the table above.

## Budget reading (LR11 W1.3)

The plan's budget posture: "~2× measured worst, recorded-not-asserted on
stress tiers". The measured worst medium interaction (22.70 ms, run 1) sets
the budget anchor; the kill line (2× the V4 ceiling, 32 ms) is the binding
constraint and it holds on every run. The large tier is recorded-not-asserted
(finding ii). No budget assertion is added to the suite — the probe asserts
structure only, per V4's governance note.