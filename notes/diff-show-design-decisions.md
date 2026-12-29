---
name: diff-show-design-decisions
description: The trade-offs behind `eyg diff` / `eyg show` (W3) - node-path grammar, export reading, arity honesty, consumer reach, and the fetch ladder.
date: 2026-12-16
---

# `eyg diff` / `eyg show`: design decisions (W3)

The code and `languages/gmo/packages/gleam_cli/src/eyg/cli/diff.gleam`'s header carry the
mechanism; this note carries the trade-offs they do not show.

## 1. Node paths are the frozen grammar, not the prototype's labels

The 0.3 measurement's walk
(`.ai-work/measure-w3/measure_w3_test.gleam`) labelled node shapes with
pretty stand-ins ("let/x", "definition", "body"). `spec/node_paths.md` froze
the public grammar at the format freeze: literal serialized member names
(`"0"`, `"l"`, `"v"`, `"t"`, `"b"`, `"f"`, `"a"`, ...), never derived or
pretty names. The shipped walk maps each shape to the member names its
document is written with, per `eyg/ir/dag_json`'s layout: Apply -> `f`/`a`,
Let -> `v`/`t`, Lambda -> `b`. A path a tool prints is a path `decode_spanned`
can resolve, which a pretty label is not.

## 2. The export set is read, not declared

A module's exports are the Extend labels of the record spine at the tail of
its let chain (`ir.record` folds left-to-right, so the first source field is
the outermost spine step and sits at `f/a`, the second at `a/f/a`, ...). A
module whose final expression is not such a spine exports nothing - the delta
says "none", not an approximation. The trade-off: a module that exports
through some other shape (a published interface declaration, say) reads as
having no exports today. That is honest about the IR, and the trigger to
revisit is the first interface-declaration format that lands.

## 3. Arity is the honest best-effort measure

Arity is the leading nested-Lambda depth of the export's value. The IR cannot
tell a curried parameter from a returned function - `(x) -> { (y) -> { x } }`
is one term whether the author meant a curried function or a function that
returns one - and the count is the signature measure the IR supports. An
export that references a let-bound variable carries arity zero: the lambda is
bound elsewhere, and the record only cites the name. The numeric comparator
for release tokens (M3.5) is a separate deferred decision; this is not it.

## 4. Consumer reach names the cited package; it does not resolve it

`--consumer <src>` walks the consumer for `Apply(Select(label), _)` sites and
reports, per changed export, the sites that select it. A site that cites
`@pkg.field` carries the package it cites; the report prints it and stops.
Which package a selection resolves to - through the lockfile, the record
tier, the hub - is the checker's job, and a review tool that re-derived it
would be a second, drift-prone resolver. The trade-off: the reach section
answers "what in the consumer mentions the changed export", not "what will
break". The latter needs the checker's own pass, which is where the prove
step already lives.

## 5. The fetch ladder never falls through corruption

`store.get` answers Found/Missing/Corrupt. Found decodes; Missing goes to the
hub client's CID-verified origin-and-mirrors ladder; Corrupt is a named
refusal. A poisoned store that fell through to the hub would serve the hub's
block over the poisoned one without anyone learning the store is bad - the
store's own module header says corruption is distinct from a miss for exactly
this reason, and the review commands obey it.

One known reach: a block whose bytes hash to its CID but are not a valid IR
document decodes through `dag_json`'s decoder, which has the recorded
malformed-input hang (`notes/dag-json-recursive-decoder-hang.md`, escalated,
unfixed). Blocks the toolchain lands are canonical; an adversarial block is
the escalated bug's territory, not this command's to work around.

## 6. Pruning is canonical-JSON equality, tested by visit count

Two subtrees whose canonical JSON encodings (`dag_json.to_data_model`,
structure-only) are equal are equal subtrees - the same bytes a subtree CID
would name, compared before hashing. The walk prunes there and counts every
node it visits; the suite's pruning test reads the count against
`count_nodes` of the whole module (the 0.3 measurement cut 94% of visited
nodes on the real edit pair; the test asserts the same mechanism on a wider
synthetic module). The trade-off: recomputing a subtree's canonical JSON at
every node is quadratic in the worst case - fine at review-tool sizes, and
the trigger to revisit is the first real module pair where the diff itself
becomes the slow part.