# QA/UAT findings log

Every finding carries a disposition: fixed, deferred (with a named trigger),
or escalated. Findings are numbered in discovery order.

## F1 - the top-level help names commands that no longer exist (deferred to task-guides-sync)

Captured 2026-12-17 from `dist/eyg-pkg-mgr` (feat/package-manager @ 37d532e7),
see `uat/reports/help-surface.md`.

The top-level `--help` lists `record init`, `record publish`, `record show`
and `pack --entry ... --out ...`, but the command surface renamed those in
commit 21c7313a (`eyg record` became `eyg package`, `eyg pack` became
`eyg bundle`). Verified against the real binary:

- `eyg package resolve` runs (prints its usage);
- `eyg record init` is not a command - the word `record` is read as a file
  path and fails with `error: no such file: .../record`;
- `eyg bundle` prints the bundle usage; `eyg pack` is likewise read as a file
  path.

A first-time user following the help text alone is sent to two dead commands.
Disposition: fix the help text in task-guides-sync (in scope: CLI help-text
fixes inside the worktree's packages/ where real drift is found).

## F2 - the `eyg package` usage line omits `resolve` (deferred to task-guides-sync)

The usage printed for `eyg package` (no subcommand) lists init, publish and
show only. `resolve` - the first-contact ceremony shipped in commit c92870ba
- is missing from the group usage, though `eyg package resolve` with no name
prints its own correct usage line. Disposition: add `resolve` to the group
usage in task-guides-sync.

## F3 - the trailing-comma rule is half-documented (deferred to task-guides-sync)

While writing the currency package (2026-12-17): trailing commas are
allowed in list literals (`[1, 2, 3,]`) and record literals, but a call
argument list refuses them - `f(a, b,)` fails with `unexpected ')'`.
The syntax guide's "A trailing comma is allowed" note sits under Lists
and never says the rule stops there. Disposition: clarify in
 task-guides-sync (docs fix, in scope).

## F4 - the resolve summary's "offline" line overstates what is offline (deferred to task-guides-sync)

Captured 2026-12-17 during the anchor track (see `uat/reports/anchor-track.md`,
section 6). After a first contact, the resolve summary ends with
"pinned: later runs resolve offline through the witness tier". Measured:
with the anchor fully unreachable, the ceremony refuses at its first step
("the anchor could not be reached: a transport failure, and the ceremony
has nothing to check the key against") - the pointer and the key are still
fetched from the anchor. The witness tier answers only when the anchor is
up (pointer and key fetchable) but has lost the record bytes. Disposition:
wording fix in task-guides-sync (the summary line and any guide text that
repeats it); in scope.

## F5 - an anchor-resolved name is not consumable by a program (deferred, trigger named)

Captured 2026-12-17 during the anchor track. `eyg package resolve` lands
the pin, the last-seen record and the module block, but program lookup
(lockfile tier, then the record registry written by `eyg add`, then the
hub) never consults them: under subscriber one's HOME, a program with
`let currency = @currency` still fails with "package undefined" even after
the resolve landed seq 2 and the module block. The consumption path stays
the bundle track (`eyg add` + lockfile, see `uat/reports/bundle-track.md`).
Disposition: deferred - the signed record tier joining program resolution
is roadmap work (the resolver ladder), not a docs fix; trigger: the first
release whose users are expected to consume anchor-resolved names from
programs without a bundle hand-off.

## Environment facts (not findings)

- Worktree CLI built with `bun build --compile` from
  `packages/gleam_cli/dist/eyg-pkg-mgr`; reports `eyg "dev"`. The host binary
  at `~/.local/bin/eyg` tracks the shared checkout's branch and lags this
  worktree - every practice run below uses the worktree binary.
- Fixture anchor: `uat/anchor/bin/fixture_anchor.py`, serving
  `uat/anchor/www/` on 127.0.0.1:18940 (GET/HEAD serve files; POST/PUT write
  them - the publisher ceremony's two placement writes; requests logged to
  `uat/anchor/server.log`, not tracked). Placeholder pointer for the test
  name `hello` at both `/_eyg/hello` and `/.well-known/eyg/hello`; the
  pointer's `rec` is the real CID of the trivial module
  `"hello from the fixture anchor"`
  (baguqeeranxkss7zbbxm2hbovf27h5imspp6z34wahnl6ycdgeddrj2fl7sja) and its
  `key` is an all-zeros placeholder - task-anchor-track replaces both with a
  real record and key via the ceremony. Verified: GET 200 on both paths,
  PUT 201 lands the body at the matching file.