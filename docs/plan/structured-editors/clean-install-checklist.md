# Clean-install checklist — the UAT install protocol, executable

Materialization of `quality.md` §4.2. A UAT pass runs on a **clean install**,
never a warm tree: the protocol exists because findings #2/#3 were
install-state failures — the code was right, the installed artefact was not.

Six steps, in order. Each names what "done" looks like. Until B3 (P0 backlog:
"build → install → verify methods → headless pre-pass, one command") lands,
walk them by hand and tick the record table at the bottom.

## 1. Build the CLI from this tree

```sh
cd packages/gleam_cli && ./bin/compile
```

Produces `packages/gleam_cli/dist/eyg`. Prerequisites: Gleam ≥ 1.7 and Bun
(`guides/install_from_source.md`).

**This is not the root `install.sh`.** The root `install.sh` downloads a
prebuilt binary from the GitHub releases (`curl -fsSL https://eyg.run/install
| bash`) — that is the *end-user* path and it tests the release, not this
tree. A UAT pass must test what this branch builds. `packages/gleam_cli/bin/install`
exists but `sudo mv`s to `/usr/local/bin/eyg`; this host resolves
`~/.local/bin/eyg`, so copy by hand (step 2).

*Done:* `dist/eyg` exists and is dated today.

## 2. Install where the host resolves it

```sh
cp ~/.local/bin/eyg ~/.local/bin/eyg.pre-uat.$(date +%Y%m%d).bak   # keep the old one
cp packages/gleam_cli/dist/eyg ~/.local/bin/eyg
chmod +x ~/.local/bin/eyg
```

Confirm the extension setting `eyg.serverPath` points at `~/.local/bin/eyg`
(quality.md §4.2 step 2). Precedent for the `.bak` convention: the
`eyg.pre-w3.bak` kept when finding #2 was fixed (quality.md §2).

*Done:* `~/.local/bin/eyg` is the tree build; the previous binary survives as
`.bak`; `eyg.serverPath` agrees.

## 3. Skew check — the binary the host spawns matches the tree

`bin/compile` names its output after the tree: a commit tagged `gleam_cli-*`
builds that version, any other commit builds **dev** (header comment of
`packages/gleam_cli/bin/compile`). So:

```sh
eyg --version        # must report dev on feat/structured-editors
ls -l ~/.local/bin/eyg   # mtime today
```

If `--version` reports a release version or the mtime is old, the host is
resolving a stale binary — finding #2 class. **Stop; do not run the pass.**
B1 will automate this probe (`bin/install` verifies the installed binary
answers `eyg/nodeMode`); until then this is a manual check.

*Done:* version says `dev`, mtime today, `eyg.serverPath` points here.

## 4. Reload the host

Codium: window reload. Browser: refresh. The extension spawns `eyg lsp` at
activation, so a stale process keeps the old binary even after step 2
(quality.md §4.2 step 3).

*Done:* the host process is new; the extension re-activated against the
step-2 binary.

## 5. Headless pre-pass (delegate, seconds-to-minutes)

The cheap half of the iteration loop (quality.md §4.4), run before the
operator's real-host time is spent:

```sh
eyg script entry.eyg    # the whole EYG suite, from the repository root
```

plus the stdio demos and the headless app demos. *Done:* suites green; any
red stops the pass — the operator does not debug a red pre-pass by hand.

## 6. Run the task scripts

`uat-scripts.md`, gated tasks excluded per its gated table. Record every
deviation, however small; findings land in `uat-findings.md` with triage per
quality.md §4.3.

*Done:* every non-gated task has a recorded outcome (pass or finding).

## Install record

| date | tree HEAD | binary | backup | pre-pass | by |
|---|---|---|---|---|---|
| 2026-12-19 | `7dfdea81` | `eyg --version` = `dev` (verified); tree build/install NOT done — see escalations | none (step 2 not run) | `eyg script entry.eyg` 158/0, 21.2 s wall | delegate (partial, superseded) |
| 2026-12-19 | `18c7e19f` | step 1 `./bin/compile` → `packages/gleam_cli/dist/eyg` dated today; step 2 installed over `~/.local/bin/eyg` with backup `eyg.pre-uat.20261219.bak` (previous binary preserved); step 3 `eyg --version` = `dev`, mtime today | `~/.local/bin/eyg.pre-uat.20261219.bak` | `eyg script entry.eyg` 158/0, 21.0 s wall | delegate |

**Clean-install pass (2026-12-19, goal mxukws3r-ttzia2, HEAD `18c7e19f`).**
Steps 1–3 run as above. Step 4 (host reload): the browser host was
reloaded by a fresh `python3 -m http.server` + new `ui_smoke` browser
session — **UI SMOKE PASS**; no Codium/LSP host is in use for this pass
(browser host per the (C)/(E) ruling). Step 5 pre-pass green. Step 6:
G1–G7 all PASS via the headless driver — see the `v7-scripts.md` pass
table. The only remaining operator act for this pass is final sign-off;
the install itself is done and evidenced.

Tree HEAD is `git rev-parse HEAD` on `feat/structured-editors` — the install
record and the task pass record together are the evidence that a pass ran on
a clean install of *this* tree, which is the whole point of the protocol.