---
id: class-dictionaries-imports-gaps
type: adr
owner: delegate
status: proposed
verified_at: 2026-12-29
verify: "grep -q 'pub fn with_classes' languages/gmo/packages/gleam_cli/src/eyg/cli/internal/opt_in.gleam && grep -q 'linked_execute' languages/gmo/packages/gleam_cli/src/eyg/cli/run.gleam && grep -q 'fn lookup_relative' languages/gmo/packages/loam/src/loam/execute.gleam && grep -q 'entry program' guides/use/class_dictionaries.md"
confidence: high
sources: [languages/gmo/packages/gleam_cli/src/eyg/cli/internal/opt_in.gleam, languages/gmo/packages/gleam_cli/src/eyg/cli/run.gleam, languages/gmo/packages/loam/src/loam/execute.gleam, guides/use/class_dictionaries.md]
supersedes: null
superseded_by: null
---

# class-dictionaries-imports-gaps

Proposal: further investigate class dictionaries as they relate to package
imports, and the other gaps in the functionality. Nothing here is decided.
This page records what is known to be broken or unmeasured, so the work can
be picked up without re-measuring it.

## Why

Class dictionaries are documented for the entry program, but programs
import other modules. Until the pass is understood across imports,
users cannot tell whether a hole in a dependency is a language limit or
a missing flag, and the user guide would overstate what works.

## Known gaps (measured, 2026-12-23)

- **Entry program only.** `opt_in.with_classes` rewrites the one tree the
  command parsed; dependencies are fetched and checked/evaluated afterwards
  and are never elaborated. Measured: an imported helper using a class hole
  fails with `missing reference` under `--classes` and with
  `variable undefined` in the helper without it, while the same helper run
  as the entry selects its instance. Published modules arrive as IR JSON
  from the hub/store, so there is no source to rewrite at all.
- **`run --answer` drops `--classes`.** `run.linked_execute` parses and
  links without calling `with_classes`, so a `--classes` table is silently
  ignored on the linked path.
- **`eyg elaborate` does not run `eyg check`'s import lookup loop**, so a
  program that imports a module is inferred with only the instances the
  table names.
- **Table instances are content ids only** — `@package` names are not
  accepted; a published instance is fetched for its type, not elaborated.

## To investigate

- Should the pass run on relative imports (source available) even though
  published modules cannot be rewritten? What does that mean for a module
  published *with* holes — can a consumer elaborate it, or must the author
  elaborate before publishing?
- Should `linked_execute` compose the class pass with linking, and in what
  order relative to coverage/ascription checks?
- Can a class table travel with a package (declared in source, per the
  `--classes` deprecation proposal) so imports do not need a global flag?
- Does the pass need a lookup loop over imports to select instances defined
  in other modules, and how does that interact with the CID-only table?

## Verification performed

`grep -q 'pub fn with_classes' languages/gmo/packages/gleam_cli/src/eyg/cli/internal/opt_in.gleam && grep -q 'linked_execute' languages/gmo/packages/gleam_cli/src/eyg/cli/run.gleam && grep -q 'fn lookup_relative' languages/gmo/packages/loam/src/loam/execute.gleam && grep -q 'entry program' guides/use/class_dictionaries.md` — exit 0, 2026-12-23. The call sites and the measured entry-only behaviour are as stated.

## Trigger to decide

The first release that documents class dictionaries for end users, or the
first program that needs a hole in an imported module. Until then this page
stays a proposal and the user guide states the entry-only behaviour as fact.
