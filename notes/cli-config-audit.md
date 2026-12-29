---
name: cli-config-audit
description: Inventory of CLI configuration before the config-file layer; decides TOML at ~/.config/eyg/config.toml with no new dependency.
date: 2026-12-21
---

# CLI config audit (2026-12-21, HEAD 07c9d6a7)

## What exists today

- **No config file.** Nothing in `languages/gmo/packages/` or `languages/gmo/packages/`
  reads a config file; `grep -ri "config.toml|EYG_CONFIG"` finds nothing.
  All configuration is environment variables plus per-command flags.
- **Env-only loader:** `languages/gmo/packages/gleam_cli/src/eyg/cli/internal/config.gleam`
  `load()` reads `EYG_ORIGIN` (built-in default `https://eyg.run`) and
  `EYG_ORIGINS` (semicolon-separated, default `[]`), then `os.directories()`
  (`HOME` / `XDG_CONFIG_HOME` / `XDG_CACHE_HOME` / `XDG_DATA_HOME`).
  A non-origin value is a failure, never a silent fallback.
- **Other env reads:** `EYG_ANCHOR_TOKEN` (`eyg/cli/record.gleam`,
  overridable per command with `--token-env`), `EYG_BUILTINS`
  (`eyg/cli/internal/contract.gleam`, ladder: override file, env, then
  `spec/builtins.json`).
- **No TOML parser** in any `gleam.toml`; `gleam_json` is available.
  Adding a TOML dependency would be a `gleam.toml` change requiring the
  operator, so the file layer parses a documented TOML subset itself
  (flat `key = "value"` lines, comments, no sections) and rejects
  anything else loudly.

## Required flags that must stay required

- `eyg cultivar resolve`: `--directory` plus `--fingerprint` or `--key`
  (first-contact trust ceremony, `eyg/cli/resolve.gleam`). Defaulting
  these from a file would pin a stranger silently.
- `eyg trust`: name, pubkey, `--from`; `--force` must never be defaulted.
- `eyg cultivar publish/init`: anchor directory and token (via
  `EYG_ANCHOR_TOKEN` / `--token-env`) stay explicit; token values are
  never written to the config file.

## Decision

TOML at `$EYG_CONFIG`, else `<config_dir>/eyg/config.toml`
(`~/.config/eyg/config.toml` on Linux). Precedence, highest first:
explicit CLI flag (parsed in `args.gleam`, which bypasses `config.load`
entirely) > env var > config file > built-in default. Only safe keys are
persistable through `eyg config`: `origin` and `origins`. A malformed
file is a named error, never a silent fallback to defaults.
