---
name: documentation-site
description: Design plan for the new /docs/ documentation home page, the /documentation/ language switcher, and the migration off Documentation + Guides
date: 2026-12-29
---

# Documentation site plan

Status: plan only. Implementation is follow-up goals; this note is the
contract they build against. Decisions confirmed 2026-12-29:
new route `/docs/` with `/documentation/` and `/guides/` kept live
until cutover; pins in `localStorage`; pinned list at the top of the
left sidebar, no tabs.

## Current state (measured, not recalled)

- `/documentation/` is a Lustre SPA (`languages/gmo/packages/website/src/website/routes/documentation.gleam` + `documentation/{state,view,examples}.gleam`). It runs the EYG interpreter client-side over interactive examples from EYG packages. It has no language concept: every example is EYG.
- `/guides/` is server-rendered static pages (`routes/guides.gleam`). Guides come from `guides/` and `languages/seq/packages/seq_compiler/docs`, each with `name`, `description`, `group`, `order`, `languages:` (EYG/GMO/SEQ) frontmatter. Index order is `index_groups()`: curated groups "Start here, Language, Effects, Tooling, Embedding, Integrations, Contributing", then any other `group:` values in first-appearance order. A client-side script filters cards and per-section callouts by `data-languages`.
- Both routes share `components.header()` (sticky `top-0 z-20`) and `components.footer()`.
- Nav today: Documentation, Guides, Roadmap, News.

## 1. New home page: `/docs/`

One page that answers "what is this ecosystem, which language am I in,
and where do I go?" before any doc is opened.

Structure, top to bottom:

1. **Ecosystem intro.** EYG-IR is the stable interface (ADR-001); EYG is
   the base language, GMO adds macros and class dictionaries, SEQ is the
   staged compiler front end. Three short blocks, one per language, each
   linking to that language's Start-here guides and to `/documentation/`
   in its language (see §4).
2. **Category navigation.** Reuse `index_groups()` groups verbatim —
   Start here, Language, Effects, Tooling, Embedding, Integrations,
   Contributing, plus extras — rendered as cards or sections listing
   every guide in the category, filtered by the same `languages:`
   frontmatter. No new taxonomy: the corpus already carries it.
3. The home page itself carries no interactive examples; those stay on
   `/documentation/`.

## 2. Single sidebar

Every `/docs/` page (home and each guide) renders one left sidebar:

```
Pinned            ← §3, localStorage-backed, first
Start here        → guides in order:
  EYG overview
  Getting started with seq
Language
  ...
```

- Hierarchical: category heading, then its guides in `order:`
  frontmatter order. Active guide highlighted.
- The sidebar is the navigation: moving between any two docs is one
  click, never a return to the root. The home page's category cards
  link into the same tree.
- Sidebar markup is generated from `index_groups()` so it can never
  drift from the corpus. It replaces `language_selector`'s role as the
  only language affordance on guides pages (see §5).

## 3. Pin affordance

- A pin/unpin control on every doc page (header of the article, not the
  sidebar, so it is findable on mobile too).
- Pinned guides appear in a "Pinned" section at the **top** of the
  left sidebar, in the order pinned. Unpin removes from the list.
- Storage: `localStorage`, key `eyg.docs.pinned`, JSON array of guide
  slugs. Per browser, survives reloads, no backend, no account.
- No tabs. The pinned section is just the first sidebar section; if the
  list is empty, the section is hidden entirely.
- Slug lookup is against the current corpus; a pinned slug whose guide
  was renamed or removed is silently dropped on render.

## 4. Language switcher on `/documentation/`

Goal: GMO and SEQ appear on the same level as EYG, instead of EYG only.

- A language selector at the top of the documentation SPA, EYG / GMO /
  SEQ, on the same visual level as the example list. Selecting a language
  swaps the example tree; the URL carries it (`/documentation/<lang>/...`)
  so a link lands in the right language.
- EYG tree: existing `documentation/examples.gleam`, unchanged.
- GMO tree: examples sourced from `languages/gmo/packages/*/docs` and
  `languages/gmo/packages/*/examples` (the pristine upstream tree
  stays byte-identical; GMO-specific material lives in the gmo peer).
- SEQ tree: from `languages/seq/packages/seq_compiler/docs`, rendered
  through the same view machinery where the example shape fits; SEQ
  programs that do not run in the browser interpreter link out to the
  relevant guide instead of pretending to run.
- State changes are confined to `documentation/{state,view,examples}.gleam`
  plus a new per-language example module. No IR, builtin, effect, or
  `spec/` changes: the interpreter already executes the shared IR.

## 5. What happens to the language filter on guides pages

The sticky language selector on `/guides/` is a stopgap for the
absence of a sidebar. Once `/docs/` ships, guides pages move under it
and the sidebar replaces the filter. Until then the filter stays
sticky at `top: 0`.

Decision (2026-12-29, superseding the earlier docking approach): the
site header is **not sticky** — it scrolls away like ordinary page
content. An earlier fix docked the language nav under the header by
measuring its height on scroll; that was rejected in favour of
removing the header's `sticky top-0`, which makes the two bars never
compete for the top edge and deletes the docking script entirely.
The language nav keeps its own stickiness because that is its whole
purpose on long guides.

## 6. Migration path

1. Build `/docs/` home + sidebar alongside; nav unchanged.
2. Move guide rendering under `/docs/`; `/guides/*` keeps working by
   redirect to the matching `/docs/` page (or serves the same content
   until parity is proven by a probe).
3. Cutover: nav becomes Docs, Roadmap, News. `/documentation/` remains
   as the interactive playground, now language-aware (§4).
4. Retire `/guides/` only after a fresh-build probe shows every guide
   reachable from `/docs/` with no pageerrors.
5. Update `llms.txt` and `guides/use/writing_guides.md` (new guide
   authors get the sidebar, not the filter, as the model).

## 7. Follow-up milestones (separate goals)

- M1 — `/docs/` shell: home page intro + sidebar generated from
  `index_groups()`, no pins yet.
- M2 — Guides rendered under `/docs/` with redirects from `/guides/*`;
  language filter removed from guide pages.
- M3 — Pin affordance: article pin control + localStorage-backed
  sidebar section.
- M4 — `/documentation/` language switcher: EYG/GMO/SEQ trees.
- M5 — Nav cutover and `/guides/` retirement, `llms.txt` updated.
- M6 — Polish: active-state styling, mobile sidebar, accessibility pass.

## Rejected

- **Tabs (Pinned / Browse).** More chrome for a shortlist that fits
  above the tree; the operator preferred the list.
- **URL-param pins.** Shareable, but a reference shortlist is personal
  state; localStorage keeps links clean.
- **Inventing a new category taxonomy.** `index_groups()` already
  encodes the corpus's grouping; duplicating it guarantees drift.
- **Inlining the EO-style embed approach for docs.** Unrelated; the
  docs site uses no third-party embeds.
