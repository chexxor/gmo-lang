---
id: row-polymorphism
type: adr
owner: delegate
status: proposed
verified_at: 2026-12-29
verify: "! grep -rq 'ir\.Remove' languages/gmo/packages/*/src --include='*.gleam' && grep -q 'Record Update (Extension Spread)' guides/learn/syntax.md && grep -q 'Rest patterns.*Not covered' guides/use/records.md && grep -q 'equal: (a, b)' eyg_packages/pantry/index.eyg && ! grep -qE 'add_admin|set_age|omit_password|name_and_rest' eyg_packages/pantry/index.eyg"
confidence: medium
sources: [guides/learn/syntax.md, guides/learn/writing_scripts.md, languages/gmo/packages/gleam_analysis/src/eyg/analysis/type_/isomorphic.gleam, languages/gmo/packages/gleam_analysis/src/eyg/analysis/type_/binding/unify.gleam, languages/gmo/packages/gleam_analysis/src/eyg/analysis/inference/levels_j/contextual.gleam, languages/gmo/packages/gleam_parser/src/eyg/parser/parser.gleam, languages/gmo/packages/gleam_parser/src/eyg/parser/lexer.gleam, languages/gmo/packages/gleam_ir/src/eyg/ir/tree.gleam, eyg_packages/json/index.eyg, docs/world/proposed/scoped-labels.md, docs/world/proposed/record-reflection.md]
supersedes: null
superseded_by: null
---

# row-polymorphism

Proposal: row polymorphism first, then a term-level record algebra
and optional fields — a tiered alternative to both the
`record-reflection.md` builtin family and the
`scoped-labels.md` re-founding, digested from a second expert
sketch. Tier 1 is partially implemented (2026-12-27, inference-only,
no new builtins): extension spread and named-field destructuring.
Rest patterns landed the same day via a new `Remove` IR node and
were removed again the same day: the IR is upstream and stable, and
no composition of the remaining nodes materialises "all other fields"
(a runtime-label builtin would lose the row-minus type guarantee).
The `\ field` absence syntax and the `Lacks` constraint are deferred.
The no-new-builtins goal (operator, 2026-12-26) applies throughout.

## Why

Three properties cause the merge problem:

- **Ordered fields.** `{name, age}` and `{age, name}` are distinct
  shapes: `rewrite_row` walks the chain and binds unbound tails to a
  fresh `RowExtend`. A merge still has to decide a result order
  (Tier 2).
- **Open only at the type level, closed at the term level.** The
  analysis type is `Record(Type(var))` over a `RowExtend` chain
  (`isomorphic.gleam:14-17`) whose tail may be an unbound `Var` —
  the open row behind the prose contract
  `{script: (List(String)) -> Int, ..}` (`writing_scripts.md:37`).
  At the term level, `{f: v, ..r}` was overwrite-only
  (`contextual.gleam:1110`, `syntax.md:356-366`): a named field
  had to already exist; `{new_field: 1, ..person}` failed.
  Destructuring had no rest or spread syntax (`syntax.md:179`). Both gaps closed in Tier 1 (see below).
- **No field-name polymorphism.** A function body must name every
  field it produces, so nothing is written once for "any record".

## Tier 1 — Row polymorphism (the key feature)

Generalise the `..` in module signatures into real row variables,
with extension, removal, and absence:

```eyg
// types only — r stands for "some remaining fields"
update_name : ({name: String, ..r}, String) -> {name: String, ..r}
// removal: result is r with `name` deleted
hide_password : ({password: String, ..r}) -> {..r \ password}
```

One `update_name` works for any record that has `name`, instead of
one function per shape; `let {name, ..rest} = person` gets a meaning
(`rest : ..r \ name`), the prerequisite for Tiers 2 and 3. Needed
for the full tier: row concatenation for merges and a *negative*
constraint (`..r \ field`) so absence can be stated — e.g. "`b`
must not already have field `x`" when collisions should be a
compile-time error rather than right-biased. Rows scoped to
functions and module interfaces, not data.

**The EYG-native wrinkle:** EYG has no type-annotation syntax at
all — no parser for types, no `let x : T` in `eyg_packages/`. The
`..r` and `\ field` notation above is proposal syntax, not EYG
today. Tier 1 therefore needs either new annotation syntax (a
surface change the sketch does not cost) or inference-only row
variables: row tails already unify as `Var`s, so the
generalisation could be purely in inference.

**Implemented 2026-12-27, inference-only, partially.** The parser
emits a new `Remove` IR node per named field of a rest pattern; the
`remove` prim types it
`Record(RowExtend(l, _, q(1))) -> Record(q(1))` via
`rewrite_row`, so `rest` is the input row minus the named fields
and no `Lacks` constraint was needed. Record literals desugar
their `..` branch to `Extend`, adding as well as overwriting.
Deferred: `\ field` absence syntax and the negative constraint.
See `notes/tier1-scope.md` and `examples/row_polymorphism/`.

**Digest 2026-12-27:** see `record-update-elaboration.md` —
`Remove` is implemented, and removing `..` syntax is 2b +
label sugar, no new IR node; `k`/`L`+`O` and `Lacks` deferred.

## Tier 2 — A real record algebra at the term level

| Feature | Sketch | Unlocks |
| --- | --- | --- |
| Extension/merge spread | `{..a, ..b}` (right-biased) or `{..a, new_field: 1}` | Actual merge; adding fields without listing the base |
| Rest patterns | `let {name, ..rest} = person` | Split a record; `rest` typed as `..r \ name` |
| Omit / pick | `{..omit(rec, [password, token])}` | Redaction, projection |
| Rename | `{..rename(rec, {firstName: name})}` | Bound to key-position-only arguments |
| Deep update | `{..set(path, v, rec)}` | Nested patches; needs a path type, not just strings |
| Accessor functions | `.name` as a value, so `map(records, .name)` | Removes the `(p) -> p.name` noise everywhere |

Two choices matter more than the syntax: **collision policy belongs
in the type** — right-biased for a `merge` *function* and
collision-rejecting for the *operator*; and **order must be
specified** (base fields in place, new fields appended) so
serialisation, `==`, and type identity stay deterministic. Today
`Value.Record` is a `Dict` and `!equal` is order-insensitive.

**No-builtins reading:** spread and rest patterns are syntax over
IR nodes that already exist (`Extend`, `Select`, `Overwrite`) plus
a concat/rest node — not builtins. `omit`, `rename`, `set` as
sketched are `!name`-shaped; under the goal they must be library
functions or syntax. `{..b, ..a}` plus `{..rest}` cover merges whose
shape is known at the call site; they do not give a single
`merge : (a, b) -> a+b`.

## Tier 3 — Optional fields and defaults (patch semantics)

Most "merge" uses are really "apply a patch" — better solved by
optional fields than by spread:

```eyg
let patch = {name: Some("Alicia"), age: None}
type User = {name: String, age: Int = 30, role: String = "reader"}
{name: "Alice"}   // age and role filled in
```

Defaults give two-record merging for free at *literal* sites and
compose with Tier 1: a defaulted field is present in the type but
optional in the literal (`Option None` = "leave alone" when a patch
is spread). `type User = …` is proposal syntax, so this tier
carries the same annotation-syntax question as Tier 1.

## Tier 4 — Compile-time reflection (only if you want the truly generic merge)

`merge : ({..r}, {..s}) -> {..r ++ s}` with unknown `r` and `s`
needs a type-level notion of "list of fields": `Fields(r)` as a
type-level list, so the result is `concat(r, s)` with `s` winning
on clashes — needing type-level functions or row union in the
checker, plus a decision on `++` when field types differ. The
erased-reflection alternative is `!record_field_names(x) :
List(String)`, usable only where the compiler can constant-fold.

**Under the no-new-builtins goal the `!record_field_names` route
is out**; Tier 4 is not recommended for the core either —
type-level field lists make inference harder and risk EYG's
minimal-IR layering. Cap reflection at "field names visible to
the type checker, erased from the runtime".

## Tier 5 — Boundary behaviour

- **Decoding:** a JSON (or env/config) decode of a record should
  default to tolerating unknown fields and reporting them as a rest
  (`{..r}`). The `json` package is the natural home; today its
  decoders are field-by-field (`decode.field`, `decode.object`).
- **Errors:** "missing field `x` in record with fields `y, z`" and
  "field `x` was added by spread but is not in the declared type
  `{..r}`" — missing-field errors multiply, so the checker's
  messages are part of the feature.
- **Equality/ordering:** state whether record equality is
  order-sensitive; `==` structural on the field *set* while
  serialisation order stays deterministic.

## Suggested MVP order

1. Rest patterns + row variables — smallest change, biggest payoff. **Done 2026-12-27, then removed the same day with the `Remove` IR node (IR is upstream/stable); rest patterns need a field-deletion primitive no remaining node provides.**
2. Extension spread — right-biased, field order as written. **Done 2026-12-27.**
3. `omit` / `rename` with literal key arguments — redaction/patching.
4. Optional fields with defaults — most merge call sites disappear.
5. Type-level row union — only if 1–4 are not enough.
6. Reflection — not recommended for the core.

## Relation to the other proposals

- **vs. `scoped-labels.md`:** two answers to the same problem.
  Scoped labels legalise duplicate labels, so absence constraints
  are unnecessary and merge is concatenation by construction; this
  sketch keeps distinct labels and buys absence with a negative
  constraint (`\ field`). Scoped labels change the value
  representation (`Dict` → ordered association list) and make order
  observable; this sketch keeps `Dict` and specifies order only at
  merge sites. The two are not obviously composable.
- **vs. `record-reflection.md`:** Tiers 1–2 deliver the structural
  subset of that plan (`record_merge`, `record_get`,
  `record_fields`) without builtins, and Tier 3 covers the
  defaults-plus-override case that plan motivates. That plan's
  Phases 1–3 (builtin family) remain on hold under the
  no-new-builtins goal. `unordered-records.md` argues against a second record kind and that step 1 (canonical type identity) is already largely true in unification.

## Tradeoffs

Keeps distinct labels and a write-once update helper without
changing the runtime representation; pays in syntax and
constraint machinery.

| Alternative | Gain | Lose |
| --- | --- | --- |
| `scoped-labels.md` | Keeps `Dict`, no duplicate labels to print or canonicalise, no second kind | Needs negative constraints (`\ field`) where scoped labels need none; no `concat` constructor |
| `record-reflection.md` | No `!name` entries; operations are structural, not builtins | Needs annotation syntax or inference-only row variables — neither exists yet |
| `unordered-records.md` | Rest patterns, spread and defaults, not just canonical identity + a bare merge operator | Pays for negative constraints and (Tier 1) annotation syntax; `Map` is orthogonal, not included |
| `record-merge.md` | Merge is syntax over existing IR nodes, not a builtin; rest patterns unlock per-shape helpers | Tier 4 (type-level field lists) is the only route to a truly generic `merge`, and it is the layering risk |

What it does not buy: duplicate labels, a witness eliminator, or a `Map`.

## Verification performed

Run on 2026-12-26 from the repository root:

- `! grep -rq 'Lacks\|RowVar' languages/gmo/packages/gleam_analysis/src languages/gmo/packages/gleam_parser/src && grep -q 'Only fields already in the record can be overwritten' guides/learn/syntax.md && grep -q 'there is no rest or spread syntax' guides/learn/syntax.md && grep -q 'fn overwrite' languages/gmo/packages/gleam_analysis/src/eyg/analysis/inference/levels_j/contextual.gleam` — exit 0 (no row-variable or `Lacks` machinery; overwrite-only update; no rest patterns).
- `grep -rn 'let [a-z_]* :' eyg_packages/ --include='*.eyg'` — no matches: no type-annotation syntax in source files; `{script: …, ..}` in `writing_scripts.md:37` is prose for an open row (tail `Var`), and `..r` / `\ field` / `type User = …` are proposal syntax.
