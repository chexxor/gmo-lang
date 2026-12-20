---
name: guides-tier-classification
description: The learn/use/build/internals tier assignment for every guides/ file, with the reasoning for the contested cases. Classification table for the Phase 1 access-grouping work; the frontmatter `group:` fields stay as topic groups — tiers are the access layer.
date: 2026-12-18
---

# Guides tier classification (Phase 1, access grouping)

Every `guides/*.md` file appears exactly once below. Tiers answer one question:
**who may read this without gaining an unfair or unwanted advantage?**

- **learn/** — progressive onboarding from zero. Who: a first-time user (P1).
- **use/** — goal-oriented how-tos, references, integrations for developers
  wielding EYG as a tool. Who: the Wielder; Trust Architect reads a named subset.
- **build/** — EYG as a component, or the toolchain extended: embedding, FFI,
  backends. Who: the Integrator run; an advanced Wielder.
- **internals/** — implementation-revealing: how EYG works inside. Who: the
  Formalist; people changing the language. Not for personas testing the
  guides-as-user-documentation.

**The build-vs-internals line:** a doc describing the *interface for extending*
(what a backend must supply, how a host calls EYG, how foreign code is bound)
is build/; a doc describing *how EYG works inside* (the pipeline, the IR, the
interpreter, the type system, the elaboration pass, the formal mirror) is
internals/. Both are off-limits to the guides-only personas.

## learn/ (7)

| file | why |
| --- | --- |
| overview.md | "what EYG is... where to read next" — the entry point |
| first_program.md | first contact |
| syntax.md | frontmatter groups it "Start here"; the first full read of the language |
| writing_scripts.md | "Start here" — writing and running a script |
| eyg_for_gleam_users.md | "Start here" — onboarding bridge for experienced users |
| install_prebuilt.md | "Start here" — installation is onboarding, whatever the audience's prior |
| install_from_source.md | "Start here" — same; the goal is installing the tool, not extending it |

## use/ (29 files + the advanced_effects/ example dir)

| file | why |
| --- | --- |
| advanced_effects.md (+ advanced_effects/) | handler *patterns* for users implementing state; the semantics paragraph motivates the pattern, it does not disclose implementation |
| builtins_reference.md | the reference; S5-lookups read it alone, successfully |
| cli.md | CLI surface |
| cli_effects_reference.md | effects the CLI implements — the Trust Architect surface includes it; it is a user-facing reference |
| comparing_package_systems.md | terminology bridge (npm/PyPI/Cargo) supporting the package workflows |
| consuming_shared_modules.md | consumer workflow |
| publishing_modules.md | publisher workflow |
| packages.md | package system overview for users |
| workspace_modules.md | module workflow |
| errors.md | the error index — every diagnostic with its program and message; a stable page compiler output can link to (a reference, user-facing) |
| reading_error_messages.md | how to read a diagnostic — user-facing recovery |
| key_custody.md, managing_signatories.md, name_resolution.md, running_name_services.md | the trust workflows; Trust Architect's surface |
| json.md, http_fetch.md, file_resolution.md, explore_the_file_system.md, locate_me.md, modifying_text_files.md | effect how-tos |
| dnsimple.md, github.md, netlify.md, ollama.md, tavily.md, vimeo.md, pi_codemode_agent.md | integrations |
| writing_tests_with_aok.md | how to test |

## build/ (6)

| file | why |
| --- | --- |
| embedding_in_erlang.md, embedding_in_gleam.md | EYG as a component inside a host |
| extern.md, ffi_overview.md | the foreign boundary — the extension surface; per the goal contract these are implementation-revealing and belong here or in internals/; the interface-for-extending reading puts them here |
| ir_backends.md | "what the IR guarantees, what a backend must supply" — the interface a backend implementer needs, not how EYG itself is built |
| implementing.md | "build an alternative runtime or compiler against the IR and its conformance suites" — same shape as ir_backends; toolchain extenders, not language-understanders |

## internals/ (7)

| file | why |
| --- | --- |
| compilation_pipeline.md | how a program reaches a result, end to end |
| ir.md, ir-semantics.md, ir_interpreter.md | the IR, its evaluation semantics, the reference CEK machine |
| type_system.md | the type system's design |
| class_dictionaries.md | the elaboration pass |
| understanding_the_formal_proof.md | the Lean mirror and its proof structure |

## Not tiered

- **PURPOSE** — stays at `guides/` root: it is the directory's purpose note,
  not a guide; it moves with the directory, never into a tier.
- **advanced_effects/** — the four `.eyg` handler examples travel with
  `advanced_effects.md` into use/ (they are its worked examples).

## Counts

49 `.md` files: learn 7, use 29, build 6, internals 7. Plus PURPOSE (root)
and the advanced_effects/ example dir (with use/).

## Trade-off recorded

The frontmatter `group:` fields (Start here, Effects, Tooling, Language,
Integrations, Embedding, Semantics) stay as they are: they are *topic* groups
and the website may consume them later; tiers are the *access* layer. Two
files keep their topic group but change tier — `extern.md` (Language →
build/) and `implementing.md` (Semantics → build/) — which is exactly why the
topic and access axes must not be conflated.