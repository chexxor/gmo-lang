---
name: Migration guide
description: STUB - the migration-guide artefact is registered, but no migration document exists yet. This page names the gap and the trigger that will fill it; it deliberately has no content.
languages: EYG, GMO
group: Tooling
order: 340
---
# Migration guide

**Status: stub.** This page is a registered gap, not a document. It exists so
the artefact is named and its trigger is on the record; it deliberately has no
content.

**Why this page exists.** When a new EYG version changes the language contract,
the IR or a diagnostic, there is no document that tells an upgrader what broke
in their published programs and what to change. The word "migration" appears in
guides/ only incidentally - in [publishing and maintaining modules](/guides/publishing-and-maintaining-modules),
[name resolution](/guides/name-resolution) and
[writing a backend for the EYG IR](/guides/writing-a-backend-for-the-eyg-ir) -
never as a subject.

**What exists today.** Nothing. The nearest coverage:

- the [changelog](/guides/changelog) stub names the same gap from the other
  side; when it fills, its entries are the raw material for migration sections;
- the IR suites pin the contract per version, so a diff between two suites is
  an exact - but machine-only - statement of what changed.

**Trigger.** The first release that breaks a published program's contract - a
diagnostic change, an IR change, or a builtin signature change. That release's
notes seed the first migration section, and this page stops being a stub.

**If you need it now.** Pin the version your programs were written against
(the [lockfile](/guides/using-modules-other-people-published) records what a
resolution meant), and treat any contract change as discovered by running the
[conformance suites](/guides/implementing-eyg) against the new version.