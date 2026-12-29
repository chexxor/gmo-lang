---
name: class-elaboration-packet-cooperation-analysis
description: Evidence-based analysis of what must survive publish/install for class dictionaries, from academic typeclass research and other languages; shortlist, recommendation, and implementation points per option.
date: 2026-12-23
---

# Class elaboration and packet cooperation: design-space analysis

Analysis only; no implementation. Builds on
[`class-elaboration-packet-cooperation.md`](./class-elaboration-packet-cooperation.md)
and re-verifies its load-bearing claims against the tree (see Verification).
Implementation may change — the question is which changes the evidence
supports, not which are cheapest today.

## What the research actually distinguishes

Four mechanisms are routinely conflated under "typeclasses". They are
separate decisions, and EYG's design already answers them differently:

1. **Elaboration.** A hole is rewritten into a dictionary value before
   inference. Wadler & Blott (1989) introduced type classes as
   ad-hoc polymorphism over Hindley–Milner; Bottu (ICFP 2019) proves
   elaboration-based resolution coherent *provided* the intermediate
   language binds dictionaries uniquely — resolution may be
   nondeterministic in search order, but the elaborated term must carry
   exactly one dictionary per constraint.
2. **Coherence / uniqueness.** At most one instance per (class, head)
   *globally*: Haskell (by convention plus non-overlap), Rust (checked:
   the orphan rule requires the trait or a type in the impl to be local
   to the crate, precisely so two crates cannot each claim the same
   pair). Scala 3 deliberately drops global coherence: `given`s are
   lexically scoped and resolved by specificity, so the same type can
   legitimately have different instances in different scopes.
3. **Adoption vs. definition.** Dreyer et al., *Modular Type Classes*
   (2007), separate defining an instance from adopting it as canonical:
   a `using` declaration nominates instance modules for a scope, and the
   typing rule rejects overlapping adopted instances. OCaml makes the
   same point structurally: a class is a signature, an instance a
   structure/functor, and availability is by explicit module path —
   nothing is found by search.
4. **Indexing.** Idris and Coq resolve only on constructor-headed
   arguments (instance arguments must be constructors/variables), and
   forbid overlapping instances. EYG's `head_of` pinning a hole from
   the head of the type at the use site is the same move: the key is
   a constructor head, not an arbitrary type expression.

EYG's current shape — holes filled only in the entry program, an
explicit JSON table, in-scope bindings winning, an exact
`<class>_<head>` hiding `<class>_any`, duplicate published entries
reported `Ambiguous` — is closest to Dreyer's adoption model plus
Idris-style head indexing, *not* to Haskell's global search. That
is a strength to keep: it makes instance visibility an explicit,
inspectable act (the table), instead of an emergent property of
whatever happens to be imported.

## EYG, verified against the tree

- `opt_in.elaborate_tree` (`languages/gmo/packages/gleam_cli/src/eyg/cli/internal/opt_in.gleam:110-135`)
  builds `execute.State` with `store: None`; `check.gleam:77`,
  `run.gleam:128`, `eval.gleam:63`, `script.gleam:59` open
  `store.open(config.dirs)`. The install gap in the source note is real.
- `class_table.decode_instances` accepts only `content` CIDs
  (`class_table.gleam`, `instance/1`); `encode_table` emits classes
  only. `share.gleam` pins `@packet:version` via `pin_k` during
  `do_load`, but `share` parses with `source.parse_input` and never
  elaborates; `pack.gleam:elaborate_entry` is the only publish-side
  elaboration, and only when `--classes` is given.
- `elaborate.gleam` header states the limits plainly: flat,
  depth-blind scope; provenance (which module declared the class or
  head) is *not* checked; two published entries under one name are
  `Ambiguous`. `spec/pkg_format.md` freezes the manifest at exactly
  three fields, no optional fields, byte-identical bundles.

## The seven options, mapped

### S1. Open the local store in `elaborate_tree` — **adopt first**
No format change; `lookup_reference` already consults the store before
the hub (`languages/gmo/packages/loam/src/loam/execute.gleam:365-382`). Every other
language system gets this for free because instances live in the
compiled unit; EYG must do it explicitly. *Implementation points:*
one-line `store: Some(store.open(config.dirs))` in `elaborate_tree`;
test: bundle an instance, install offline, elaborate a hole against
it. Gate: `bin/agent/gate.sh gleam_cli`.

### S2. Generic `attachments` in the bundle manifest — **amend `eyg/pkg/1` in place**
`eyg/pkg/1` is internal/UAT-only (see Verification), so the format
is amended rather than versioned: the manifest gains one mandatory
field, `attachments` (an array, possibly empty), whose entries are
pointers to non-program blocks:

```json
{"for": "<block CID>", "tag": "eyg/classes/1", "cid": "<attachment CID>"}
```

The payload travels as a `blocks/<cid>` tar entry like any block,
decoded by its hash-schema tag — the `eyg/ir/1` precedent. The
manifest is still not hashed, so no block CID, root, or lockfile
entry changes; the attachment is a *declaration*, not executable
content, and a consumer that does not understand its tag ignores it.
This is the same shape `docs/world/proposed/ir-source-bridge.md`
proposes for provenance (its option B), so the two are designed once.

First tenants:

- `eyg/classes/1` — the class table (classes + instance entries).
  Precedent: OCaml signatures travel with the compiled module.
- `eyg/source/1` — the original source text of a block.
- `eyg/sourcemap/1` — subtree-CID → span mappings, naming the
  `eyg/source/1` CID they index into (the bridge proposal's
  recommended node naming; traversal indices are walk-dependent).

Source text vs. spans only: spans are useless offline unless the
consumer already has the file, and diagnostics through imported
library code are the goal — so ship both, and make source opt-in
per publish (some authors will not want their text redistributed).
A missing map degrades to today's behaviour (no positions), never
to an error. *Points:* `Manifest`/`Block` + `attachments` decoder in
`bundle.gleam` (manifest/tar agreement both ways); tag-aware
verification in `loam` (hash universal, decode per-tag —
`verify_store_block` currently requires `dag_json` terms); a raw
`lookup_attachment(tag, cid)` distinct from module `lookup_reference`;
`eyg add` lands attachments, GC retains them; `elaborate_tree`
falls back to the attachment after `--classes`; diagnostics render
through a map only when one is present. Hub-side attachment (the
former S2a) is a bridge only: it fails the offline case S1 fixes.

### S3. Gate `publish` on holes — **adopt with S1**
`eyg share` must either run the pass (with a table) or refuse a
module containing a class hole, so a hole can never be published as
an unbound variable. Precedent: Rust rejects the orphan impl at
compile time rather than publishing a crate that only works in one
consumer. *Points:* scan the parsed tree for unbound class-labelled
identifiers in `do_load`/`share` when no `--classes` is given, or wire
`--classes` through `share` exactly as `pack.elaborate_entry` does;
test: publish a holey module without a table → named refusal.

### S4. `@packet:version` in instance entries, resolved at elaborate time — **adopt**
Authors publish by name; the resolver pins name → CID through the
same `pin_k` path `share` uses. Precedent: every registry system —
humans name versions, tools pin CIDs/commits. *Points:*
`decode_instances` accepts `package`/`version` alongside `content`;
`elaborate_tree` resolves via the hub client (store first) before
`instance_types`; lockfile records the resolved CID so elaboration
is reproducible; keep `content` as the escape hatch for
unregistered instances.

### S5. Cross-packet precedence — **define the rule, keep `Ambiguous` as its failure mode**
Evidence splits two ways. Global uniqueness (Haskell/Rust) needs a
provenance check EYG does not have: `External` carries only a name
and a reference, and `elaborate.gleam` explicitly does not check
which module declared the head or the class — the orphan rule cannot
be enforced until provenance is recorded. Lexical/specificity
precedence (Scala, and Dreyer's `using` + non-overlap) needs only
what EYG already has: in-scope first, exact over `_any`, then
`Ambiguous`. *Recommendation:* adopt the lexical rule now, document
it, and defer the Rust-style orphan/provenance check until
`External` records an owner (class packet, head packet). *Points:*
write the precedence order down in `guides/use/class_dictionaries.md`;
add tests for in-scope-vs-published and exact-vs-blanket; add
provenance fields only when the orphan check is actually built.

### R1. Encode class definitions in the IR — **rejected, reaffirmed**
Bottu's coherence proof needs uniqueness in the *intermediate*
language, but EYG's intermediate language already has dictionaries
as ordinary entry values; only the class *definition* (metadata for
the elaborator) is missing from the wire. Encoding it in the IR
would change the stable interface (`spec/README.md`, ADR-001) and
every consumer's node-for-node invariant for one experimental
feature. *Points if ever reopened:* a new `eyg/ir/2` schema, not a
node addition to `eyg/ir/1` (per `pkg_format.md` hash-schema rule).

### R2. Store instance types alongside modules — **rejected, reaffirmed**
`lookup_reference` re-derives the type from IR bytes, store first,
hub on miss; the hub `cache.handle_return` does the same on return.
Storing a second copy invites drift — the exact failure
`pkg_format.md`'s "build preserves, never rehashes" policy exists to
prevent. *Points:* none; if a future need appears, store a *hash*
of the derived type for staleness detection, never the type itself.

## Recommendation

1. **Now, no format change:** S1 + S3 + S4. These close the
   publish/install gaps entirely for hub- and bundle-installed
   instances, and S5's lexical rule documents precedence.
2. **Next:** amend `eyg/pkg/1` with the generic `attachments` field
   (S2) — classes, source, and source maps as first tenants. Keep
   `eyg/pkg/1` (unpublished, internal/UAT-only); do not mint a
   `pkg/2` for one field. Hub-side attachment only as a bridge.
3. **Defer:** the Rust-style orphan/provenance check (S5, second
   half) until `External` can name an owner; keep `Ambiguous` until
   then. R1 and R2 stay rejected.

## Verification

EYG claims above were confirmed by reading `opt_in.gleam`,
`class_table.gleam`, `elaborate.gleam`, `pack.gleam`, `share.gleam`,
`bundle.gleam`, `loam/execute.gleam`, `spec/pkg_format.md`,
`docs/world/proposed/ir-source-bridge.md` and grepping
`store.open` / `elaborate_tree` / `lookup_reference` / `eyg/pkg/1`
across `packages/` and the repo (format freeze in the `M0a` commit;
`eyg/pkg/1` occurrences outside spec/tests are UAT persona runs
against local builds, no release tag or announcement found). External claims were fetched
via kagi_search this session; sources:

- Wadler & Blott, "How to make ad-hoc polymorphism less ad hoc",
  POPL 1989 — https://dl.acm.org/doi/10.1145/75277.75283
- Bottu, "Coherence of Type Class Resolution", ICFP 2019 —
  https://arxiv.org/abs/1907.00844
- Dreyer et al., "Modular Type Classes" (2007) —
  https://www.cs.cmu.edu/~rwh/papers/mtc/full.pdf
- Rust Reference, Implementations (orphan rule / coherence) —
  https://doc.rust-lang.org/reference/items/implementations.html
- HaskellWiki, Orphan instance —
  https://wiki.haskell.org/Orphan_instance
- Scala 3, Given instances —
  https://docs.scala-lang.org/scala3/reference/contextual/givens.html
- Idris 2, Interfaces (non-overlap, constructor-headed instances) —
  https://idris2.readthedocs.io/en/stable/tutorial/interfaces.html
- OCaml, Functors — https://ocaml.org/docs/functors
