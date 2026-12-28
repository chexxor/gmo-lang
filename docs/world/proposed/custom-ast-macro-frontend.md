---
id: custom-ast-macro-frontend
type: adr
owner: delegate
status: proposed
verified_at: 2026-12-28
verify: "grep -q 'author-time' docs/world/proposed/custom-ast-macro-frontend.md && grep -q 'CID-identical' docs/world/proposed/custom-ast-macro-frontend.md && grep -q 'scope sets' docs/world/proposed/custom-ast-macro-frontend.md && grep -q 'spike/custom-ast-macro' docs/world/proposed/custom-ast-macro-frontend.md && grep -q 'ADR-001' docs/world/proposed/custom-ast-macro-frontend.md && grep -q 'eyg/pkg/1' docs/world/proposed/custom-ast-macro-frontend.md"
confidence: medium
sources: [docs/world/decisions/ADR-001-ir-as-the-stable-interface.md, spec/README.md, languages/gmo/packages/gleam_parser/src/eyg/parser.gleam, languages/gmo/packages/gleam_ir/src/eyg/ir/tree.gleam, languages/gmo/packages/gleam_ir/src/eyg/ir/dag_json.gleam, languages/gmo/packages/gleam_ir/src/eyg/ir/cid.gleam, examples/macros/field_macros.eyg, docs/world/proposed/hygienic-macro-layer.md, docs/world/proposed/macros-via-packets.md]
---

# Custom AST front-end with author-time surface macros

## Why

`spec/README.md` (pinned at `8da8eb6`) states the design
directly: "EYG does not have an official syntax… Want your
own syntax? Build a parser to target the IR." The current
transformer macros
(`docs/world/proposed/macros-via-packets.md`) expand at
*consumer* time, on IR, after parsing — which is why their
publishing needed a strip-before-gate decision and why an
upstream consumer without `--macros` cannot use them. A
front-end whose macros expand at *author* time, on its own
AST, before lowering, ships nothing but plain IR. This page
records the design for such a front-end and the spike that
proves it; nothing here is implemented yet.

## Grounding: what exists today

- **No surface AST.** `languages/gmo/packages/gleam_parser/src/eyg/parser.gleam`
  parses text straight into `ir.Node` (e.g.
  `all_block_from_string_with`, line 39). The IR is
  `Node(m) = #(Expression(m), m)`
  (`languages/gmo/packages/gleam_ir/src/eyg/ir/tree.gleam:9-10`): names,
  single-argument application, records, holes and references
  are preserved un-lowered (ADR-001).
- **Consumer-time macros.** A transformer is an ordinary
  top-level `let` whose value is a
  `{transformer: <lambda>, effects: []}` record
  (`examples/macros/field_macros.eyg`); expansion reads the
  macro's block back from the store and rewrites the
  consumer's IR before inference.
- **Packets are IR.** A bundle is a tar with a manifest
  (`spec: "eyg/pkg/1"`) plus one dag_json block per module;
  a block's CID is SHA-256 over its dag_json bytes under the
  dag_json codec (`languages/gmo/packages/gleam_ir/src/eyg/ir/cid.gleam`).
  The macro body is therefore already IR before any consumer
  sees it.

## Design

### Custom AST

A small, surface-shaped tree with spans, distinct from
`ir.Node`: literals, variables, lambdas, application, `let`
chains, record literals, `match`, and macro-call nodes.
It exists only inside the front-end; nothing in
`languages/gmo/packages/` changes. The AST is deliberately *not* a
second IR: it may carry sugar (infix, multi-argument
applications, `True`/`False`) that lowering erases.

### Surface macros, expanded at author time

A macro definition is a top-level form in the custom
syntax; a macro call is a head-position AST node. Expansion
runs on the AST, before any lowering, and macro bodies
are functions over AST nodes — the Lisp shape, not the
transformer shape (no `Ok`/`Error` result, no
`{transformer: …, effects: []}` record, no store fetch).
Expansion is deterministic: the same source text always
expands to the same AST, so content addressing downstream
is stable.

### Hygiene

Sets of scopes, following
`docs/world/proposed/hygienic-macro-layer.md`: every
binding form and every expansion contributes a scope;
identifiers carry a set of scopes and bind to the nearest
binding whose set is a subset. Scope tokens are
canonicalised (or erased) before lowering, so expanded
programs hash identically for identical source — the
content-addressing constraint that rules out gensym-style
fresh names.

### Lowering to IR

A total function from the expanded AST to `ir.Node`, one
case per AST constructor, mirroring what the existing
parser does from text. The spike covers a subset
(literals, variables, lambdas, application, let chains,
record literals, `match`, tags); the full surface is
follow-up work. Lowering must preserve spans as far as
the IR's metadata allows.

## Interop guarantees

- **Shipped packages are plain IR.** Because expansion
  happens before lowering, a published bundle is a
  standard `eyg/pkg/1` tar of dag_json blocks — CID-identical
  to what the existing parser produces for the equivalent
  program, and consumable by upstream EYG with no macro
  support at all.
- **No consumer-side macro machinery.** Upstream consumers
  never see a macro definition, a call, or a store fetch.
- **The guarantee is tested, not asserted:** the spike
  asserts CID equality between its lowered IR and the
  existing parser's output for the same program, and
  against `spec/ir_suite.json` entries for the covered
  subset.

## Reuse vs. replace

| Piece | Verdict |
| --- | --- |
| IR tree, dag_json, CID hashing (`languages/gmo/packages/gleam_ir/`) | Reuse as-is; the interop surface |
| Packet format `eyg/pkg/1` (`spec/pkg_format.md`) | Reuse as-is; the spike emits only IR, packaging stays upstream |
| Existing parser (`languages/gmo/packages/gleam_parser/`) | Reuse as the oracle for interop tests; not modified |
| Transformer macros (`--macros`, `collect_transformers`) | Not touched; consumer-time macros remain a separate, existing feature |
| New: custom AST, surface macro expansion, hygiene, lowering | Built only in `spike/custom-ast-macro/` |

## Spike plan

`spike/custom-ast-macro/` (throwaway, per `spike/PURPOSE`):
a Gleam package depending only on `eyg_ir`. It parses a
small surface subset into the custom AST, expands a
macro over the AST, lowers to `ir.Node`, and tests
CID-equality with the existing parser's output and with
`spec/ir_suite.json`. Run with
`cd spike/custom-ast-macro && gleam test`.

## Decided vs. open

Decided: author-time expansion; IR-only output; scope-set
hygiene; spike-first, no toolchain changes. Open: the full
surface subset and its lowering; whether macro definitions
live in their own modules or inline; error reporting for
bad expansions; whether a shipped front-end ever needs
consumer-side macros (assumed no, by design).

Out of scope: modifying `languages/gmo/packages/`, CLI integration,
publishing, new IR nodes, builtins, `--macros`
default-on, full Tier 2 hygiene, consumer-time macros.

## Verification performed

- `node pi-simple-world-model/bin/world_lint.mjs` — exit 0.
- `node pi-simple-world-model/bin/world_verify.mjs docs/world/proposed/custom-ast-macro-frontend.md` — exit 0, 1 claim checked, 0 failed.
- `node pi-simple-world-model/bin/world_map.mjs --check` — exit 0 (map current).
- The spike's `cd spike/custom-ast-macro && gleam test` is gated in the spike tasks, not here.
