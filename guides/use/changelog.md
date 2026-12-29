---
name: Changelog
description: STUB - the changelog artefact is registered, but no change record exists yet. This page names the gap and the trigger that will fill it; it deliberately has no content.
languages: EYG, GMO
group: Tooling
order: 330
---
# Changelog

**Status: stub.** This page is a registered gap, not a document. It exists so
the artefact is named and its trigger is on the record; it deliberately has no
content, and nothing here should be read as a change record.

**Why this page exists.** EYG ships releases, but there is no human-readable
record of what changed between them: a user upgrading a program cannot ask
what a new version added, changed or broke without reading the source. The
placement map (notes/guides-placement-map.md) found no changelog anywhere in
guides/ - zero mentions.

**What exists today.**

- Upstream releases: [the latest release](https://github.com/CrowdHailer/eyg-lang/releases/latest)
- The language contract is pinned machine-readably in the repository:
  [spec/ir_suite.json](https://github.com/CrowdHailer/eyg-lang/blob/main/spec/ir_suite.json)
  and the evaluation suites under `spec/evaluation/`. They say what the
  language *is*, not what *changed*.

**Trigger.** The first tagged release that carries a user-visible change. From
that cut, the release notes are consolidated here, and this page stops being a
stub. A release with no user-visible change does not trigger it.

**If you need it now.** Read the release notes on the releases page above, or
diff the IR suites between the two versions you care about - they are the only
recorded statement of what the language contract was at each point.