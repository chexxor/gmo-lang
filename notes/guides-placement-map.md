---
name: guides-placement-map
description: The artefact assignment for every guides/ file - book, cookbook, reference, explanation or spec - with the evidence for each assignment, the tier-agreement check, and the thin/absent artefacts the placement exposes. Classification map for the Phase 2 skeleton work; tiers (notes/guides-tier-classification.md) answer who may read, artefacts answer what a page is for.
date: 2026-12-18
---

# Guides placement map (Phase 2, artefacts)

Every `guides/*.md` file is assigned exactly one artefact below. Tiers answer
*who may read a page* (notes/guides-tier-classification.md); artefacts answer
*what a page is for*. The two axes are independent: a tier holds any artefact
mix, and an artefact can appear in several tiers.

## The five artefacts

- **book** — a continuous text meant to be read through; a chapter of a larger
  argument, not a lookup.
- **cookbook** — goal-oriented recipes: "how to do X", with steps and worked
  examples. The reader arrives with a goal and leaves having done it.
- **reference** — lookup material: systematic, exhaustive, consulted entry by
  entry (a taxonomy, a surface, an index). Not read through.
- **explanation** — discursive: what something is, why it is this way, how it
  works, what is decided and what is not. No procedure to follow.
- **spec** — normative: the contract an implementation must satisfy; states
  what must hold, not how to achieve it.

Decision procedure, in order: (1) a page's own self-declaration ("This page is
a reference / a how-to") wins; (2) otherwise goal-oriented procedure with
worked examples is cookbook; (3) enumeration, taxonomy or index for lookup is
reference; (4) mechanism, design, process or status is explanation; (5) a
contract of guarantees is spec; (6) a continuous through-read is book. Mixed
pages take their primary artefact and carry a note.

## learn/ (7)

| file | artefact | evidence |
| --- | --- | --- |
| overview.md | explanation | "What EYG is, why it is effects-only, who it is for, and where to read next" — the conceptual entry point and roadmap |
| first_program.md | cookbook | "Install EYG and write your first program in five minutes" — a goal with steps |
| syntax.md | reference | self-declares: "This page is a reference: it describes the text representation precisely, construct by construct" |
| writing_scripts.md | cookbook | "Write scripts to run on your computer" — procedure |
| eyg_for_gleam_users.md | explanation | "What is different when you already know Gleam" — conceptual bridge |
| install_prebuilt.md | cookbook | "How to install the eyg CLI from a prebuilt binary" — procedure |
| install_from_source.md | cookbook | "How to compile and install the eyg CLI from source" — procedure |

## use/ (29)

| file | artefact | evidence |
| --- | --- | --- |
| advanced_effects.md | cookbook | handler *patterns* with the four worked examples in advanced_effects/ — recipes for state and friends |
| builtins_reference.md | reference | "Reference of every builtin function defined" — the lookup table |
| cli.md | reference | the CLI surface: "what each stream carries, and the machine-readable diagnostic form"; headings enumerate the rules and the machine form, not a procedure |
| cli_effects_reference.md | reference | "Reference for effects implemented by the eyg CLI" |
| comparing_package_systems.md | explanation | "a terminology table, what each system does that EYG deliberately does not, where the comparison breaks" — conceptual comparison |
| consuming_shared_modules.md | cookbook | "How to reference, inspect, and trust a published EYG module... and how to send a fix back" — consumer workflow |
| publishing_modules.md | cookbook | "How an EYG module is made, published, and maintained" — publisher workflow |
| packages.md | cookbook | headings are `eyg cid`/`bundle`/`add`/`lock`/`fetch`/`resolve` walkthroughs; the origins section is explanation baggage |
| workspace_modules.md | cookbook | "Reference unpublished modules by relative path while developing" — workflow |
| errors.md | reference | "Every corpus error with its program and message" — GENERATED from the error corpus pins; an index, not a read |
| reading_error_messages.md | reference | the per-family index (parse/check/compile/run/host/link failures) is the bulk; "How to read a message" is method baggage |
| key_custody.md | explanation | "The human process around the signing keys... who holds them, what happens on departure, compromise at 3am" — process and decisions; carries a runbook section |
| managing_signatories.md | cookbook | "Create, inspect, protect, and use signatories with the EYG CLI" — procedure |
| name_resolution.md | explanation | the model: "the vocabulary..., the three name tiers, the directory ladder, the trust rules, and the fediverse lineage" |
| running_name_services.md | cookbook | "The services EYG name resolution requires and how to run them" — operator procedure |
| json.md | cookbook | "Encode, decode and parse JSON strings with EYG" |
| http_fetch.md | cookbook | "Create and dispatch HTTP requests" |
| file_resolution.md | explanation | "How EYG resolves imports and filesystem paths in CLI programs" — mechanism, nothing to run |
| explore_the_file_system.md | cookbook | "How to list directory contents, find files and read file contents" |
| locate_me.md | cookbook | "When a user makes a location specific query..." — recipe |
| modifying_text_files.md | cookbook | "How to write, append to, and patch file contents" |
| dnsimple.md | cookbook | "Call the DNSimple API from EYG programs..." — integration recipe |
| github.md | cookbook | "Call the GitHub API from EYG programs..." |
| netlify.md | cookbook | "Call the Netlify API from EYG scripts using Fetch" |
| ollama.md | cookbook | "Talk to a locally running Ollama instance from EYG scripts" |
| tavily.md | cookbook | "Run web searches from EYG scripts against the Tavily API" |
| vimeo.md | cookbook | "Call the Vimeo API from EYG programs..." |
| pi_codemode_agent.md | cookbook | "Run a pi agent whose only coding tool is EYG..." — setup recipe |
| writing_tests_with_aok.md | cookbook | "Write typed EYG tests with assertions and ordered computer-effect expectations" |

## build/ (6)

| file | artefact | evidence |
| --- | --- | --- |
| embedding_in_erlang.md | cookbook | self-declares: "Step by step guide to using EYG types, effects and packages from erlang" |
| embedding_in_gleam.md | cookbook | "How to use EYG as an embedded scripting language in Gleam" — procedure |
| extern.md | explanation | mechanism and boundaries: "A module that names its dependencies", "Linking: coverage, ascriptions, fill", "What externs are not", "Status" |
| ffi_overview.md | explanation | "One page explaining how an EYG program touches the outside world, what is decided and what is still a plan" |
| ir_backends.md | spec | "what the IR guarantees, what a backend must supply, and what may change without breaking published programs" — the contract a backend satisfies |
| implementing.md | cookbook | self-declares: "This page is a how-to: it guides you through building a new implementation" |

## internals/ (7)

| file | artefact | evidence |
| --- | --- | --- |
| compilation_pipeline.md | explanation | "The stages an EYG program passes through, which package owns each stage, and where to look" — the map, read not run |
| ir.md | explanation | "What the IR is, why there is no surface syntax, and how text becomes IR" — conceptual |
| ir-semantics.md | reference | self-declares: "This page is a reference: it describes the language's evaluation rules"; carries the shared guarantees (spec-adjacent — the executable form is spec/ir_suite.json) |
| ir_interpreter.md | explanation | "The CEK machine... its registers, its step function, how builtins and effects work, and where to change it" |
| type_system.md | reference | "The type taxonomy, inference, type variables, mismatch semantics and effect typing" — self-declared reference |
| class_dictionaries.md | explanation | "How the modula class-dictionary elaboration works... What the CLI can and cannot do with it today" |
| understanding_the_formal_proof.md | book | 1837 lines: "Where to start reading the machine-checked class-dictionary proof — the layer map,... and exactly where the proof stops. Written for an EYG developer who has never written a tactic" — a through-read |

## Counts

49 files: cookbook 27, explanation 12, reference 8, spec 1, book 1.

## Tier agreement

No assignment contradicts its tier:

- the single **spec** (ir_backends) sits in build/, the tier of toolchain
  extenders — the contract belongs with its audience;
- the single **book** (understanding_the_formal_proof) sits in internals/,
  the tier of language-changers — the through-read belongs there too;
- **reference** pages appear in learn/ (syntax) and use/ (errors,
  reading_error_messages, cli, the two references) — lookups inside reading
  tiers are deliberate: syntax is the first full read, the error pages are
  what a wielder consults mid-task. The classification note argued exactly
  this for syntax.
- **cookbook** dominates use/ (20 of 29) — the tier is defined as
  goal-oriented work, so this is the agreement, not an accident.

## Stubs (added after the initial map, same phase)

Four stub files register absent artefacts under use/ (orders 330-360). Each
carries a named trigger in its body and states its status on the page; none
pretends to be complete. Artefact classes are the intended ones, confirmed
when a stub fills.

| file | artefact | status |
| --- | --- | --- |
| use/changelog.md | reference | STUB - trigger: the first tagged release carrying a user-visible change |
| use/migration_guide.md | cookbook | STUB - trigger: the first release that breaks a published program's contract |
| use/error_index_coverage.md | reference | STUB - status page for the partly-covered error index (errors.md is corpus-only); trigger: first uncovered-diagnostic report, or stable diagnostic identifiers |
| use/playground.md | explanation | STUB - trigger: the day the web playground ships; tree marker: languages/gmo/packages/website/src/website/routes/documentation/view.gleam:345 |

The counts above (49 files) predate the stubs; guides/ now holds 53 `.md`
files plus PURPOSE and the advanced_effects/ example dir.

## What the placement exposes (feeds p2-stubs and the gap register)

- **Absent**: changelog (no guide, no file mentioning one in guides/),
  migration guide ("migration" appears only incidentally in three guides),
  playground note (zero mentions in guides/). Stub targets.
- **Partial**: the error index. use/errors.md is GENERATED from the error
  corpus pins — it indexes *corpus* errors, not the whole diagnostic surface;
  the family index lives in reading_error_messages.md. Whether the "error
  index" artefact is complete is a stub-time decision, recorded there.
- **Thin**: spec (1 page — the executable contract spec/ir_suite.json lives
  outside guides/), book (1 page), reference is spread across tiers by design.
- **Mixed pages** (primary assigned, secondary noted): packages.md (cookbook
  with an explanation opening), reading_error_messages.md (reference with a
  method section), key_custody.md (explanation with a runbook section).