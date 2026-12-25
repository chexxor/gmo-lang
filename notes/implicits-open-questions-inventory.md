---
name: implicits-open-questions-inventory
description: Inventory of every open question in the two implicits plans, mapped to paper section and EYG machinery, for the second research pass.
date: 2026-12-25
---

# Implicits open questions — inventory

Source plans: `notes/implicits-modular-plan.md` (White, Bour & Yallop,
arXiv:1512.01895) and `notes/implicits-fomega-coherent-plan.md`
(Flesselle, arXiv:2503.23904). Papers re-read 2026-12-25 via the
arXiv HTML versions. Status of every question after this pass is
recorded in the plan notes themselves (`Second pass` sections);
this file is the index, not the decision record.

## Modular implicits

| # | Question (plan wording, condensed) | Paper | EYG machinery |
|---|---|---|---|
| M1 | Where do class declarations live: JSON table, source syntax, or both, table as published form? | §2.1 (module types), §3.3–§3.6 (signatures carry the class) | `gleam_cli/.../opt_in.gleam` (`elaborate_tree` takes `List(canonical.Class)`, table CID, lockfile pinning); `class_/canonical.gleam` (`decode_table`); parser `grammar.md` — no class keyword; `elaborate.gleam` holes resolved by naming convention |
| M2 | Resolution order vs inference: delay to nearest generalisation point? Pin `double(sqrt x)` asymmetry or pay for breadth-first? | §5.1.1–§5.1.4 (delay to generalisation; left-to-right guarantees; breadth-first left as future work) | `inference/levels_j/contextual.gleam` (level-indexed generalisation at `let`); `elaborate.gleam#elaborate` — two passes: first `check_with_references`, then `solve`, then rewrite + second check (resolution after whole-program inference today) |
| M3 | Termination: strictly-smaller constraints vs fuel bound? | §2.2.2 (pointwise strictly-smaller, same-functor only; `Show_it` rejected) | Lean mirror `formal/lean/Theorems.lean` (`rewrite_needs_no_fuel`, `solve_needs_no_fuel`, fuel monotonicity, `stuck` on fuel exhaustion in row/effect rewrite); `unify.gleam` fuel; current `solve` is one level deep, no functor recursion yet |
| M4 | Compositionality across packages: which module's candidate wins when the class pass rewrites only the entry program? | §5.2 (top-level composition lost; module composition maintained) | `elaborate.gleam` header: local name wins over published `External`; `External` typed via `references` (Content/Pinned only); `Failure.Ambiguous` for two published entries under one name in one table; `opt_in.elaborate_tree` elaborates the entry tree only |
| M5 | Effects in instances: dictionary field may `perform`; reject non-pure instances or allow with row carried through? | §3.3.2 (functors must be pure, via value restriction, for module-alias coherence) | `unify.gleam#rewrite_effect` (effect rows); `contextual.gleam` (`with_effects(computer.effects())`); `elaborate` second inference pass re-checks the rewritten program, so a chosen instance's effect row is checked by inference |
| M6 | Is `let implicit` enough, or is `open implicit` needed once modules exist? | §2.1 (`open implicit` / `let open implicit in`) | EYG `import` is a relative file import; elaboration is entry-only, so there is no module scope to open from; scope today is lexical bindings + table + published externals |

## System F-omega with coherent implicit resolution

| # | Question (plan wording, condensed) | Paper | EYG machinery |
|---|---|---|---|
| F1 | Does EYG want type binders written in source at all? If kinds stay table-driven, surface syntax disappears but so does the ergonomics. | §2 (kinds `κ ::= * | κ→κ`, `Λ(α:κ)`, `λ[x:τ]`, `⇒`, `∀[α:κ]`; kinding `Γ ⊢ τ : κ`, equivalence `Γ ⊢ τ ≡ τ'`) | `grammar.md` ascriptions are names and parenthesised chains only; `type_/extern_ascription.gleam` is the only written type; one kind today (`notes/classes-as-records.md`) |
| F2 | How do effect rows interact with context functions? A handler as a requirement is expressible in F-omega, meaningless in today's `handle` typing. | (no effects in the paper) | `unify.gleam#rewrite_effect`; `contextual.gleam` `with_effect`/`open_effect`; `handle` typing in analysis |
| F3 | Retire the class pass in favour of the ascription trigger, or keep it as the table-driven front end? | §2 (ascription `e :: τ` as the only trigger, `t-asc`; non-maximal insertion) | `class_/elaborate.gleam#elaborate` (hole naming + second pass) vs the `⊩ ↝` judgment — a different algorithm, not a generalisation |
| F4 | What fuel bound, and is it user-visible? A hidden bound is a completeness loss the paper's spec does not have. | §1/§2 (algorithm complete but not necessarily terminating; higher-kinded algorithm ongoing work) | Lean mirror `stuck` / fuel monotonicity; `unify.gleam` fuel; no fuel diagnostic exists in `Failure` today |
| F5 | (Spike task, not a plan bullet) Least-depth coherence: can EYG implement `⊩ ↝` with least-depth unambiguity instead of candidate uniqueness? | §2 (`lookup` and `m-all` are ambiguous; unambiguous = least-depth derivation; multiple minimal derivations = ambiguity error) | `elaborate.gleam#solve`/`choose` (candidate uniqueness over a flat scope list, innermost first, no depth marker — see header note "specificity is depth-blind") |

## What a spike must show, per question

- M2: an order-sensitive resolver that resolves `sqrt(double x)`
  and rejects `double(sqrt x)`, and a breadth-first variant that
  accepts both — proving the asymmetry is an ordering choice, not
  a type fact.
- M3: a functor-resolution model where strictly-smaller accepts
  `Show_list(Show_list(Show_int))`, rejects `Show_it(…)`, and
  compares only same-functor applications; and a fuel model whose
  exhaustion is a distinct outcome from a termination rejection.
- M4/M6: scope precedence (local > table > published) and the
  `Ambiguous` case on merged tables, using the real `Failure`
  shapes as the model.
- M1/M5: analysis against `opt_in`/`canonical` and
  `rewrite_effect` + the second pass; escalate the final
  language/security call to the operator.
- F1: a kind checker for `*` and `κ → κ` over type operators
  with β-reduction, showing the first-order fragment is tractable
  and where inference interaction is the hard part.
- F5/F4: a least-depth `⊩ ↝` search over givens, showing a
  unique minimal derivation, a tie reported as ambiguity, and
  fuel exhaustion reported distinctly from no-derivation.
- F2/F3: analysis against `rewrite_effect`/`handle` and the two
  algorithms; no spike needed where the code already answers it.
