---
name: packet-cooperation-q2-evidence
description: Q2 evidence — the pre-change bundle parser accepts a manifest with release/attachments and silently drops them; fixture and test checked in, verbatim outcome recorded.
date: 2026-12-24
---

# Q2 evidence — old-reader meets new manifest

**Experiment.** A canonical manifest carrying the new
top-level fields `release` and `attachments` (per
proposal §6.1), fed through the real pre-change parse
path: `bundle.parse` in
`languages/gmo/packages/gleam_cli/src/eyg/cli/internal/bundle.gleam`,
the function `eyg add` calls at
`languages/gmo/packages/gleam_cli/src/eyg/cli/add.gleam:56`.

**Mechanism (from code, not inference).** `decode_manifest`
(`bundle.gleam:210`) decodes with `raw_decoder()`
(`bundle.gleam:253-258`), which reads only `spec`,
`roots` and `blocks` via `decode.field`. There is no
unknown-field check, no strict-object wrapper, and no
`release`/`attachments` field. Agreement checking
(`check_container`, `bundle.gleam:359`) compares only
the manifest `blocks` list against the tar's carried
blocks.

**Outcome: accept-and-drop.** The test
`old_reader_accepts_and_drops_unknown_top_level_fields_test`
in `languages/gmo/packages/gleam_cli/test/eyg/cli/bundle_test.gleam`
builds a tar whose manifest is the checked-in fixture
`languages/gmo/packages/gleam_cli/test/fixtures/old_reader_manifest.json`
(placeholders substituted for real computed CIDs), with
the blocks list exactly matching the carried blocks, and
asserts `bundle.parse` returns `Ok` with the stated
spec and roots. No error, no warning, no mention of the
new fields: `release` and `attachments` are silently
discarded. Full `gleam test` in `languages/gmo/packages/`:
563 passed, no failures, exit 0.

**Pre-committed handling applied** (digest-4, Q2): C1's
wording is corrected — the old parser *does* ignore
unknown top-level keys; strictness protects readers built
from this point on, not today's reader. The new parser's
`UnknownManifestField(name)` rejection (proposal §6.1)
is the guard for readers built from this point on. The
fixture is checked in and never regenerated; the test
pins the pre-change behaviour so the new-parser change
is measured against it.

**Gate discharged:** §8 step 3 (`attachments`) may now
proceed, with the new-parser strictness change as its
first item.
