---
name: transformer-macros-tier2-hygiene-plan
description: Tier 2 (deferred) plan — binder-introducing transformer macros via bind/mark/fresh hygiene over Tier 1's syntax encoding.
date: 2026-12-25
---

# Transformer macros — Tier 2 (binder-introducing hygiene)

Status: deferred design only. No shipped code changes are
made by this note. Tier 2 starts only on a concrete
demand: a pinned library (or a real program) that needs
a transformer to introduce a binder *hygienically*
(capture-avoidance) — e.g. the `introduce_tmp` shape
from `spike/implicits/src/spike/hygiene.gleam` — which
Tier 1 cannot express: the marked spellings are
rejected and the §2.2 binder-introduction check
rejects a new plain binder label. Until then Tier 1
(`notes/transformer-macros-plan.md`) is the feature to be
shipped first and its decoder rejects the Tier 2 spellings.
Side-by-side comparison of the two tiers:
`notes/transformer-macros-tier1-vs-tier2.md`.

## What Tier 2 reuses unchanged

Tier 2 extends, it does not replace, Tier 1:

- syntax-as-data encoding (`eyg/analysis/macro_/syntax_encoding.gleam`),
  exact-field decoder validation, meta re-stamping;
- `collect_transformers`, stripping in both flag modes,
  dispatch by record shape;
- mandatory pre-expansion body checking with the fresh
  type variable and check-env-mirrors-eval-env rule;
- lazy free-variable-closure context building, empty
  effect set, `perform`/`handle` ban on bodies only;
- per-program fuel with the invocation-chain diagnostic;
- returned-tree reference policy (expanded argument subtree
  or the transformer's own definition term).
- step budget (M0 Q9 / M4 gate) — the same imported-
  execution gate as Tier 1: a step budget is required
  before any imported Tier 2 transformer ships; local
  Tier 2 transformers accept the same single-invocation
  risk Tier 1 accepts for locals.

## The problem Tier 1 deliberately leaves open

A name-only encoding cannot prevent capture. The
*naive* return for `introduce_tmp` —

```eyg
{tag: "let", binder: {name: "tmp"}, value: <enc>, body: {tag: "var", name: "tmp"}}
```

— is ambiguous: the decoder cannot tell an *introduced*
reference (the transformer's own use of its binder)
from a *copied* reference (a user reference to a user
`tmp` returned unchanged). Minting a token for the
binder breaks the transformer's own body; not minting
it captures. Tier 1 sidesteps this by never
introducing binders and rejecting the marked
spellings; Tier 2 solves it by marking the two cases
with the spellings below. The naive form above is
not a Tier 2 spelling — Tier 2's `introduce_tmp`
return uses `binder: {bind: "tmp"}` and a `mark`
reference (see the comparison note).

## Encoding (Tier 2 additions)

Encode still writes plain `{name: label}` binders for
input trees. Decode additionally accepts these
spellings only when Tier 2 is enabled, via a concrete
mechanism: `decode` takes a `hygiene_enabled: Bool`
parameter threaded from `with_macros`, set from a new
`--macros-tier2` flag (default off), checked once
alongside `--macros` outside the walk. With the flag
off the Tier 1 decoder keeps rejecting these
spellings and Tier 1's rejection tests remain green;
with it on, the scope-stack decoder below applies.
Exact-field validation (§2.2 of the Tier 1 plan)
applies to the binder record variants as well. Each
binder record is single-field — `{name: label}`,
`{bind: label}`, or `{fresh: label}` — and a `mark`
reference is exactly `{tag: "var", mark: label, name: label}`:

- `{bind: "tmp"}` — binder introduced by this invocation;
  the decoder mints a token; `mark` references resolve
  to it, and the binder and its marks are renamed on
  output (§ Decoder scope-stack rule).
- `{fresh: "tmp"}` — binder introduced but never
  referenced; the decoder mints a token nothing can
  reference, renamed on output like a `bind`. A `mark`
  naming a `fresh` binder is a dangling-mark failure.
  `fresh` is not a synonym for `bind`.
- `{tag: "var", mark: "tmp", name: "tmp"}` — reference to
  an introduced binder.

## Decoder scope-stack rule

The decoder keeps a scope *stack* of kind-tagged binders,
not a flat name-to-token map: a binder scopes over its
`body` only — for `let`, not over its `value`; for
`lambda`, over its body — and nested binders may reuse a
label. Resolution is per kind: an unmarked `var`
resolves to the innermost active plain `{name: …}` binder
and skips introduced binders; a `mark` resolves to the
innermost active `{bind: …}` binder whose label equals
the mark's `name`. Kind-specific failures are checked
before the generic dangling case, and each names the
transformer and the offending mark: a `mark` naming an
active `fresh` binder fails as "names a `fresh` binder"
and a `mark` whose `name` mismatches the active `bind`'s
label fails as a mismatched `mark` — only a `mark` with
no active binder at all is reported as dangling. An unused
`bind` is allowed; `fresh` differs only in that a
`mark` naming it is a failure, so `fresh` marks a
binder the author guarantees no reference will name.
Tokens are internal only and never appear in the
emitted tree. Minting is pre-order depth-first, the
stack resets per invocation, and resolution is
followed by **renaming, not erasure**: each
introduced binder (a `bind` or a `fresh`) is renamed
to `label_n` for the smallest `n ≥ 1` such that
`label_n` occurs nowhere in the returned tree or in
the invocation's argument encodings, and the binder
and every `mark` resolving to it are rewritten to
that name. Tokens are minted in pre-order so the
assignment is deterministic, and the choice is a pure
function of the tree (Resolution #10). Decoding the
same returned tree twice therefore produces a
structurally identical tree; encoding still writes
only plain `{name}` binders, so Tier 1's encoding
determinism invariant is unchanged. Renaming is what
makes the emitted tree hygienic on its own terms:
erasure alone would drop the token before the
name-based inference pass and reinstate capture
for a user subtree moved under the new binder, and
a renamed binder is just a name, so no re-encoding
hazard remains.

## Milestones

| Milestone | Work | Exit criteria |
|---|---|---|
| T2-M1 — decoder extension | Teach the Tier 1 decoder `bind`/`fresh`/`mark` (enabled only under Tier 2) and the kind-tagged scope stack; scope-stack, dangling/mismatched-mark, and determinism tests (identity round-trip included, marks renamed on output). | `gleam_analysis` tests pass; Tier 1 rejection tests remain green with Tier 2 disabled (the spellings are rejected), and the same spellings are accepted under Tier 2. |
| T2-M2 — first CLI test | Binder-introducing transformer (the `introduce_tmp` shape: an introduced `tmp` must not capture, nor be captured by, a user `tmp`). | CLI test green; Tier 1 examples (`add`, `merge`) still pass unchanged. |

## Risks and open questions

- **Renaming, not erasure.** Resolution to tokens
  followed by erasure reinstates capture: a user
  subtree moved under a new binder would see its
  `tmp` rebound by the introduced one once the token
  is dropped. The decoder therefore renames each
  introduced binder (and its marks) to a
  deterministic `label_n` not occurring in the
  returned tree or the invocation arguments, as
  specified in the scope-stack rule. The re-encoding
  hazard is a corollary of the same fix, not a
  separate decision: a renamed binder is just a name.
- **Scope-set `Syntax` type.** If capture bugs appear in
  real transformers, or transformer-introduced bindings
  must be visible to the class pass with their own scope
  identity, adopt the scope-set `Syntax` type from the
  `hygiene.gleam` spike (scope-set subset resolution,
  `canonicalise` erasure). Trigger, not a Tier 2
  prerequisite.
- **`local-expand`.** Still deferred (Tier 1 §2.5): a
  transformer receives only the invocation encoding.
  Trigger: the first macro that must inspect another
  macro's expansion.
- **Dedicated `Syntax` type.** Still deferred (Tier 1
  §2.2). Trigger: per-node meta or ergonomics blocking a
  real macro.

## Verification

`bin/agent/audit.sh` exits 0; Tier 1's gate
(`bin/agent/gate.sh gleam_analysis gleam_cli`, `eyg script
entry.eyg`) still passes with Tier 2 landed alongside it.
