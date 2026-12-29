---
name: plan-gmo-lang-rename
description: Detailed plan for the gmo-lang rename and re-theme
date: 2026-12-21
---

# Plan (C) — rename / re-theme the project to `gmo-lang`

Status: plan only; no (C) work until the goal task list is updated from this plan.
Baseline: `chexxor` at `17574d22` (2026-12-21). Name check (2026-12-21, re-verify
at execution): GitHub org + `chexxor/gmo-lang` 404, npm not found, hex 404.

## Why

The operator wants the project presented as `gmo-lang` with an experimental,
LLM-generated-code framing. The EYG language, Gleam packages and IR are
unchanged; this is a presentation/identity rename, not a language change.
Renaming the *language* (eyg → gmo) is out of scope — the binary, repo and
docs surface present as gmo-lang while the language stays EYG.

## Scope — presentation surface only

### C1. Identity facts

- Canonical repo: `chexxor/gmo-lang` (rename on GitHub; keep a redirect
  from `eyg-lang` — GitHub does this automatically; do not delete the old repo).
- Remote `chexxor` (`git@github.com:chexxor/eyg-lang.git`) is the operator's
  fork: rename there too, or keep the fork name and point it at the renamed
  upstream — decide at execution, record in the commit/STATE. Never force-push.
- Binary name stays `eyg` (renaming the CLI binary breaks `install.sh`
  asset names `eyg-<os>-<arch>` and every guide; the *project* is gmo-lang,
  the *tool* is still `eyg`). State this explicitly in README so it reads as
  a decision, not an oversight.

### C2. README + docs surface (the framing)

- `README.md`: title/intro presented as **gmo-lang** — an experimental
  language-and-tools project whose code is substantially LLM-generated,
  with the human role stated plainly (direction, review, gates). Keep the
  "Eat Your Greens" philosophy section (it is EYG's identity) under a
  gmo-lang heading. Install snippet unchanged in form (`eyg.run/install`),
  plus a note that the project is now gmo-lang.
- `install.sh`: `REPO="CrowdHailer/eyg-lang"` → `chexxor/gmo-lang`
  (after the GitHub rename lands; keep a fallback comment only if the
  redirect is relied on — verify with a dry run).
- `languages/gmo/packages/website/src/website/routes/home/*`, `news/archive.gleam`,
  `roadmap.gleam`: `eyg-lang` URLs → `gmo-lang`; home page gets the
  experimental/LLM-generated framing. `languages/gmo/packages/` tests
  (`guides_test.gleam`) must pass; website gate needs `npm ci` first
  (trap in `docs/world/traps.md`).
- `guides/learn/install_from_source.md`, `guides/use/cli.md`,
  `languages/gmo/packages/gleam_cli/README.md`: only where they name the repository
  (clone URLs, `gh repo` commands); command names (`eyg run` …) untouched.
- `docs/world/**`: entity/decision pages that cite `eyg-lang` as the
  repository name get a one-line rename note + regenerated `00-map`;
  do not rewrite history/ADRs (they are records of decisions made then).
  Re-run `world_verify --all`; FAIL set must not grow beyond the 22
  pre-existing.

### C3. Explicitly NOT renamed

- Language name EYG, IR, `spec/`, `languages/gmo/packages/gleam_*` package names,
  `eyg_packages/` directory, CLI binary `eyg`, `eyg.run` domain, effect
  names, Gleam module prefixes (`eyg/...`). Renaming any of these is a
  separate, larger project and would invalidate the formal Lean mirror's
  citations and every snapshot. If a future task wants the language
  renamed, it starts from this plan's C1 decision record.

### C4. Verification of name availability (at execution)

Re-check before any rename: GitHub `chexxor/gmo-lang` and
`chexxor/gmo-lang` unclaimed, npm `gmo-lang` not found, hex `gmo`/`gmo_lang`
404. Record date + commands in the commit message. If claimed in the
meantime, stop and ask the operator — do not pick a fallback name unilaterally.

## Files touched (expected)

`README.md`, `install.sh`, `languages/gmo/packages/website/src/website/routes/{home/*,news/archive.gleam,roadmap.gleam}`,
`guides/learn/install_from_source.md`, `guides/use/cli.md`,
`languages/gmo/packages/gleam_cli/README.md`, `docs/world/00-map.md` (regenerated),
`.ai-work/plan-pantry-and-rename/STATE.md` (new). ~70 files mention
`eyg-lang` (grep 2026-12-21) — only the presentation subset above changes;
the rest are historical records (news archive entries, ADRs, notes).

## Gates (definition of done)

`bin/agent/gate.sh gleam_parser gleam_ir loam gleam_cli gleam_compiler` PASS,
`bin/agent/audit.sh` exit 0, `eyg script entry.eyg` 0 failed,
`node examples/todomvc/smoke.mjs` → `smoke ok`,
`grep -rn 'gmo-lang' README.md install.sh languages/gmo/packages/website/src` shows the new
identity; `git grep -n 'CrowdHailer/eyg-lang' -- README.md install.sh
languages/gmo/packages/website/src` shows zero hits. Website suite passes (with `npm ci`).

## Risks

- GitHub rename breaks clones/redirects: GitHub redirects old URLs, but
  `install.sh` downloads a release asset by tag — verify the renamed repo
  serves the asset before flipping `REPO`.
- Half-renamed docs read as broken: land C2 as one commit; do not split
  README from website.
- `docs/world` verify commands that hardcode `eyg-lang` paths (e.g. skill
  paths `../eyg-lang-skill`) are local-machine facts, not repo
  identity — leave them; they are already in the 22 pre-existing FAILs.
- The LLM-generated framing must be accurate, not marketing: phrase as
  "substantially LLM-generated, human-directed and gate-verified" and keep
  the gate/audit evidence as the trust story.

## Rejected alternatives

- Renaming the language/binary to `gmo`: breaks CLI, IR suite, formal mirror
  citations, install assets — a language rename, not a re-theme.
- Renaming `eyg_packages/` / Gleam packages: same cost, no user-visible gain.
- Deleting the old repo: loses history and breaks inbound links; use redirect.
