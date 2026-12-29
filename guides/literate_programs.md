---
name: Literate programs
description: How EYG's literate guides work - one .lit file interleaving prose and code, woven into a readable .md and tangled into runnable EYG - and how to maintain them.
languages: EYG, GMO
group: Contributing
order: 900
---

# Literate programs

Some guides in this repository are **literate programs**: a single `.lit`
file that interleaves markdown prose with named EYG code chunks, in the
spirit of Knuth's WEB and noweb. The file is the single source of truth,
and two outputs derive from it:

- **Tangle** extracts the chunks into runnable EYG (`foo.eyg`).
- **Weave** renders the readable document (`foo.md`) - the page you are
  reading is itself one of these derivations.

[`guides/embedding_in_browser.lit`](https://github.com/CrowdHailer/eyg-lang/blob/main/guides/embedding_in_browser.lit)
is the worked example, and explains its own format in a section of its own.
This page is the contributor's record: why the format is what it is, what
was rejected, and how to keep a literate program from drifting.

## The format

A chunk runs from a line `<<name>>=` to a line that is exactly `@`. A
whole-line `<<name>>` inside a chunk is a *use reference*: tangle splices
the named chunk in, weave leaves it visible. Everything else is prose.
Chunk bodies may not contain fence lines - that is what lets weave fence
them safely - and tangle drops prose outside chunks entirely. Use
references are whole-line only: inline expansion was rejected as parser
complexity with no guide need.

## Why this design

- **Derive, do not pair.** The earlier paradigm
  ([literate snippets](/guides/literate-snippets)) kept a `.md` guide and
  a `.eyg` file side by side and inserted examples at build time - two
  files, one truth, drift guaranteed by hand. A literate program derives
  both outputs from one source, and the suite checks them.
- **Why not Literate Haskell.** LH puts prose in comments and the file is
  executable as-is. That does not fit here: the prose must be real
  markdown (the website reads `guides/*.md` directly), the guide is
  two-language (a native JavaScript host, EYG rules), and the runnable
  artifact is compiled to JavaScript anyway, so executable-as-is buys
  nothing. The cost accepted: two derivations and a drift risk, paid down
  to a test.
- **Why commit the derived files.** The website reads the `.md` from the
  tree, the browser example loads `rules.js` without a toolchain, and a
  committed derivation is a pin the sync test can prove. The alternative
  (gitignore and build in CI) was considered and deferred.

## History

The paradigm was ported from the `feat/literate-snippets` branch (the game
and the tree-wide walker) and lives on `feat/literate-weave-tangle`
(2026-12): 94121155 port, f1841af4 tangle/weave tooling, 1a68b110 the
first literate guide, e54133d1 sync tests, 7ac76f75 absolute links.
Converting other guides is an open question - worth it only where prose
and code genuinely interleave.

## Maintaining

- Edit only the `.lit`, then rebuild:
  `eyg script eyg_packages/literate/cli.eyg build guides/<name>.lit`
  (`tangle`/`weave`/`check` individually; a directory argument walks both
  kinds).
- The suite catches drift with no hand-maintained list: "every .lit file
  in the repository is in sync" walks tree-wide. Mutation-proven: prose
  desync, chunk desync and a broken `<<ref>>` each exit 1; restoring
  exits 0.
- `examples/embedding_in_browser/rules.js` is pinned by a byte-identical
  compile; `node smoke.mjs` drives it.
- Links inside a woven guide must be absolute - a site-internal
  `/guides/<slug>` or a github.com blob URL. The website's
  `guide_links_resolve_test` rejects relative links in `guides/*.md`.