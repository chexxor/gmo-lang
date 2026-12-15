# Measurement spike: definition duplicate rate (M5 prerequisite)

The roadmap's "Measure before deciding" question (definition-level
addressing section): **what fraction of a real project's top-level
definitions are duplicates?** The thresholds it sets:

- **<10% cross-package** => M5 is "a compile-cache project wearing a
  storage costume" — ship M5.5 keyed on module CID instead.
- **>=30%** (vendored forks, shared helpers) => the dedup case stands
  alone.

`measure.mjs` answers it for `eyg_packages/` (this repository's own
EYG package library — the one real EYG project in the tree). Result:
**3.8% cross-package — below the 10% threshold.** Numbers and the
verdict: `results.md`.

## Run

```sh
cd packages/gleam_parser && gleam build --target javascript   # gate already does this
node spike/measure-duplicate-rate/measure.mjs                  # from the repository root
```

The harness imports the gate-built JS modules of `gleam_parser` and
`gleam_ir` (no new dependency, no gated-package code). It is
deterministic: two runs produced byte-identical output (diff-checked
2026-12-15).

## What counts as a definition

The parser's own declaration view (`do_gather` in
`packages/gleam_parser/build/dev/javascript/eyg_parser/eyg/parser.mjs`):
the `Let` spine from each file's root. Every spine binding is a
definition; destructure sugar contributes its sub-bindings through the
spine.

Each binding is classified:

- **import alias** — the value tree is built only from `{Reference,
  Select, Apply, Variable whose label is an earlier alias}`. These are
  re-exports (`let list = @standard.list`, `let assert = aok.assert`,
  `let reverse = list_helpers.reverse`): they carry no content, so they
  are excluded from the duplicate rate and counted separately (144 of
  487 in this corpus).
- **vacant** — `extern`/`todo` values: no content, skipped (0 in this
  corpus).
- **content definition** — everything else (lambdas, literals, builtins,
  effect expressions): the units M5's definition blocks would address
  and dedup (343 in this corpus).

## Identity

`sha256` hex of `dag_json.to_block(value)` — the same canonical bytes
the store hashes. Verified two ways:

1. `to_block` of a parsed module equals the real store block
   byte-for-byte (`/tmp/eyg-m175-a/hello.eyg` vs its block
   `baguqeera…`, 32 bytes, 2026-12-15).
2. `to_block` drops span annotations (the store block of a module whose
   parse spans `[0,23]` contains no span field), so hashes are
   position-independent — the `print_line` duplicate matches across two
   files at different offsets.

**Caveat (recorded, not fixed): binder labels hash as-is.** This is a
LOWER bound on duplication: alpha-normalisation (M5's real pipeline,
G2 audit says the IR names binders so normalisation is required) would
merge alpha-equivalent definitions and can only raise the rate. For the
verdict to flip out of the grey zone the normalised rate would need to
reach 10%; nothing in the corpus suggests label-renamed copies at that
scale, but the harness re-runs if M5's normaliser changes the picture.

## Corpus caveat

`eyg_packages/` is small (12 packages, 55 `.eyg` files) and its
dependency graph is thin (`aok` x27, `standard` x21, `http` x1, `json`
x1 — the packages are near self-contained). The roadmap's "top-10
deps" framing assumed a project with external dependencies; this
corpus's cross-package measurement covers the same question internally.
A downstream project's corpus would need its own run — the harness takes
any directory tree of `.eyg` files (change `ROOT`).

## Unexported-helper proxy

A content definition whose label is never mentioned as a `Variable` in
any OTHER file of the same package counts as an unexported helper.
Approximate: label collisions inflate "exported", and destructure-only
imports that never use the name undercount "exported". Result: 85%
(293/343) — most definitions are file-local helpers. This is the
surface definition-level addressing would newly expose.