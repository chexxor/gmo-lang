---
id: unordered-records
type: adr
owner: delegate
status: proposed
verified_at: 2026-12-29
verify: "! grep -rq 'MapEmpty\\|MapInsert' languages/gmo/packages/gleam_ir/src/eyg/ir/tree.gleam && ! grep -Eq '\"name\": \"(map|dict)[^\"]*\"' spec/builtins.json && grep -q 'Record(fields: Dict' languages/gmo/packages/gleam_interpreter/src/eyg/interpreter/value.gleam && grep -q 'fn rewrite_row' languages/gmo/packages/gleam_analysis/src/eyg/analysis/type_/binding/unify.gleam"
confidence: medium
sources: [languages/gmo/packages/gleam_interpreter/src/eyg/interpreter/value.gleam, languages/gmo/packages/gleam_compiler/src/eyg/compiler/js.gleam, languages/gmo/packages/gleam_analysis/src/eyg/analysis/type_/binding/unify.gleam, languages/gmo/packages/gleam_ir/src/eyg/ir/tree.gleam, spec/README.md, spec/builtins.json, guides/learn/writing_scripts.md, eyg_packages/json/index.eyg, docs/world/proposed/scoped-labels.md, docs/world/proposed/row-polymorphism.md]
supersedes: null
superseded_by: null
---

# unordered-records

Proposal: do **not** add a second kind of record (an "unordered
record"). Digest of an expert response to that idea. The verdict:
almost every demand for unordered records collapses into one of
three simpler things — order-insensitive *type identity*, a *map*
with runtime keys, or a *merge operator* — each served by a change
that does not duplicate the record concept. Nothing is
implemented; the three-step alternative below is the proposal.

## Why

An unordered record with **statically known fields** is, operationally,
just a record whose field names the compiler sorts: sort the labels,
assign slots, done. The only thing that changes is type identity —
whether `{name: String, age: Int}` and `{age: Int, name: String}`
are the same type. That's a checker change, not a new value.

Conversely, if the fields are **not** known at compile time, you
don't have a record at all — you have a map, with a type like
`Map(String, a)`, no static field access, and operations records
don't have (insert by runtime key, iterate, size). Genuinely new,
but a different data structure, not an unordered record.

The interpreter already stores records in a map:
`Record(fields: Dict(String, Value(m, context)))` (`value.gleam:10`);
the JS backend builds plain objects via `Object.entries`
(`js.gleam:189`). Field order is a property of the syntax, the
IR's `Extend` chain, and the type checker — not of the runtime
data. The mismatch is worth fixing on the type side, and if you
want to ratify reality, that is a decision about the checker's
equality, not a new node kind.

## The costs specific to EYG

- **IR stability is an explicit promise.** `spec/README.md:15-16`:
  the IR is "the stable interface for the language" and there is
  "no syntax" — the surface is an adapter to it. A second record
  kind means new expression nodes (`Extend`-for-maps? `MapEmpty`?
  new label semantics?), and every change to the node set touches
  the hashing/content-address story. The expert's stronger quote —
  "any program will continue to work indefinitely… all changes to
  the IR are conducted in a backwards compatible way" — comes from
  the roadmap page and was **not** found in-tree; treat it as
  unverified locally, not load-bearing.
- **Two almost-identical types double the rules.** Row types,
  extensible-module subtyping, pattern matching, structural
  equality, printing and serialisation all need both cases. Erlang's
  record-vs-map split is the standing cautionary tale; Elixir
  responded by making structs a thin layer over maps precisely to
  avoid a parallel record algebra (the expert's framing).
- **You lose what ordered rows make cheap for modules.** Module
  types lean on extensibility — `{script: …, ..}` with an extra
  `shell` field allowed (`writing_scripts.md:45`) — which ordered
  rows handle by searching the chain: `rewrite_row` walks to the label wherever it sits (`binding/unify.gleam:157-196`), not just a prefix. An unordered variant needs
  set constraints and field-set union, i.e. the row-polymorphism
  machinery, paid for in a second place.
- **Boundary ambiguity.** Wherever an unordered record meets an
  ordered one (JSON in/out, printing, comparing, merging) you must
  choose an order, and you're back to the ordered thing. The second
  kind only "wins" if the whole program uses it — at which point
  you've replaced records with maps and lost static fields.

## Where the intuition is right

Unordered semantics are the right default at **data boundaries** —
JSON objects, config files, HTTP query params, environment
variables, anything a third party produced. There, field order is
noise and "merge patch" is the natural operation. That's an
argument for the *boundary decoder* producing a map or an
order-insensitive record, not for a second in-language record kind
(cf. `row-polymorphism.md` Tier 5). And merge genuinely wants set
semantics: `{name: String, age: Int}` merged with
`{age: Int, role: String}` should be expressible regardless of the
order the fields were written in — a row-union operation on the
existing record type, needing no new value form.

## What to do instead, in order

1. **Make record type identity order-insensitive in the checker** —
   canonicalise field order (sort by label) when comparing/unifying
   records. *Already true for unification* — the expert's step 1, as stated for unification, is already done:
   `rewrite_row` (`binding/unify.gleam:157-196`) recurses past
   non-matching labels and reorders around the label it needs, so
   `{a: 1, b: 2}` and `{b: 2, a: 1}` unify. The open question is
   whether every other type-comparison path (printer, scheme
   handling) is equally order-insensitive — unverified here.
2. **Add a merge operator with defined semantics** — base order,
   right-biased on clashes, new fields appended or sorted per
   step 1. This answers the original motivation directly; it is
   `row-polymorphism.md` Tier 2's spread, and needs no new value
   form.
3. **Only then, if dynamic keys are actually needed, add
   `Map(String, a)` as a distinct type** — a real new concept with
   its own operations, iterated in a specified order (lexicographic
   by key) so determinism survives, and representable over existing
   binaries/lists so the IR needn't grow a node kind. Today there is
   no map/dict builtin at all (29 builtins in `spec/builtins.json`,
   none map/dict), so this would be additive rather than
   competitive. The one concession: *dynamic-key records with typed
   static access to a known subset* ("open record with a known
   core") — better expressed as row types over one record, not two
   record types.

## Relation to the other proposals

- **vs. `scoped-labels.md`:** scoped labels change the value
  representation to legalise *duplicate* labels and make order
  observable; this response is about *unordered* records and
  argues even that need is met by canonicalisation + a merge
  operator. The duplicate-label question is distinct and is not
  answered by this response.
- **vs. `row-polymorphism.md`:** step 2 is Tier 2's extension
  spread; step 3's `Map` is orthogonal to the tiers, and Tier 5's
  boundary decode is where the "unordered at boundaries" intuition
  is honoured.

## Tradeoffs

The only proposal that keeps the current `Dict` runtime and IR
node set. It buys determinism and no new value forms; it does
not buy field-level polymorphism.

| Alternative | Gain | Lose |
| --- | --- | --- |
| `scoped-labels.md` | No ordered-association-list representation, no `eq-swap`, no witness | No duplicate labels; absence must be stated, not shadowed |
| `row-polymorphism.md` | No annotation syntax, no negative constraints, no defaults machinery | No rest patterns, spread, or `omit`/`rename`; merge is a bare operator, not an algebra |
| `record-reflection.md` | No `!name` entries, no closed-row rule, no `Dynamic` question | No enumeration (`record_fields`) or literal-label `record_get` |
| `record-merge.md` | Step 1 (canonical identity) is cheaper than any new typing rule; step 3's `Map` is a distinct, honest type | Step 2's merge operator still needs the closed-row typing rule; `Map` iteration order must be specified |

What it does not buy: a generic `merge : (a, b) -> a+b`, field
enumeration, or defaults. Step 1 is already largely true in
unification, so the real work is step 2 — the same rule
`record-merge.md` option A needs.

## Verification performed

Run on 2026-12-26 from the repository root:

- `grep -n 'Record(fields: Dict' languages/gmo/packages/gleam_interpreter/src/eyg/interpreter/value.gleam` — exit 0, line 10; `grep -n 'Object.entries' languages/gmo/packages/gleam_compiler/src/eyg/compiler/js.gleam` — exit 0, line 189.
- `sed -n '157,196p' languages/gmo/packages/gleam_analysis/src/eyg/analysis/type_/binding/unify.gleam` — `rewrite_row` recurses past non-matching labels and reorders; unification is already order-insensitive (verified by reading, not by a new test).
- `python3 -c "import json; names=[b['name'] for b in json.load(open('spec/builtins.json'))['builtins']]"` — 29 builtins, no `map`/`dict` names; `grep -q 'stable interface' spec/README.md` — exit 0, line 15.
- `grep -rn 'shell' guides/learn/writing_scripts.md` — exit 0, line 45: a module with a `shell` field is a valid shell config. The "indefinitely / backwards compatible" IR quote was searched for in `spec/` and `guides/` and **not found** (no matches).
