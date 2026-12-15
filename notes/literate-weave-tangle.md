---
name: literate-weave-tangle
description: Why the browser-embedding guide is a .lit literate program - design decisions, rejected alternatives, history, and how to maintain it.
date: 2026-12-14
---

# The literate weave/tangle paradigm

`guides/embedding_in_browser.lit` is the single source of truth for the
browser-embedding guide: markdown prose and named EYG chunks interleaved in one
file. Tangle extracts the runnable `guides/embedding_in_browser.eyg`; weave
renders the readable `guides/embedding_in_browser.md`. The guide explains its
own format in its "This page is a literate program" section; this note is the
contributor-facing record of why, and of what was rejected. Not published: the
website reads `guides/*.md` only.

## Design decisions

- **Derive, do not pair.** The predecessor on feat/literate-snippets maintained
  `.md`/`.eyg` snippet pairs by hand - two files, one truth, drift guaranteed.
  Here both outputs are derived from the `.lit` and checked for sync by the suite.
- **noweb-shaped, not WEB.** Linear text: a chunk runs from `<<name>>=` to a
  lone `@`; a whole-line `<<name>>` inside a chunk is a use reference (spliced
  at tangle, left visible at weave). No macros.
- **Whole-line use references only.** Inline expansion was rejected: parser
  complexity for no guide need.
- **Chunk bodies may not contain fence lines**, which is what lets weave fence
  them safely. Tangle drops prose outside chunks entirely.
- **Why not Literate Haskell (executable as-is, Bird tracks):** the prose must
  be real markdown - the website consumes `guides/*.md` directly; the guide is
  two-language (native JS host, EYG rules); and the runnable artifact is
  compiled to JS anyway, so executable-as-is buys nothing here. The cost
  accepted: two derivations and a drift risk, paid down to a test.
- **Derived files are committed, not generated on the fly:** the website reads
  the `.md` from the tree, `index.html` loads `rules.js` without a toolchain,
  and a committed derivation is a pin the sync test can prove. Alternative
  (gitignore + build in CI) was considered and deferred - revisit if the repo
  policy moves to source-only.
- **`walk_pairs` skips `.lit`-owned pairs** so the snippet tool never
  double-owns a `.lit` sibling.

## History

Ported from feat/literate-snippets (the game and the tree-wide walker), which
stays untouched. Branch `feat/literate-weave-tangle`, worktree
`/home/chexxor/Git/eyg-literate-weave`, base `0cffdde1` off chexxor:
94121155 port -> f1841af4 tooling -> 1a68b110 guide -> e54133d1 sync tests ->
7ac76f75 absolute links. As of 2026-12-14: audited, unmerged, unpushed.

## Maintaining it

- Edit only the `.lit`, then rebuild:
  `eyg script eyg_packages/literate/cli.eyg build guides/<name>.lit`
  (`tangle`/`weave`/`check` individually; a directory argument walks both kinds).
- The suite catches drift with no hand-maintained list: "every .lit file in the
  repository is in sync" walks tree-wide. Mutation-proven: prose desync, chunk
  desync, and a broken `<<ref>>` each exit 1; restore exits 0.
- `examples/embedding_in_browser/rules.js` is pinned by byte-identical compile
  (`eyg compile guides/embedding_in_browser.eyg`); `node smoke.mjs` drives it.
- Links inside a woven guide must be absolute github.com blob URLs - the
  website's guide_links_resolve_test bans relative links in `guides/*.md`.
- Known toolchain quirk: `eyg check` rejects a match returning a mixed
  `Ok({})`/`Ok({changed})` union ("missing row 'changed'") while script/eval
  accept it; `cli.eyg` reports per-arm to stay valid under both.

## Parked

- No contributor subsite on the docs site: a public site is visible to everyone,
  which defeats contributors-only, and website changes land unverified on hosts
  without escript. Revisit trigger: a request for public internals docs, or a
  contributor-facing toolchain.
- Converting other guides to `.lit`: not done; a candidate only where prose and
  code genuinely interleave.