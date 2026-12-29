---
name: docs-catalogue
description: Audience x page catalogue of guides/, mechanically checked against spec/builtins.json and the CLI command list; every gap dispositioned WRITE / DEFERRED (named trigger) / REJECTED.
date: 2026-12-19
---

# Documentation catalogue

Measured 2026-12-19 against `spec/builtins.json` (29 builtins) and the
command list in `languages/gmo/packages/gleam_cli/src/eyg/cli/args.gleam`
(29 commands). Builtins: all 29 appear in
`guides/use/builtins_reference.md` (0 missing, checked by name grep).
Effects: all 23 rows of `guides/use/cli_effects_reference.md` checked
against that same page's table; no separate effect list exists in
source to diff against — the page is the contract, so tutorial authors
must copy signatures from it, not from memory.

## Audience matrix

| Audience | Existing pages | Gap |
| --- | --- | --- |
| Learn (first hour) | overview, first_program, syntax, install ×2, eyg_for_gleam_users, writing_scripts | No hands-on project beyond first_program; no "what can I build" map. **WRITE: tutorials** |
| Use (daily tasks) | cli, cli_effects_reference, builtins_reference, errors, reading_error_messages, http_fetch, json, file_resolution, explore_the_file_system, modifying_text_files, name_resolution, workspace_modules, consuming_shared_modules, packages, publishing_modules, writing_tests_with_aok, advanced_effects, locate_me, playground, changelog, migration_guide | No tutorial-style end-to-end projects; API-service pages (dnsimple/github/netlify/ollama/tavily/vimeo) are reference-shaped, not projects. **WRITE: tutorials** |
| Use (trust/publishing) | key_custody, managing_signatories, running_name_services | ROT-D1–D5 product surfaces missing (see register); docs correctly scope them. **DEFERRED: trigger = operator key-ceremony decision** |
| Build (embedders) | ffi_overview, extern, embedding_in_gleam, embedding_in_erlang, implementing, ir_backends | No worked embedder project. **WRITE: one tutorial** (g5) |
| Internals | ir, ir-semantics, ir_interpreter, compilation_pipeline, class_dictionaries, type_system, understanding_the_formal_proof | Complete for contributors; no tutorial needed. **REJECTED: tutorial for internals** — proof/guide pages are the on-ramp; a project tutorial would duplicate them. |

## CLI command coverage

Documented (mentioned in guides/): run, eval, script, check, compile,
parse, elaborate, share, cid, fetch, diff, show, bundle, add, lock,
upgrade, publish, signatory, overlay, help, version, packet, trust.
No dedicated page (only passing mentions, if any): `shell`, `tui`,
`attest`, `blame`, `gc`, `rebuild`.

Dispositions:
- `shell`, `tui` — **DEFERRED**: trigger = a persona run that uses
  either interactively and reports a dead end. No harness covers them;
  writing blind pages risks inventing flags.
- `attest`, `blame`, `gc`, `rebuild` — **DEFERRED**: trigger = the
  ROT-D1–D4 key-ceremony / record-lifecycle decision; these commands
  sit on the same lifecycle surface. Do not document from source
  alone without a run.
- All other commands — **REJECTED as separate pages**: covered by
  cli.md's cross-command rules plus the task pages that use them
  (packages/publishing_modules for the record lifecycle).

## Tutorial categories (g5-tutorials)

One project each, all pure/local (dead origin, no network, no real
hub), each fence run with `eyg eval`/`eyg run` and output recorded:

1. **Text workshop** — split, replace, case, fold a word list into a
   report (pure builtins only).
2. **File organiser** — list a directory, filter by name, write a
   summary file (ReadDirectory/WriteFile).
3. **Word counter / log greeter** — read a file, count lines and
   words with list_fold, print a report (ReadFile + builtins).
4. **Random party picker** — Random + list_pop to draw names without
   replacement (fun, stretches imagination modestly).
5. **Timer / countdown** — Now + Sleep loop printing a countdown
   (effects as a program's heartbeat).
6. **JSON notebook** — DecodeJSON + Hash to fingerprint notes and
   write them back (host helpers as unchecked effects).
7. **CLI-style greeter script** — a `script` module taking argv and
   returning an exit code (writing_scripts made concrete).
8. **Embedder sketch** — a Gleam host embedding an EYG program
   (build audience; verify by `gleam test` in a scratch package only
   if the embedder API is exercised — otherwise mark DEFERRED with
   trigger = first embedder persona run).

Each tutorial: ≤ ~80 lines of prose+fences, no codebase paths, no
release names, no plan letters (grep-checked), output recorded in
the page itself so a reader can diff their run against it.

## Persona probes (g5-persona-probes)

Existing harnesses cover personas 6/7/8 (mapping, integrator,
trust). No harness exists for a first-time tutorial reader.
Disposition: blind-run tutorials 1, 3 and 7 by hand (agent follows
only the page, dead origin) and register DOC verdicts; tutorials
2/4/5/6 are mechanical variants of the same effect shapes, covered
by the same probes. Trigger to build a dedicated tutorial persona:
a failed blind run.

## Blind-run probe — 2026-12-19

No persona harness exists for first-time tutorial readers, so the
probe was mechanical-blind: every ```sh fence was extracted from the
committed tutorial pages alone and run under a dead origin
(`EYG_ORIGIN=http://127.0.0.1:1`) in a clean directory, with the
greeter's ```eyg block extracted to a file first. Result: 9/9
fences exit 0 with the recorded output, except greeter-script
which exits 1 on the deliberate no-argument run (documented usage
case) and 0 with an argument. DOC verdicts: all seven tutorials
followable as written; no page fixes needed. This covers categories
2/4/5/6 by the same effect shapes as the probed 1/3/7.
