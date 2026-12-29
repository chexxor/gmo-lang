---
name: Writing guides
description: The tagging convention that lets the website filter docs by language — frontmatter, per-section callouts, and where each language's docs live.
group: Contributing
order: 910
languages: EYG, GMO
---

# Writing guides

## Why this guide exists

Three languages compile to the EYG-IR — EYG (upstream), GMO (the fork) and
SEQ (the sequent-calculus surface). A reader who has picked one should not
wade through pages about the other two. The website filters guides by the
selected language; this guide is the convention that makes the filtering
possible. Follow it when you add or edit a guide.

## Guide-level: the `languages:` field

Every guide in `guides/` and every document in
`languages/seq/packages/seq_compiler/docs/` carries a `languages:` frontmatter
field, a comma-separated list of the languages the page applies to:

```text
---
name: EYG syntax guide
description: Syntax reference for the EYG text representation.
group: Start here
order: 20
languages: EYG, GMO
---
```

Values are exactly `EYG`, `GMO` or `SEQ`. Use the narrowest true list:

- `EYG, GMO` — the shared upstream/fork surface (most of `guides/`).
- `GMO` — a feature that exists only in the gmo binary (macros, class
  dictionaries).
- `SEQ` — a document that is about SEQ itself. SEQ documents live in
  `languages/seq/packages/seq_compiler/docs/` and are indexed by the website
  from there; do not copy them into `guides/`.
- `EYG, GMO, SEQ` — the shared intermediate representation and its semantics,
  which every language compiling to EYG-IR inherits.

The website drops a guide with a missing or unknown value from the index;
`guide_languages_valid_test` in `languages/gmo/packages/website/test/` fails
the gate and names the file.

## Per-section: language callouts

Inside a guide that spans languages, mark a passage that applies to only
some of them as a blockquote whose first line starts with the language tag:

```markdown
> **GMO** — The `--classes` flag exists only in the gmo binary; upstream
> EYG has no class-table flag.
```

Tags: `**EYG**`, `**GMO**`, `**SEQ**`, or a combination such as
`**EYG + GMO**`. The website wraps such blockquotes and hides them when
the selected language does not match. Ordinary blockquotes without a tag
are left alone. Keep callouts short: they flag *which binary* a passage
belongs to, not replace the prose.

## Where things go

| Content | Home |
| --- | --- |
| Shared EYG/GMO docs | `guides/` |
| SEQ docs | `languages/seq/packages/seq_compiler/docs/` |
| This convention | this guide |

## Checking

`bin/agent/gate.sh website` runs the frontmatter gate and the website's
tests. If a new guide fails the gate, add the `languages:` field — there
is no default.
