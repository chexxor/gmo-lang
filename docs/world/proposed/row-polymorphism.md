---
id: row-polymorphism
type: adr
owner: delegate
status: proposed
verified_at: 2026-12-27
verify: "! grep -rq 'Lacks\\|RowVar' packages/gleam_analysis/src packages/gleam_parser/src && grep -q 'Only fields already in the record can be overwritten' guides/learn/syntax.md && grep -q 'there is no rest or spread syntax' guides/learn/syntax.md && grep -q 'fn overwrite' packages/gleam_analysis/src/eyg/analysis/inference/levels_j/contextual.gleam"
confidence: medium
sources: [guides/learn/syntax.md, guides/learn/writing_scripts.md, packages/gleam_analysis/src/eyg/analysis/type_/isomorphic.gleam, packages/gleam_analysis/src/eyg/analysis/type_/binding/unify.gleam, packages/gleam_analysis/src/eyg/analysis/inference/levels_j/contextual.gleam, packages/gleam_parser/src/eyg/parser/parser.gleam, packages/gleam_parser/src/eyg/parser/lexer.gleam, packages/gleam_ir/src/eyg/ir/tree.gleam, eyg_packages/json/index.eyg, docs/world/proposed/scoped-labels.md, docs/world/proposed/record-reflection.md]
supersedes: null
superseded_by: null
---

# row-polymorphism

Proposal: row polymorphism first, then a term-level record algebra
and optional fields — a tiered alternative to both the
`record-reflection.md` builtin family and the
`scoped-labels.md` re-founding, digested from a second expert
sketch. Nothing is implemented. The no-new-builtins goal
(operator, 2026-12-26) applies throughout: Tiers 1–3 are syntax and
inference, not `!name` entries.

## Why

Three properties of today's records cause the merge problem, each
aimed at by one tier:

- **Ordered fields.** `{name, age}` and `{age, name}` are distinct
  shapes: `do_unify` handles `RowExtend` via `rewrite_row`, which
  walks the chain to the label it needs and binds unbound tails to
  a fresh `RowExtend` (`binding/unify.gleam`). Row order is how the
  chain was built — but a merge still has to decide a result
  order, so order must be *specified*, not incidental (Tier 2).
- **Open only at the type level, closed at the term level.** The
  analysis type is `Record(Type(var))` over a `RowExtend` chain
  (`isomorphic.gleam:14-17`) whose tail may be an unbound `Var` —
  the open row behind the prose contract
  `{script: (List(String)) -> Int, ..}` (`writing_scripts.md:37`).
  At the term level, `{f: v, ..r}` is overwrite-only
  (`contextual.gleam:1110`, `syntax.md:356-366`): a named field
  must already exist; `{new_field: 1, ..person}` fails.
  Destructuring has no rest or spread syntax (`syntax.md:179`).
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
(`rest : ..r \ name`), the prerequisite for Tiers 2 and 3. Needed:
row unification (Wand), row concatenation for merges, and a
*negative* constraint (`..r \ field`) so absence can be stated —
e.g. "`b` must not already have field `x`" when collisions should
be a compile-time error rather than right-biased. Rows scoped to
functions and module interfaces, not data.

**The EYG-native wrinkle:** EYG has no type-annotation syntax at
all — no parser for types, no `let x : T` in `eyg_packages/`. The
`..r` and `\ field` notation above is proposal syntax, not EYG
today. Tier 1 therefore needs either new annotation syntax (a
surface change the sketch does not cost) or inference-only row
variables: row tails already unify as `Var`s, so the
generalisation could be purely in inference. That choice is open
and gates the tier.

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
collision-rejecting for the *operator* (two names, two intents);
and **order must be specified** (sketch: base fields in place, new
fields appended in source order) so serialisation, `==`, and type
identity stay deterministic. Today `Value.Record` is a `Dict` and
`!equal` compares the whole value order-insensitively, so order is
currently unobservable at run time.

**No-builtins reading:** spread and rest patterns are syntax over
IR nodes that already exist (`Extend`, `Select`, `Overwrite`,
`tree.gleam:32-34`) plus a concat/rest node — not builtins.
`omit`, `rename`, `set` as sketched are `!name`-shaped; under the
goal they must be library functions built on structural primitives
or syntax. `{..b, ..a}` plus `{..rest}` patterns cover merges whose
shape is known at the call site; they do not give a single
`merge : (a, b) -> a+b`.

## Tier 3 — Optional fields and defaults (patch semantics)

Most "merge" uses are really "apply a patch", better solved by
optional fields than by spread:

```eyg
let patch = {name: Some("Alicia"), age: None}
type User = {name: String, age: Int = 30, role: String = "reader"}
{name: "Alice"}   // age and role filled in
```

Defaults give two-record merging for free at *literal* sites
(fixing `{new_field: 1, ..person}` being an error today), and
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
is out**, and the expert does not recommend Tier 4 for the core:
type-level field lists make error messages and inference
markedly harder, and this is the one tier that can compromise
EYG's minimal-tree-IR / optional-type-checking layering — the
checker, not the core, has to carry it. Cap reflection at "field
names visible to the type checker, erased from the runtime".

## Tier 5 — Boundary behaviour

- **Decoding:** a JSON (or env/config) decode of a record should
  default to tolerating unknown fields and reporting them as a rest
  (`{..r}`). The `json` package is the natural home; today its
  decoders are field-by-field (`decode.field`, `decode.object`,
  `eyg_packages/json/index.eyg:20-25`), nothing record-shaped.
- **Errors:** "missing field `x` in record with fields `y, z`"
  and "field `x` was added by spread but is not in the declared
  type `{..r}`" — with merge and rows, missing-field errors
  multiply, so the checker's messages are part of the feature.
- **Equality/ordering:** state whether record equality is
  order-sensitive; `==` structural on the field *set* while
  serialisation order stays deterministic, or sort fields
  canonically on construction.

## Suggested MVP order

1. Rest patterns + row variables in function types — smallest
   change, biggest payoff; per-shape update helpers become writeable.
2. Extension spread, with a stated collision policy and field order.
3. `omit` / `rename` with literal key arguments — redaction/patching.
4. Optional fields with defaults — most merge call sites disappear.
5. Type-level row union — only if 1–4 are not enough for arbitrary records.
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

The only proposal that keeps distinct labels *and* gives a
reusable, write-once update helper, without changing the runtime
representation. It pays in syntax and constraint machinery.

| Alternative | Gain | Lose |
| --- | --- | --- |
| `scoped-labels.md` | Keeps `Dict`, no duplicate labels to print or canonicalise, no second kind | Needs negative constraints (`\ field`) where scoped labels need none; no `concat` constructor |
| `record-reflection.md` | No `!name` entries; operations are structural, not builtins | Needs annotation syntax or inference-only row variables — neither exists yet |
| `unordered-records.md` | Rest patterns, spread and defaults, not just canonical identity + a bare merge operator | Pays for negative constraints and (Tier 1) annotation syntax; `Map` is orthogonal, not included |
| `record-merge.md` | Merge is syntax over existing IR nodes, not a builtin; rest patterns unlock per-shape helpers | Tier 4 (type-level field lists) is the only route to a truly generic `merge`, and it is the layering risk |

What it does not buy: duplicate labels, a witness eliminator, or
a `Map`. Tier 4's generic `merge` is the one part that can
compromise the minimal-IR layering.

## Verification performed

Run on 2026-12-26 from the repository root, answering the
sketch's two unverified questions:

- `! grep -rq 'Lacks\|RowVar' packages/gleam_analysis/src packages/gleam_parser/src && grep -q 'Only fields already in the record can be overwritten' guides/learn/syntax.md && grep -q 'there is no rest or spread syntax' guides/learn/syntax.md && grep -q 'fn overwrite' packages/gleam_analysis/src/eyg/analysis/inference/levels_j/contextual.gleam` — exit 0 (no row-variable or `Lacks` machinery; overwrite-only update; no rest patterns).
- `grep -rn 'let [a-z_]* :' eyg_packages/ --include='*.eyg'` — no matches: no type-annotation syntax in source files; the `{script: …, ..}` in `writing_scripts.md:37` is prose for an open row (tail `Var`, `isomorphic.gleam:14-17`), and `..r` / `\ field` / `type User = …` are proposal syntax.
