---
id: hygienic-macro-layer
type: adr
owner: delegate
status: suspect
verified_at: 2026-12-28
verify: "grep -q 'sets of scopes' docs/world/proposed/hygienic-macro-layer.md && grep -q 'canonicalised' docs/world/proposed/hygienic-macro-layer.md && grep -q 'single expansion phase' docs/world/proposed/hygienic-macro-layer.md && grep -q 'expansion as an effect' docs/world/proposed/hygienic-macro-layer.md && grep -q 'no phase tower' docs/world/proposed/hygienic-macro-layer.md && grep -q 'no enforestation' docs/world/proposed/hygienic-macro-layer.md && grep -q 'Clinger' docs/world/proposed/hygienic-macro-layer.md && grep -q 'parse.*expand.*class-dictionary pass.*infer.check' docs/world/proposed/hygienic-macro-layer.md && grep -q 'scope sets never reach IR metadata' docs/world/proposed/hygienic-macro-layer.md && grep -q -- '--macros' docs/world/proposed/hygienic-macro-layer.md"
confidence: medium
sources: [notes/implicits-phase1-plan.md, notes/implicits-modular-plan.md, spike/implicits/README.md, guides/internals/class_dictionaries.md, docs/world/proposed/record-merge.md]
supersedes: null
superseded_by: null
---

# Hygienic macro layer

Proposal: a general-purpose hygienic macro layer for EYG,
built first as spikes and docpages, usable for automatic
dictionary insertion and other surface conveniences.
Nothing here is implemented. Starting point: Clinger &
Wand, "Hygienic Macro Technology" (HOPL IV, PACMPL
4/HOPL, 2020).

## Why

A macro layer is the general-purpose tool that solves the
dictionary-insertion problem without a resolution
mechanism: `add(1, 2)` can desugar to `add(add_int, 1, 2)`
at the parser/expansion layer, keyed on literal types
only. It also unlocks surface conveniences the core
lacks (record spread, `True`/`False` sugar) by defining
them as macros over a small core, Turnstile-style.

## Pinned design decisions

- **Sets of scopes (Flatt, POPL 2016).** Every binding
  form and every macro expansion contributes a scope; an
  identifier has a *set* of scopes; a reference binds to
  the nearest binding whose set is a subset of the
  reference's. Chosen over renaming-based hygiene
  (Kohlbecker 1986), syntactic closures (Bawden & Rees
  1988), and explicit renaming (Clinger 1991) — all
  historical dead ends for this case.
- **Content addressing constrains hygiene.** `gensym`-
  style fresh names and mutable counters make expansion
  order-dependent, so expanded programs hash
  differently for the same source. Scope sets must be
  **canonicalised (or erased) before hashing**, and
  binding resolution must be a function of the scope
  sets alone. The scope token is an internal uniquifier
  dropped after resolution; macro output syntax never
  embeds a generated name.
- **Single expansion phase.** Expansion is phase 1 only;
  no phase tower (Racket's tower exists because Racket
  is self-hosted; EYG's core is small and fixed).
- **Expansion as an effect.** Macro expansion is an
  effect: a distinguished effect row, unhandled (hence
  disallowed) in guest code, handled by the compiler/host.
  Typed macros are macros whose effect row is empty.
  Untrusted guest macros need a capability set — the
  same boundary story as other effects.
- **No enforestation, no new syntax for macros.** A
  macro invocation is an ordinary application-shaped
  form, so parsing never needs the expander. Cost:
  macros cannot define new infix operators. Good trade.
- **Expand first, then analyse.** Hygiene concerns term
  binders only — EYG has no surface type annotations, so
  no type variable can escape a macro into generalisation.
  The macro language is the same typed language; a macro
  is a `syntax -> syntax` function checked by inference.
  Type-directed macros (Turnstile-style) wait until the
  dictionary style is proven insufficient.
- **Ambiguous references are reported, not guessed.**
  With a single phase and no macros defining macros,
  sets-of-scopes ambiguity should not arise in practice.

## Build order

1. Syntax objects with scope sets, spans, and origin
   (the `syntax-case` lesson: source locations carried
   through expansion are what make error reporting work).
2. Pattern/template language, `syntax-rules`-shaped,
   hygienic by the above. Most of the core then becomes
   macros: `match`, `..` spread, record literals,
   `True`/`False`.
3. Procedural macros over the same syntax type, and
   `local-expand` with a stop list, only when cooperating
   macros are needed (Flatt, Culpepper, Darais & Findler,
   "Macros that Work Together", JFP 2012).
4. Phase discipline: one expansion phase; expansion as an
   effect handled by the host, never present in guest rows.
   Pin macro definitions by CID; erase ghost scopes
   before hashing.
5. Automatic dictionary insertion as the first real
   consumer: literal-type-keyed desugaring to explicit
   dictionary arguments.

## Rejected alternatives

- Explicit renaming / `gensym` as the primitive — burden
  on the macro author and nondeterministic expansion,
  directly contradicting content addressing.
- A phase tower — a self-hosting artifact, not a
  requirement of hygiene.
- Enforestation / macro-introduced infix syntax — keeps
  the expander inside the parser for marginal gain.
- Type-directed macros first — needs a second analysis
  pass; wait for the dictionary style to prove itself.

## Pinned pipeline and resolutions (2026-12-25)

Pipeline, pinned: parse → expand (single phase) →
class-dictionary pass → `infer.check`. Expansion runs
downstream of parsing, never inside grout's projection
pipeline; scope sets never reach IR metadata, grout, or
the LSP — they are canonicalised or erased before
hashing. `--macros` gates expansion, default off,
mirroring `--classes` (`opt_in.with_classes` takes an
already-parsed tree, so the two compose in that order).

All 12 open questions are resolved in
`notes/implicits-phase1-plan.md` (Resolutions, 2026-12-25):
open-row acceptance (accepted by reading `rewrite_row`,
proof test pending); literal-rewrite over general
resolution; JSON-table declarations by convention;
entry-only compositionality; the class pass is not
retired; fuel 32, visible, with a separate expansion
fuel; the flag is the capability gate and no new effect
is added (guest-macro capability schema deferred until
the first guest macro is published); the LSP expands
before `infer.check`; macro bindings are ordinary
bindings after expansion and macros create no holes;
cooperating macros deferred until a macro must inspect
another's expansion; imported macros resolve by CID
through the instance path, inheriting the LSP `Lookup`
boundary. Editor impact: `notes/grout-macro-dictionary-impact.md`;
the projection re-emits the sugared surface form
(operator decision 2026-12-25).

## Verification performed

- 2026-12-25: `grep -q 'sets of scopes' ... && grep -q 'canonicalised' ... && grep -q 'single expansion phase' ... && grep -q 'expansion as an effect' ... && grep -q 'no phase tower' ... && grep -q 'no enforestation' ... && grep -q 'Clinger' docs/world/proposed/hygienic-macro-layer.md` — exit 0.
- 2026-12-25: `node pi-simple-world-model/bin/world_lint.mjs` — exit 0 (after front-matter fix).
- 2026-12-25: resolutions written into `notes/implicits-phase1-plan.md` and this page; `world_lint` and `world_verify` for `hygienic-macro-layer` re-run (see session record).
