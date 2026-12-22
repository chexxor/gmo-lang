# Backlog

Deferred items parked from the literate-snippets and browser-embedding work
(`feat/literate-snippets`). Parked, not done. Each entry names its trigger, per
the repo's hard rule: a deferral without a trigger is lost, not parked.

---

## C. Reconcile `guides/cli_effects_reference.md` with the installed CLI on `Search`

`guides/cli_effects_reference.md` documents the `Search` effect in full: one
host action that walks the tree under a root, capped at 32 directories deep,
decided once by the policy under the `read_file` field. But the installed
`eyg` v0.1.0 does not handle `Search` — `perform Search(...)` comes back
`unhandled effect Search` (see `docs/world/traps.md`, 2026-12-14; its `verify`
command is the detector). So the guide describes the intended runtime, not the
one that is installed, and tree-walking code here has to fall back to
`ReadDirectory` walks (which is exactly what the literate package now does).

Deferred because reconciling means deciding which side is wrong — amend the
guide to match the shipped CLI, or ship the CLI's Search handling — and that is
a runtime-and-guide decision, not something to settle mid-way through other
work.

Trigger: a CLI release whose `perform Search` is handled (the `docs/world/traps.md`
verify command then stops matching), or the next edit to the Search section of
`guides/cli_effects_reference.md`.

---

## D. Revisit the snippet parse guarantee

The literate `check` mode validates that every `snip` reference resolves and
that the `.md` is not stale against its `.eyg`, but it does not check that each
snippet parses as EYG on its own. That check was tried and removed: a snippet
meant to be a runnable program must end with an expression, but a `.eyg` file
holding two or more snippets interleaves `let`s and expressions and can never
itself be a valid program. The two requirements are incompatible, so the
convention (each snippet is a complete program) is stated in
`guides/literate_snippets.md` but not enforced by the tool.

Full reasoning in `notes/literate-snippet-parse-check.md` (on
`feat/literate-snippets`).

Trigger (verbatim from that note): a parser change that lets a block end without
an expression, or a runtime where snippets are type-checked at insertion.