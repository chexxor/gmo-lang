---
name: grout-macro-dictionary-impact
description: Assessment — how hard it is for grout, the LSP, and structured editors in ~/Git/eyg-structured-editors/ to support automatic dictionary insertion and the hygienic macro layer, while working as they do now.
date: 2026-12-25
---

# Grout / LSP / structured editors vs dictionary insertion and macros

Research only; no code in `~/Git/eyg-structured-editors/` was
edited, built, or tested. Branch researched:
`feat/structured-editors` at `fb87c4ec` (2026-12-25,
`git log --oneline -3`). Evidence is file-level, from
read-only inspection of that worktree.

## What grout actually is today

- **The document IS the IR.** `packages/grout/src/grout/
  projection.gleam` projects IR (with `Vacant` holes) to
  text, with a shard map addressing it. The round-trip
  property is `parse(project(p).text) |> to_ir == p`
  (structure; spans aside), tested hermetically through
  `eyg_parser`.
- **Shards address IR nodes, not tokens.**
  `packages/grout/src/grout/shards.gleam`: a shard is a
  `(path, role)` pair over child-index chains of
  `ir.children`; delimiters belong to the *chain*, not a
  node. The renderer never guesses: a node with no surface
  form is `Unrepresentable` — the recorded boundary.
- **Surface metadata the IR does not carry is already a
  known loss.** Projection renders infix uses as prefix
  calls and `extern x : T` as `let x = todo`; the
  ascription is unrecoverable from the IR. Comments are
  trivia and not re-emitted. Precedent: sugar that
  desugars to the same IR is acceptable; information
  that only lives in the surface is not.
- **Incremental projection is a recorded no-go.**
  `notes/grout-incremental-projection.md` (in that
  worktree): a per-subtree cache is unsound as written
  because renderers are context-sensitive; `project`
  re-runs on every doc-changing command (~15–35 ms on
  large docs). Any feature that makes rendering depend
  on more context worsens this, and must not be assumed
  away.
- **Membranes keep the document raw IR.** `grout/
  membrane.gleam`: a fill that does not fit lives in
  editor state, the document keeps its `Vacant`, and the
  ONE checker (`eyg_analysis`) classifies a copy. No
  second checker, no new pass.

## The LSP today

- `languages/gmo/packages/gleam_cli/src/eyg/cli/lsp.gleam` is a pure
  protocol core (framing, dispatch, diagnostics
  conversion); `lsp_stdio.gleam` owns the event loop.
- Diagnostics are parse failures plus type failures
  from the same checker `eyg check` runs
  (`diagnostics.from_analysis` over `infer.check`),
  positioned by the byte spans parser and checker blame.
  Documents whose imports the pure context cannot
  resolve stop at `Lookup` and keep parse diagnostics
  only — a recorded boundary.
- Transformations (`eyg/wrap`, `eyg/abstract`,
  `eyg/clear`) run over the CST via `eyg/parser/
  transform`, never returning malformed text.
- Known boundary: LSP positions are declared utf-16 but
  columns are counted in graphemes; ASCII agrees,
  emoji-heavy sources can shift a column.

## (a) Automatic dictionary insertion — assessment

**Verdict: easy, parser-level, and grout-neutral —
if insertion stays a literal-keyed rewrite.** The
specialist's design (see `notes/implicits-phase1-plan.md`,
Revised take) keys insertion on literal types
observable before inference and desugars `add(1, 2)` to
`add(add_int, 1, 2)`. That is exactly the shape grout
already tolerates: infix uses render as prefix calls,
`extern` desugars to `let x = todo` — sugar whose IR
is the same as the desugared form. The round-trip
property is preserved because the inserted dictionary
argument is ordinary IR (`Apply`).

What stays unchanged:

- The projection, shards, and round-trip property:
  insertion adds an `Apply` node; shards address it by
  child-index path like any other.
- The LSP diagnostics path: the checker sees the
  expanded form; positions come from the parser's spans,
  and the inserted argument's span is the invocation's.
- Structured-editor commands: a hole filled with a
  literal still fills the same IR shape.

What must change, and how hard:

- **Nothing in grout's core.** Insertion is a parser/
  desugar concern. The only grout-adjacent work is a
  projection decision: should the editor display the
  desugared `add(add_int, 1, 2)` or the sugared
  `add(1, 2)`? Displaying sugar requires the projection
  to *recognise* the desugared pattern and re-emit it —
  the same pattern-recognition the infix rendering
  already does. Moderate, localised work in
  `projection.gleam`, plus round-trip tests.
- **The LSP's `Lookup` boundary gets sharper.** An
  inserted dictionary must be resolvable by the pure
  context, or the document falls back to parse-only
  diagnostics. That is a checker-context concern, not
  a grout concern, but it is the one place insertion
  can degrade editor behaviour today.
- **Do not generalise insertion.** Type-directed
  resolution keyed on inferred types would break the
  parser-level story and, with it, the round trip.
  Keep insertion literal-keyed.

## (b) Hygienic macro expansion — assessment

**Verdict: hard for grout to *see*, easy for grout to
ignore — and ignoring it is the right call.** The
macro design (`docs/world/proposed/hygienic-macro-layer.md`)
is expand-first-then-analyse, with scope sets erased
before hashing, spans/origin carried through expansion,
and a single expansion phase as a host-handled effect.

What stays unchanged:

- **Grout works on raw, unexpanded IR.** If expansion
  runs only in the compiler/LSP analysis path, grout's
  document model, shards, membranes, and round trip
  are untouched. The editor edits source; the expander
  is a downstream consumer, exactly like `eyg check`.
- **The LSP diagnostics path absorbs expansion
  naturally** — if expansion runs before `infer.check`
  in the LSP, diagnostics carry the invocation span
  (the `syntax-case` lesson the roadmap pins), and
  everything downstream of `diagnostics.from_analysis`
  is unchanged.
- **Membranes still classify with the one checker**,
  now the expand-then-analyse pipeline. No second
  checker appears.

What must change, and how hard:

- **Spans/origin through expansion are mandatory, and
  they are the hard part.** Grout's shard map addresses
  byte spans in the *projected* text; the LSP blames
  byte spans the parser and checker blame. If an
  expanded node blames a span in macro output rather
  than the invocation, both editors and LSP diagnostics
  point at invisible code. The spike
  (`spike/implicits/src/spike/typed_macro.gleam`)
  already models span-carrying errors; the real work is
  threading origin through the parser's `location`
  machinery into `infer.check`'s reports. This is the
  single most consequential piece of work in (b).
- **Scope sets must never reach grout or the LSP.**
  They are erased before hashing; if they leak into
  IR metadata, the round trip and content addressing
  both break. Pin this as an invariant in the macro
  roadmap entry.
- **Expansion must not run inside grout's projection
  pipeline.** Doing so would make rendering
  context-sensitive in a new way (expansion depends on
  the whole document, possibly imports), compounding
  the recorded incremental-projection no-go. Keep
  expansion downstream of parsing.
- **Imported macro definitions.** A macro pinned by
  CID is immutable, which helps, but the LSP's pure
  context already stops at `Lookup` for unresolved
  imports — macro-bearing imports will inherit that
  boundary until the context resolves them. Acceptable
  for a first cut; record it.

## Priority: editors and LSP work as they do now

Both features can be added without changing grout's
document model, shard addressing, membranes, or the
LSP's protocol core — *provided* expansion and
insertion run downstream of parsing and never inside
the projection. The risk is concentrated in exactly
two places: span/origin threading through expansion,
and the LSP's pure-context `Lookup` boundary. Those
are the two items to prototype before committing to
either feature in the toolchain.

## Open questions

- Should the projection re-emit sugared `add(1, 2)`
  from the desugared IR, or always show the desugared
  form? (Affects round-trip tests either way.)
  *Decided 2026-12-25 (operator): re-emit the sugared
  surface form. The projection must recognise the
  desugared pattern and re-emit it, as it already does
  for infix uses.*
- Does the LSP run expansion before `infer.check`, or
  report expansion errors as parse-level diagnostics?
  The first gives better diagnostics; the second
  keeps the pure core smaller.
- How do macro-introduced bindings interact with the
  class-dictionary pass (entry program only, after
  parsing)? Expansion order vs hole rewriting must be
  pinned before implementation.
