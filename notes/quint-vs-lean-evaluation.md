---
name: quint-vs-lean-evaluation
description: Evaluation of Quint (quint.sh) as a solution for EYG's formalization efforts against the existing Lean 4 mirror in formal/ - what each tool is for, measured evidence from a hands-on trial, and the recommendation.
date: 2026-12-15
---

# Quint vs the Lean 4 mirror

## Why this note exists

Goal mxoxlhi8-ygoojb asked whether Quint (https://quint.sh/product, https://quint.sh/,
https://github.com/quint-co/quint) provides a better solution for our formalization
efforts than the Lean 4 mirror in `formal/`. This note records the evaluation, the
measured evidence behind it, and the recommendation. Task state lives in the goal;
this is the trade-off record the code does not show.

## What the current formalization is

`formal/lean/Theorems.lean`: 3711 lines, 126 theorems (gate count:
`grep -c '^theorem ' formal/lean/Theorems.lean` -> 126), 89 `Mirrors` citations each
pinned to a blob sha, an audit trail (26 packet transcripts under `formal/lean/audit/`)
and a differential corpus (17 fixtures + 23 unifier probes, `formal/lean/check_corpus.sh`).
It proves universal theses about the class-dictionary selection pass - determinism
(thesis 3), coherence (thesis 2), hygiene (thesis 5), fuel (thesis 6), naming (thesis 7) -
as machine-checked theorems in Lean 4 (no mathlib, no `sorry`, no `axiom`). The gate
(`formal/lean/check.sh`) re-asserts all of it: measured 5.8-6.9 s warm on this host
(`formal/README.md`, measured 2026-12-01).

The theses are **universal properties of a pure recursive function**: "for every
`Expr`, if the candidate list has this shape, then selection behaves that way."
That is theorem-proving work, and the mirror's known costs (3 suspect world claims
from citation drift, the red corpus gate) are the maintenance cost of keeping that
reading honest.

## What Quint is (the three sources)

- **quint.sh/product** - Quint Studio: a free-beta desktop app (macOS/Linux) that
  writes and maintains Quint specs from a codebase, using the user's own coding agent;
  requires account signup. Aimed at behavioral specs ("find misbehavior in the code
  and gaps in tests"), not metatheory. Out of scope for this evaluation: account
  creation is operator territory, and the product answers a different question.
- **quint.sh (docs)** - Quint is a specification language for **transition systems**:
  `var` state, `action` transitions, nondeterminism (`nondet`, `any`), invariants and
  temporal properties. Checking is by **simulator** (`quint run`: sampling, no
  guarantee) or **model checker** - Apalache (symbolic, SMT/Z3, **bounded**: needs
  `--max-steps`, default 10; temporal properties partial support) or TLC
  (explicit-state, small state spaces). Violations come with counterexample traces.
- **github.com/quint-co/quint** - the spec language itself: TLA+-inspired syntax,
  type system, effect system, REPL, LSP; ecosystem of LLM Kit, Connect (Rust
  model-based testing), Trace Explorer, Agent Skills. **License: Apache-2.0**
  (LICENSE file fetched 2026-12-15) - the same as this repository, so there is no
  licensing barrier either way.

## Measured evidence (this host, 2026-12-15)

Hands-on trial in `/tmp/quint-eval` (throwaway; the bank model is the one from the
Quint README - three addresses, deposit/withdraw nondeterministically):

| command | wall time | result |
| --- | --- | --- |
| `npm install @informalsystems/quint` | 1.11 s | 79 packages, quint 0.35.0 |
| `quint run bank.qnt --invariant=no_negatives` | 2.06 s | counterexample found (a balance went negative), seed printed |
| `quint run bank.qnt --invariant="... >= -10000"` | 1.44 s | passes |
| `quint verify bank.qnt --invariant=no_negatives` (Apalache) | 18.99 s | counterexample found (alice at -1 in state 1) |

Java is present (`/usr/bin/java`), so Apalache runs on this host. Reproducibility
caveat: npm resolves the nearest `package.json` upward - a stray `/tmp/package.json`
captured the first install attempt into `/tmp/node_modules`; run installs from a
directory that has its own `package.json`.

## Fit analysis: why it is not better for our efforts

1. **Quint proves nothing.** It has no theorem layer. Apalache checks invariants up
   to a bounded number of steps; the simulator samples. Our theses are universal
   ("for every `Expr` ..."). A bounded check of a model is not a proof of the thesis,
   and no `--max-steps` value makes it one.
2. **Wrong problem shape.** The class-dictionary pass is a pure function
   `Expr -> Sum (Expr x List Selection) (List Failure)`, not a transition system.
   Encoding it as a Quint state machine would be a strained re-implementation - a
   third copy of the pass (after Gleam and Lean) with its own drift surface and none
   of the Lean mirror's citation/audit machinery.
3. **It does not relieve the mirror's known costs.** The current pain (citation
   drift, the red corpus gate) is the maintenance of the *existing* mirror. Quint
   would not prove those theses either; switching would not remove the maintenance,
   it would add one more artifact to keep honest.
4. **What Quint does well, we do not need yet.** Counterexample-driven exploration
   shines on nondeterministic distributed systems (consensus, protocols). EYG has no
   such component today; the closest candidates (CEK evaluation, effect discharge)
   are deterministic and already pinned by `spec/ir_suite.json` and the interpreter.

The numbers land the same way: the Lean gate re-asserts 126 theorems in ~6 s warm;
Quint's bounded check of a toy model took 19 s and answers a different question.

## Recommendation

**Recommendation: not-adopt.** Quint is not a better solution for the formalization
efforts: it is a bounded model checker and simulator for transition systems, and our
effort is machine-checked metatheory about a compiler pass, which needs a prover.
The tool is good at what it is for - the trial runs above are recorded so the claim
is not dismissal by assertion - but the problem classes do not overlap.

**Revisit trigger** (a deferral without a trigger is lost): if EYG gains a genuinely
nondeterministic or distributed runtime component - multi-agent overlay scheduling,
a networked hub protocol - whose behavior needs counterexample-driven verification,
re-evaluate Quint for that component; the measured toolchain works (install 1.1 s,
simulator ~2 s, Apalache ~19 s on a toy model). Also revisit if the Lean toolchain
ever becomes unavailable and bounded semantic checks become the best available
substitute - that would be a downgrade, and recorded as such.

## Sources fetched 2026-12-15

- https://quint.sh/product (Quint Studio product page)
- https://quint.sh/docs/what-does-quint-do and https://quint.sh/docs/model-checkers
- https://github.com/quint-co/quint (README) and its LICENSE (Apache-2.0)