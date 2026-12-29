---
name: class-elaboration-packet-cooperation
description: What information must survive packet publishing and install for a subscriber to use class dictionaries defined by a packet author — and the gaps that currently break that chain.
date: 2026-12-23
---

# Class elaboration and packet authors: what must survive publish/install

Investigation only; no implementation. Measured against the tree at
`f4b9964d` plus the uncommitted `cultivar` → `packet` rename.

## How the pass works today

- The pass (`languages/gmo/packages/gleam_analysis/src/eyg/analysis/class_/elaborate.gleam`)
  runs before final inference, on the entry program only. A hole is an
  unbound identifier named after a class; the pass infers, pins the class
  parameter from the type at the hole, takes its head
  (`canonical.head_of`), and rewrites the hole to an in-scope binding named
  `<class>_<head>` (or `<class>_any`), or to an `External`.
- An `External` is `{name, reference}` where `reference` is a published
  module whose **entry value** is the dictionary. The hole becomes an
  `ir.Reference`; eligibility is decided by unifying the class row against
  the module's type, fetched by `opt_in.elaborate_tree` through
  `execute.lookup_reference`.
- Classes themselves are not IR. A class is data in a JSON table
  (`languages/gmo/packages/gleam_cli/src/eyg/cli/internal/class_table.gleam`): `label`,
  `parameter`, and `fields`/`dictionary` in a type grammar mirroring
  `eyg/analysis/type_/isomorphic`. There is no surface syntax and no
  wire format for a type; a published module's type is re-derived by
  inference over its IR bytes (`languages/gmo/packages/gleam_hub/src/eyg/hub/cache.gleam`,
  `handle_return`).

## What must survive publishing

1. **The instance modules, as entry values.** Each instance must be its
   own published module whose entry value is the dictionary record, and
   it must be hole-free. A hole inside it would be published as an
   unbound variable: `share.upload` (`languages/gmo/packages/gleam_cli/src/eyg/cli/share.gleam`)
   parses with `source.parse_input` — no opt-in, no elaboration — so
   `eyg publish` never elaborates. Only `eyg bundle` (`pack.gleam`) runs
   the pass, on the entry module, before hashing.
2. **The class definitions.** The class rows (label, parameter index,
   dictionary `Poly`) exist only in the author's JSON table. Nothing in
   the published IR, the hub `ArchivedEntry`, or the `eyg/pkg/1` bundle
   manifest (`spec/pkg_format.md`: exactly three fields, no optional
   fields) carries them. The subscriber must be handed the table — today
   out of band, by the author.
3. **The instance binding: name → CID.** Instance entries in the table
   accept content ids only (`class_table.decode_instances`; `@packet`
   names are rejected because they do not name one version). The CID is
   the identity that survives: name/version resolution (`pin_k` in
   `share.gleam`) pins `@packet:version` to a module CID, and the
   lockfile pins CIDs. An author who publishes an instance must tell
   subscribers its CID, or subscribers must resolve the packet name to a
   CID themselves and write the entry.
4. **Nothing else needs storing.** The instance's *type* need not be
   published: `lookup_reference` re-derives it from the IR bytes
   (store first, hub on miss). The naming convention and head derivation
   are code, not data, so they survive by construction. In-scope
   bindings win over published entries, and an exact `<class>_<head>`
   hides `<class>_any` — precedence across two packets is not defined
   (two published entries for one `(class, head)` are `Ambiguous`).

## What must survive install

- The instance blocks must be in the local store after `eyg add`
  (`add.gleam` lands bundle blocks via `store.put`), or reachable on
  the hub. **Gap:** `opt_in.elaborate_tree` builds its lookup state
  with `store: None` (`opt_in.gleam:127`), unlike `check.gleam:77` and
  `run.gleam:128`, which open `store.open(config.dirs)`. So a
  bundle-installed instance is invisible to elaboration today; only
  hub-reachable instances resolve. Fix: open the store in
  `elaborate_tree` — one line, no format change.
- The class table must be present at the subscriber's invocation:
  every command that elaborates (`run`, `eval`, `check`, `compile`,
  `parse`, `script`, `elaborate`, `upgrade`) takes `--classes <table>`
  separately. There is no default location and no packet-borne table.
- The entry program must contain the holes. Imported modules are never
  elaborated (see `guides/use/class_dictionaries.md`), so a packet
  author cannot ship a hole and expect subscribers to fill it; holes
  are the subscriber's, instances are the author's.

## Recommended next steps (in order)

1. **`elaborate_tree` opens the local store** — unblocks offline /
   bundle-installed instances. Gate: `bin/agent/gate.sh gleam_cli`.
2. **Decide the table's home** (operator decision; this touches the
   publishing format): (a) hub-side attachment next to the release —
   no `eyg/pkg/1` change, but the hub schema gains a field; or
   (b) a `classes` field in the bundle manifest — requires an
   `eyg/pkg/2` freeze in `spec/pkg_format.md`, which the repo rules
   reserve for the operator. Do not pick by convenience.
3. **Wire `--classes` into `publish`** or refuse to publish a module
   containing class holes, so a hole can never be published as an
   unbound variable.
4. **Allow `@packet:version` in instance entries**, resolved to a CID
   through the same pin path at elaborate time, so authors publish by
   name and subscribers do not need to transcribe CIDs.
5. **Define cross-packet precedence** for duplicate `(class, head)`
   instances, or keep `Ambiguous` as the rule and document it.

Rejected for now: encoding class definitions in the IR (would change
the stable IR and every consumer's node-for-node invariant for one
experimental feature) and storing instance types alongside modules
(the type is already re-derivable from bytes; storing it invites
drift).
