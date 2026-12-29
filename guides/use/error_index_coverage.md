---
name: Error index coverage
description: STUB - what the error-index artefact covers today, what is still missing from it, and the trigger that will complete it. It is a status page, not the index itself.
languages: EYG, GMO
group: Tooling
order: 350
---
# Error index coverage

**Status: stub.** This page records the state of the error-index artefact: it
is partly covered by pages that exist, partly missing. It deliberately does not
pretend the index is complete.

**Why this page exists.** The documentation skeleton names an error index as an
artefact: one place that says, for any diagnostic a tool can emit, what it
means and how to recover. Today that artefact is covered in two pieces, and
neither is the whole:

- [error index](/guides/error-index) (`guides/use/errors.md`) — every error in
  the UAT corpus with its program and message. It is GENERATED from the error
  corpus pins, so it covers exactly the errors the corpus pins, no more.
- [reading error messages](/guides/reading-error-messages) — the message
  families the tools produce (parser, checker, compiler, runtime, host, link),
  each with a runnable example and its recorded output. It teaches the families;
  it is not an entry-per-error index.

**What is missing.** A single entry point that indexes every diagnostic the
toolchain can emit - including the ones the corpus does not pin - and stable
identifiers a diagnostic can be linked to. Compiler output cannot yet point at
a diagnostic page, because the diagnostic has no identity to point at.

**Trigger.** Either of these, whichever comes first:

1. a run report or user question that names a diagnostic no existing page
   covers (the gap register records it, and the first such report fills this
   page's first section);
2. the day the CLI assigns stable diagnostic identifiers - the identifier
   scheme, not the pages, is what makes a complete index buildable.

**If you need it now.** Start from the two pages above: search
[reading error messages](/guides/reading-error-messages) for the message text,
and check whether the [error index](/guides/error-index) already pins the exact
error you hit.