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
Re-confirmed by persona 1 (P1.1), persona 2 (P2.4) and persona 4 (H1-H3).
Disposition: fixed in task-guides-sync - the help text in
`languages/gmo/packages/gleam_cli/src/eyg/cli/args.gleam` now names `bundle` and
`package init/publish/show/resolve`, and `args_test.gleam` pins the new
lines; the rebuilt binary carries it (see task-closeout).

## F2 - the `eyg package` usage line omits `resolve` (deferred to task-guides-sync)

The usage printed for `eyg package` (no subcommand) lists init, publish and
show only. `resolve` - the first-contact ceremony shipped in commit c92870ba
- is missing from the group usage, though `eyg package resolve` with no name
prints its own correct usage line. Re-confirmed by persona 2 (P2.4) and
persona 4 (H3). Disposition: fixed in task-guides-sync - the `package`
group usage now names `resolve`, and `args_test.gleam` pins it.

## F3 - the trailing-comma rule is half-documented (deferred to task-guides-sync)

While writing the currency package (2026-12-17): trailing commas are
allowed in list literals (`[1, 2, 3,]`) and record literals, but a call
argument list refuses them - `f(a, b,)` fails with `unexpected ')'`.
The syntax guide's "A trailing comma is allowed" note sits under Lists
and never says the rule stops there. Disposition: fixed in task-guides-sync - `guides/syntax.md` now states the
rule in both the Lists and Calling Functions sections (list and record
literals yes, call argument lists no). Re-confirmed by persona 4 (Y1).

## F4 - the resolve summary's "offline" line overstates what is offline (deferred to task-guides-sync)

Captured 2026-12-17 during the anchor track (see `uat/reports/anchor-track.md`,
section 6). After a first contact, the resolve summary ends with
"pinned: later runs resolve offline through the witness tier". Measured:
with the anchor fully unreachable, the ceremony refuses at its first step
("the anchor could not be reached: a transport failure, and the ceremony
has nothing to check the key against") - the pointer and the key are still
fetched from the anchor. The witness tier answers only when the anchor is
up (pointer and key fetchable) but has lost the record bytes. Disposition:
fixed in task-guides-sync - the resolve summary line in
`languages/gmo/packages/gleam_cli/src/eyg/cli/resolve.gleam` is reworded, and the
witness-tier paragraph in `guides/packages.md` says what the tier answers.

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

## Persona-sweep triage (2026-12-17)

The four persona reports are under `uat/reports/`. Entries F6+ triage
their findings in discovery order; each disposition is fixed, deferred
with a named trigger, or escalated. Persona 3's report needed two reruns
(the first run's report was lost when its instruction file was moved over
it; the second run timed out at 2400 s and its stdout redirect truncated
the first run's closing summary - both traps recorded in
`.ai-work/package-manager/STATE.md`); RUN4 completed with the incremental
report protocol, zero ACCEPTED outcomes, and its findings triaged below.

### F6 - no guide showed how to bind or call an added package's exports (persona 1, P1.2)

`packages.md` "Using the package" showed a bare `@hello` file and then
stopped; the destructuring form had to be guessed. Disposition: fixed in
task-guides-sync - `guides/packages.md` now shows the binding inline
(`let {rent_payment, split} = @currency`, then a call); inline code rather
than a new fence because the fence test pins that page to exactly one
`eyg` fence.

### F7 - a program is one top-level expression; the multi-effect pattern and the error hint did not say so (persona 1, P1.3)

Three top-level `perform`s fail with "leftover tokens", and the hint talks
about operators. The working pattern - bind each `perform` with `let` -
was documented nowhere. Disposition: fixed (docs half) in task-guides-sync
- `guides/first_program.md` gains a "More than one effect" section with a
runnable block wired into `command_guide_test.gleam`; the wiring also
exposed a latent bug in that test's first-line helper (the sandbox captures
stdout newest-first), now fixed. The hint-text half is deferred - trigger:
the first user the hint sends the wrong way.

### F8 - the integer-cents convention is absent from the guides (persona 1, P1.4)

Amounts are integer cents and `!int_divide` truncates; the guides say
neither. Disposition: deferred - trigger: the second money-shaped package
appears; then state the convention once (builtins reference or a short
money guide) instead of per-package comments.

### F9 - a name-path hub failure does not name the origin it tried (persona 1, P1.5)

`eval -c '@name'` with dead origins prints "package undefined" without
naming any host; "not published" and "hub unreachable" are
indistinguishable. The CID path (`eyg fetch`) does name every host tried.
Disposition: deferred - trigger: the first user who cannot tell "never
published" from "origin down"; the CID path's report shape is the one to
copy.

### F10 - signatory creation requires a hub, and the refusal does not name the origin (persona 2, P2.1)

`eyg signatory initial` with a dead origin fails with a raw network error;
the record tier's identity can only be created through the hub, though the
record tier is advertised as verifiable without it. The persona finished by
hand-crafting the store file (format `{principal, keypair-PEM}`).
Disposition: deferred - trigger: the first hub-less publish workflow outside
UAT; at minimum the refusal should name the tried origin.

### F11 - one key, two fingerprints; `signatory show` prints the wrong one for subscribers (persona 2, P2.2)

`signatory show` prints the hub tier's id (SHA-256 over the SPKI DER) while
`package resolve --fingerprint` accepts the record tier's key id (hex
SHA-256 of the raw public key). A publisher following the guide's duty from
the signatory's own output publishes the wrong string. Disposition: fixed
(guide half) - `guides/publishing_modules.md` now warns which fingerprint
subscribers need and that `signatory show` prints a different one. The code
half (print the record-tier key id alongside) is deferred - trigger: the
first publisher who hands a subscriber the wrong string despite the warning.

### F12 - name rules diverge: the record tier accepts hyphens, the `@name` grammar does not (persona 2, P2.3)

A name like `persona2-currency` signs and places, but `@persona2-currency`
fails to parse; `@persona2_currency` is a different, unpublished name. The
refusal arrives at the subscriber's consumption point, not at publish time.
Disposition: fixed (guide half) - `guides/syntax.md` now states the `@name`
charset (lowercase letters, digits, underscores; verified: `@currency` and
`@my_pkg` parse, `@my-pkg` is refused). The code half (refuse
surface-illegal names at `package init`) is a language decision - escalate
if the intended fix is to widen the `@` grammar instead.

### F13 - every re-resolve of a pinned name demands `--force`, even a no-op (persona 2, P2.5)

The pin-overwrite refusal fires for ANY resolve against a pinned name,
before any fetch, whether or not the pin would move; the wrong-fingerprint
refusal is shadowed by it. Safe, but a subscriber re-running the ceremony
after an anchor hiccup is told to force an overwrite that would not
overwrite anything. Disposition: deferred - trigger: the first subscriber
tripped by it. `uat/reports/anchor-track.md` section 5 was corrected to say
"any re-resolve", not "a resolve that would move a pin".

### F14 - `eyg check` refuses the currency practice package (persona 2, P2.6)

The practice package's unreachable `Error(_) -> { todo }` branch fails the
strict static pass; the guide tells publishers to run `check` before
publishing. Bundle/eval/script work (the branch never runs). Disposition:
fixed (guide half) - `guides/publishing_modules.md` notes that `check` is
stricter than evaluation about `todo`. The practice package itself is
untouched - trigger: the first time `check` must pass on it.

### F15 - the add report's contract line depends on the current directory (persona 2, P2.7)

The same bundle reports the contract CID from the repo root and "none
reachable" from elsewhere, because the contract path resolves against the
cwd. Cosmetic; no behavioural difference. Disposition: deferred - trigger:
the first publisher actually misled by it (the report should say where it
looked).

### F16 - `--format` straight after six commands is refused (persona 4, P4.4)

The stated rule ("first or straight after the command") failed for
`package`, `attest`, `blame`, `gc`, `trust`, `rebuild` - the words were
missing from the parser's `commands` list. Disposition: fixed in
task-guides-sync - the six words are in `args.gleam`'s `commands` list, so
the flag works after all of them.

### F17 - help never names three real global flags (persona 4, P4.5)

`--contract`, `--ffi` and `--certificate` are pulled out of argv anywhere
before dispatch but were absent from help. Disposition: fixed in
task-guides-sync - help gains a declared-flags section naming all three
(FFI expanded at first use); `packages.md` already documents their semantics.

### F18 - packages.md denied `eyg upgrade`, which exists (persona 4, P4.6)

The guide's final section said there is no `eyg upgrade` command; the
command dispatches, is named in help, and the same guide names it twice
earlier. Disposition: fixed in task-guides-sync - the sentence now says the
interface-accepts upgrade rule is not wired into a command, not that the
re-resolving upgrade command is absent.

### F19 - syntax.md claimed `{..record}` parses on its own; it does not (persona 4, P4.7)

The parser refuses a no-op spread. Disposition: fixed in task-guides-sync
- the claim is corrected to say the parser refuses it (the guide's advice
to write `record` directly stands).

### F20 - the Vacant last-`let` rule is shell-only, but the guide stated it as a language rule (persona 4, P4.8)

The Vacant fallback exists only in the block parser that `shell` and `tui`
input goes through; a program ending in a `let` fails with "unexpected end
of input". Disposition: fixed in task-guides-sync - the claim is scoped to
shell/tui input and the program rule (must end with an expression) stated.

### F21 - publishing_modules.md cited `parse_input` in the wrong file (persona 4, P4.9)

The citation pointed at `languages/gmo/packages/loam/src/loam/source.gleam`; the
function lives in `languages/gmo/packages/touch_grass/src/touch_grass/source.gleam`. The
behavioural claim (default dialect) is accurate. Disposition: fixed in
task-guides-sync - the citation now names the right path (path only, no
line number, per the docs-style rules).

### F22 - "the prebuilt `eyg v0.1.0` binary" is a stale version pin (persona 4, P4.10)

The host binary reports a different version; the capability claim (no
class pass) still holds. Disposition: fixed in task-guides-sync - the
guide now says "the prebuilt binary" without a version pin, so it cannot
rot again.

### F23 - the `eyg lock` group usage omits `--merge` (persona 4, P4.11)

Same class as F2. Disposition: fixed in task-guides-sync - `lock_usage`
names `--merge`.

### F24 - managing_signatories.md has a sentence with no end (persona 4, P4.12)

"The current CLI chooses a signatory implicitly:" promised content that
never arrives. Disposition: fixed in task-guides-sync - the sentence is
completed.

### F25 - syntax.md typo: "not support." (persona 4, P4.13)

Disposition: fixed in task-guides-sync - "not supported.".

### F26 - the script help line rendered its description on the wrong line (persona 4, H7)

`script -c, --code <code>`'s description sat under the `#<mod>, @<pkg>`
line. Disposition: fixed in task-guides-sync - the help text reflows the
description onto its own continuation line, matching the `--policy` rows.

### F27 - the audit artifact predates the tree it should represent (persona 4, P4.14)

The dist binary was built before the guides-sync fixes landed, so every
help/usage drift row persona 4 measured was the stale binary's behaviour.
Disposition: handled in task-closeout - the fixes are committed, the
binary rebuilt, and the help/usage rows of persona 4's table re-run as the
regression check.

### Persona 3 (adversarial, RUN4 - complete, exit 0)

Persona 3's report is `uat/reports/persona-3-adversarial.md`. Eight attacks
(run, re-run after the two earlier runs lost their reports to timeouts):
unkeyed overwrite, tampered block on three surfaces, key mismatch, fingerprint
mismatch, lying-wire key, rollback, same-seq fork, bad pointer / missing
record, offline pull. **Zero ACCEPTED outcomes**: every attack was
REFUSED-AND-NAMED except the same-seq fork, which is NOT-CONSTRUCTIBLE
through the CLI by design (genesis is one-shot per name per HOME, publish
always bumps seq, and the library rules pin the fork shape - the loam suite
re-run green at the run's HEAD). P3.1-P3.5 of the report record the clean
verdicts; P3.13 is a process observation (the worktree carried the
uncommitted guides-sync fixes during the run - the report measured the
binary and the committed tree, and left the fixes untouched), which the
operator report covers as branch state. The triage below covers P3.6-P3.12.

### F28 - `package resolve --key <path>` does not say a path is not accepted (persona 3, P3.6)

The refusal names the accepted forms (key text or hex) but never says the
path the user passed is not one of them. Disposition: deferred - trigger:
the next user who hits it; the guides' `$(cat ...)` form works.

### F29 - `check --offline` flattens a corrupt store block into absence (persona 3, P3.7)

With a corrupted block, `eval` and `show` name the real cause ("does not
hash to its name") while `check --offline` says "missing reference". This
is the known limitation recorded in M1 chunk d: the checker replaces lookup
errors with a generic report. The persona assessed the fix as cheap
carry-the-store-reason; deferred to keep guides-sync out of diagnostic
behaviour - trigger: the M2 error taxonomy, where lookup reasons become
reports (the trigger M1 chunk d already named).

### F30 - hyphenated record-tier names are unreferenceable (persona 3, P3.8)

Same divergence as F12 (persona 2, P2.3), reached independently: a name the
record ceremony signs cannot be written as an `@name`. Merged into F12's
disposition - deferred with the qualified-names grammar merge (the persona
points at the name_resolution.md qualified-names section) as the vehicle;
escalate if the decision is to widen the `@` grammar.

### F31 - the rollback refusal names the class, not which condition fired (persona 3, P3.9)

"The record is stale: expired, rolled back, or forked" covers three
conditions; the resolver knows which one (it compared seqs) but says only
the class. The security action is correct and non-destructive (the pin did
not move). Disposition: deferred - trigger: the M2 error taxonomy, or the
first subscriber who cannot tell "rolled back" from "expired" or "forked".

### F32 - a third party with anchor write access can re-mint a genesis for an existing name (persona 3, P3.10)

Observed live: a fresh HOME and fresh signatory created a second seq-1
record and re-pointed the pointer; the pinned subscriber refused it at key
selection and the pin never moved. By design - the pin, not the anchor, is
the defence, and "anchors are hints, never authorities" is already stated
in `guides/publishing_modules.md`. Disposition: no change needed; recorded
for the record.

### F33 - the resolve summary's offline line overstates (persona 3, P3.11)

Independently re-confirms F4: with the anchor fully dead, even a pinned
name refuses at the first fetch (pointer and key come from the anchor);
the witness tier answers only when the anchor serves pointer and key but
has lost the record bytes. Disposition: fixed by F4's fix - the summary
line in `resolve.gleam` and the witness-tier paragraph in
`guides/packages.md` are reworded in the tree (the binary persona 3
audited predates the fix).

### F34 - the help surface named dead commands and omitted `package resolve` (persona 3, P3.12)

Same family as F1/F2, reached independently from the adversarial seat.
Disposition: fixed by F1/F2's help-text fix (applied in the tree). The
persona's extra suggestion - a test asserting every command word in the
help text dispatches (the gap that let the rename survive) - is deferred:
trigger: the next command rename, when a dispatch-pinned test is the cheap
regression check.

## Environment facts (not findings)

- Worktree CLI built with `bun build --compile` from
  `languages/gmo/packages/gleam_cli/dist/eyg-pkg-mgr`; reports `eyg "dev"`. The host binary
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
## Re-triage (2026-12-17, goal mxs585q0-oyky77)

Re-triaged every finding F1-F34 against feat/package-manager @ a7fa1960
(the diagnostics-sweep commit). Vocabulary note: since the original
triage the CLI names the named unit `cultivar` and the lookup tier
`directory` (guides/comparing_package_systems.md, Round 10); finding
titles and quotes keep their original wording because this log is a
historical record.

Method: each "fixed" finding was either re-verified by grep this pass or
re-verified because a test pins the fix and the gate ran it; each
deferred finding's named trigger was checked against the tree. No
deferral was kept without recording why its trigger has not fired.

### Fixed - re-verified this pass

- F1, F2 - the help lines name `cultivar init|publish|show|resolve` and
  the group usage (`args.gleam`); args_test pins them; the gate ran it.
- F3 - `guides/syntax.md` states the trailing-comma rule in both the
  Lists and Calling Functions sections (grep: two occurrences).
- F6 - `guides/packages.md` shows the binding inline
  (`let {rent_payment, split} = @currency`); pinned by
  package_cli_guide_test; the gate ran it.
- F12 (guide half) - `guides/syntax.md` states the `@name` charset:
  lowercase letters, digits or underscores; a hyphen, slash or dot
  cannot be in the name.
- F16 - `--format` parses in the command position
  (`[command, "--format", value, ..rest]` in `args.gleam`).
- F22 - the specific stale v0.1.0 claim is fixed; the remaining v0.1.0
  mentions (pi_codemode_agent.md, understanding_the_formal_proof.md)
  correctly describe the host's prebuilt binary, not a shipped claim.
- F23 - `lock --merge <base> <ours> <theirs>` appears in the lock usage
  (`args.gleam`).
- F25 - "not supported." is present in `guides/syntax.md`.

### Fixed - recorded, not individually re-verified this pass

- F4, F11 (guide half), F14 (guide half), F17, F18, F19, F20, F21, F24,
  F26 - fixes recorded in task-guides-sync / task-closeout; their text
  was not re-read line by line in this pass.
- F7 (docs half) - the runnable block is pinned by command_guide_test,
  so the gate re-verifies it; the hint half stays deferred (trigger:
  the first user the hint sends the wrong way - not fired).
- F33, F34 - their fixes are the F4 and F1-F2 fixes above.

### Deferred - trigger checked, not fired (kept)

- F5 - the directory tier is not released for program consumption (the
  hub stays a legacy name tier; consumption is the bundle track).
  Trigger: the first release whose users consume directory-resolved
  names from programs without a bundle hand-off. Not fired. Escalated
  as a roadmap item (below).
- F8 - checked: `uat/projects/rent-budget` is a consumer app of the
  currency package, not a second money-shaped package; currency remains
  the only money-shaped package. Trigger not fired.
- F9 - trigger not fired (no report of a user unable to tell "never
  published" from "origin down"). Note: the quoted "package undefined"
  message originates in gleam_parser/gleam_compiler/gleam_interpreter,
  not gleam_cli, so the diagnostics sweep did not reach it; vocabulary
  alignment there is a separate pass.
- F10 - trigger not fired (no hub-less publish workflow outside UAT).
- F11 (code half) - trigger not fired (no publisher has handed a
  subscriber the wrong string despite the guide's warning).
- F13 - trigger not fired (no subscriber tripped by the no-op `--force`
  demand).
- F14 (practice package) - trigger not fired: the currency package is
  not wired into bin/ or CI; nothing runs `check` on it.
- F15 - trigger not fired (no publisher actually misled by the cwd-
  dependent contract line).
- F28 - trigger not fired ("the next user who hits it"). The command is
  now `cultivar resolve`; the refusal behaviour is unchanged, and the
  guides still present `--key <pubkey>` as the text form.
- F29 - waits on the M2 error taxonomy (the trigger M1 chunk d named).
  Not fired.
- F31 - waits on the M2 error taxonomy, or the first subscriber who
  cannot tell rolled back from expired or forked. Not fired.

### No change needed - confirmed

- F32 - by design: the pin, not the directory, is the defence, and the
  guides already state it. Confirmed against the tree.

### Re-verified and artifact restored this pass

- F27 - the original handling (task-closeout) was real: fixes committed
  and the binary rebuilt at that time. But that binary (dist/eyg-pkg-mgr,
  Dec 17 15:46) predated two later commits (bd5054cb doc comments,
  a7fa1960 diagnostics sweep), so the finding's invariant - the audit
  artifact represents the tree it is measured against - had lapsed
  again. Rebuilt this pass (`gleam build --target javascript` +
  `bun build --compile`, the command STATE.md records) and verified the
  rebuilt binary carries all five swept gleam_cli diagnostic strings and
  none of the swept-away ones. Two older strings remain in the binary
  ("a package name cannot be empty", "the package @") but they are
  loam's own diagnostics (languages/gmo/packages/loam/src/loam/records.gleam, ns.gleam,
  execute.gleam), outside this goal's sweep boundary; the binary
  faithfully represents the tree. Extending the vocabulary to loam's
  diagnostics is a separate pass, not a gap in this artifact.

### Escalated to the operator (design-level, not silently re-deferred)

1. F5 - the resolver ladder: should directory-resolved names become
   consumable by programs (joining the lockfile / record-registry / hub
   lookup ladder)? Roadmap work; needs an operator decision on whether
   and when to sequence it.
2. F12 + F30 - the name-rules divergence, code half: `cultivar init`
   accepts hyphenated names the `@name` grammar cannot reference, and
   the refusal arrives at the consumer, not at publish time. The fix is
   a language decision in one of two directions: refuse surface-illegal
   names at init (tighten the record tier), or widen the `@` grammar
   (loosen the surface). F12's original disposition already said
   "escalate if the intended fix is to widen the @ grammar"; both
   directions are language decisions, so both are escalated.

### Operator decisions (2026-12-17) - both escalations resolved as A

1. F5 - **Decision 1: operator approved A.** `eyg resolve` now writes the
   verified record into the name-keyed registry: the resolution ceremony
   checks for an existing record first (refusal on conflict unless
   `--force`, mirroring the pin ceremony) and after the pin write lands
   `records.Record(name:, module: module_cid, trust: records.Unkeyed,
   added_at: now)`. Residuals, recorded deliberately: (a) `trust` stays
   `Unkeyed` - it is the only constructor until M2, and no consumer reads
   `.trust` today (the ladder in execute.gleam reads only `record.module`);
   (b) the hub-path procure lands no registry entry by design - there is no
   signed record to store, and `eyg lock` is the answer for hub names;
   (c) the registry-conflict/`--force` path has no dedicated test - it
   mirrors the tested pin discipline; a dedicated test needs an
   add-then-resolve fixture.
2. F12 + F30 - **Decision 2: operator approved A.** The tightening lives
   at the CLI boundary: `cultivar init` and `add --as` refuse names the
   `@` grammar cannot spell, via a shared rule in
   `languages/gmo/packages/gleam_cli/src/eyg/cli/internal/names.gleam`
   (`[a-z_][a-z0-9_]*`). The charset follows the lexer (ground truth:
   `@_pkg` parses, `@1pkg` and `@MyPkg` do not), which is slightly wider
   than guides/syntax.md's "starts with a lowercase letter" wording.
   `languages/gmo/packages/` is unchanged: legacy records keep resolving, and the
   loam diagnostic-vocabulary sweep (F28-style) stays a separate pass.

### Residual closed (2026-12-18): the registry-conflict path is now tested

Residual (c) of the F5 note above is closed. New screenplay test
`a_previously_added_name_is_refused_unless_forced_test` in
`languages/gmo/packages/gleam_cli/test/eyg/cli/resolve_screenplay_test.gleam` builds the
add-then-resolve state directly: a registry record with no pin - exactly
what `eyg add` leaves (add.gleam `record_it` writes the record, no pin) -
then asserts (1) resolve without `--force` refuses naming the existing
module CID and `--force`, with the visit record empty (the refusal is a
local fact, the wire is never asked) and the added record standing;
(2) resolve with `--force` lands the directory's record over the added
one and writes the pin. `gleam test`: 606 passed, no failures (was 605).

### F35 - http_fetch.md's two example fences are not runnable programs (found while wiring the guide-fence tail)

Captured 2026-12-18 wiring `guides/guide_fences_tail_test.gleam`
(commit c5ee1a08), verified against the tree binary and the parser.

Both ```eyg fences in `guides/http_fetch.md` end in a `let` binding with
no final expression:

- fence 1 ends `let response = result.expect(http.send(get_page("/")), ...)`:
  `eyg run` answers `error: unexpected end of input / hint: program must
  end with valid expression`;
- fence 2's `post_to_example` function body also ends in a `let`, so the
  fence does not even parse: `error: unexpected `}` at position 341; still
  open: the function body opened at position 125`.

A reader who copies either fence gets a parse or run error, not the
fetch they came for. The fences teach the shape of a `@standard.http`
call; the guide needs a final expression (and a body that ends in one) to
be honest examples.

Disposition: recorded, guide fix deferred to the guides-sync pass (same
family as F1-F4: guide text vs the real surface). The tail suite records
both fences with this reason, so the suite fails if either fence becomes
runnable before the table is updated.

### F36 - packages.md shows `eyg eval` as the way to use a cultivar and is silent on running an effectful consumer (persona 1, run 20261218-041532)

Captured 2026-12-18 from the blind persona-1 run (record
`uat/reports/persona-runs/20261218-041532/`, report steps 5-7), verified
against the tree at `e7547635`.

`guides/packages.md` "Using the cultivar" (lines 138-157) shows the
consumer as `eyg eval app/main.eyg` and stops there. A main.eyg that
binds `@currency` and prints via `perform StandardOut` - the shape the
mission needs - fails under `eval`: "error: unhandled effect
StandardOut ... hint: handle this effect or run the program in a runtime
that supports it", exit 1. The fact the consumer needs - `eyg run`
executes a program for its effects, `eval` is pure-only - lives in
`guides/first_program.md` ("`eyg run` executes a program for its
effects") and `guides/cli_effects_reference.md` ("`eyg eval` does not
run effects"), not in the package guide a first-time user follows for
exactly this task. The persona finished by cross-referencing those
guides and testing (friction).

Verified: packages.md:146-150 shows eval only; the persona's step-7
output reproduces against the tree binary.

Disposition: deferred to task-guides-sync - the section needs a line
naming `eyg run` for a consumer that performs effects (same family as
F1-F35: guide text vs the real surface).

### F37 - packages.md's "complete program" claim holds only under `eval` (persona 1, run 20261218-041532)

Same section, `guides/packages.md:146-153`: "Saved as `app/main.eyg`,
that is a complete program: `eyg eval app/main.eyg`. It prints the
cultivar's value." True for `eval` only. The same file, verified against
the tree binary and the persona's steps 8 and 21:

- `eyg run bare.eyg` -> "info: the program produced nothing", exit 1
  (documented cli.md behaviour, but not what "complete program" implies);
- bare `eyg bare.eyg` and `eyg script bare.eyg` -> "error: record {...}
  has no field: script", exit 1 - the run-family entry points want
  effects or a `script` field (`guides/writing_scripts.md`), which the
  package guide never mentions.

The wording implies the file runs, whatever the command; two of the
three run entry points refuse it. The persona restructured its main.eyg
because of it (wart).

Disposition: deferred to task-guides-sync - scope the claim to `eval`,
or name what the other entry points require.

### F38 - the currency README names `eyg package resolve/publish`; the command family is `eyg cultivar` (persona 1, run 20261218-041532)

Captured from `uat/currency/README.md` "How this package travels"
(lines 40-43): "the anchor/record track ... `eyg package resolve` first
contact, `eyg package publish` updates". No `package` command exists in
this CLI: `eyg package resolve` answers "`eyg package` is now `eyg
cultivar`: a cultivar is the package - init, publish, show, resolve,
procure; see `eyg --help`", exit 1 (verified against the tree binary,
2026-12-18). The README's bundle-track commands (`eyg bundle`, `eyg
add`, `eyg lock`) are current; the anchor-track names are stale from the
package -> cultivar rename. The persona did not need the track (the
bundle track sufficed), so it did not block (wart; report step 19).

Disposition: deferred to the guides-sync pass with the replacement named
(`eyg cultivar resolve` / `eyg cultivar publish`) - uat material, changed
as a record of the surface, not silently mid-goal.

### F39 - the stale-record refusal names the class, not the condition (Trust Architect, run 20261218-065706; re-confirms P3.9)

Captured from the automated Trust Architect run `uat/reports/persona-runs/20261218-065706/`
(scenario 4c; assertion S-4c FAIL, verdict UNDER-NAMED).

The rollback attack (PUT the pointer back at the seq-1 record, resolve `--force`
against a pin at high-water 2) was refused with
`the record is stale: expired, rolled back, or forked against what was seen
before` - the class, verbatim from `guides/running_name_services.md` section 5,
but not WHICH condition fired, even though the client knew exactly what it had
seen before (seq high-water 2) and the wire said seq 1. The security action
itself held: the pin's high-water did not move, the witness kept the newer
record, and the pointer was restored after the attack.

This re-confirms P3.9 (manual P3 run, 2026-12-17) from an automated adversarial
run; it is a design-level under-naming wart, not a deviation from the docs -
the CLI matches the documented taxonomy prose exactly.

Severity: wart. Disposition: P3.9's fix stands (the resolver's stale path could
name the condition: "rolled back: seen seq 2, offered seq 1"); deferred - the
fix touches package source, which UAT records but does not change. Named
trigger: the next CLI diagnostic-wording pass, or the first user who cannot
tell "rolled back" from "expired" from the class alone.

### F40 - the `signatory initial` refusal under a dead origin does not name the origin it tried (Trust Architect, run 20261218-065706; re-confirms P2.1)

Captured from the same run (scenario 2a; report section 2a).

`HOME=<pub> EYG_ORIGIN=http://127.0.0.1:1 eyg signatory initial <alias>`
answers `Network Error: TypeError: ECONNREFUSED: Unable to connect. Is the
computer able to access the url?`, exit 1 - no origin named, no statement of
the hub requirement, though `guides/managing_signatories.md` says creation
requires the hub and `EYG_ORIGIN` selects it. The fail-safe half works: no
local signatory was saved (the pub HOME had zero files after). The persona
finished the scenario via the operator-approved hand-crafted store file (the
disposition of P2.1 in practice) and the record tier then worked end to end.

Re-confirms P2.1 (persona 2, manual) from the adversarial run. Severity:
wart/friction. Disposition: P2.1's fix stands (name the tried origin in the
refusal; point the guide at a hub-less path or build offline signatory
creation); deferred - package source. Named trigger: the offline-signatory
work P2.1 already names.

### F41 - the Trust Architect brief's verdict vocabulary did not cover two-stage scenarios (Trust Architect, run 20261218-065706; harness defect)

Captured from the same run (assertion S-2a FAIL: `unexpected verdict:
RESOLVED`).

Scenario 2a is two-stage: the documented signatory path is refused, then the
operator-approved hand-crafted path succeeds. The brief's verdict vocabulary
reserved `RESOLVED` for scenario 3a only, so the persona's `RESOLVED` for 2a
(the final state: a working signatory) fell outside the vocabulary the
assertion script graded against. The persona's record itself was complete and
correct: the documented-path refusal line, the approved-path success, and both
halves in the notes. The defect is in the harness, not the run and not the
product.

Severity: harness (doc-class). Disposition: FIXED in the same commit - the
brief's vocabulary now names 2a's two-stage shape, and `assert-persona-3.sh`
grades 2a as two-stage (RESOLVED acceptable when the documented-path refusal
is recorded; the refusal gradings unchanged for the other stages). The run
record keeps its 34/36 as executed; the triage above is why.

## F42 - class_dictionaries.md says the mirror adds TWO Failure constructors; it adds one (Formalist, run 20261218-162225; DOC bug)

Captured from the automated Formalist run (drift row A3), record
`uat/reports/persona-runs/20261218-162225/`.

Claim (`guides/class_dictionaries.md:585`, "Every report, as it renders"):
"The mirror adds two constructors the Gleam pass does not have, `stuck` and
`malformed` (obligations 3 and 1)." Actual: the Gleam `Failure`
(`class_/elaborate.gleam:135`) has 8 constructors INCLUDING `Malformed`;
the Lean `Failure` (`Theorems.lean:793`) has 9 = those same 8 plus the
mirror-only `stuck`. Three other places already say this correctly:
`formal/README.md` item 9 (:155, "8 vs 9, the extra one being mirror-only
`stuck`"), the understanding guide's Failure row (:342, "nine
constructors ... `stuck` is mirror-only"), and the recorded gate output
("live vs Lean Failure 8 vs 9"). `Malformed` is unreachable (the
corpus README and `corpus_covers_every_reachable_report_test` attribute
that to `contextual`'s `strict_zip` invariant) - which is a different
statement from "the Gleam pass does not have it". The obligation pairing is
also off: obligation 1 is about `Reason`'s six cases, not Failure
constructors.

Severity: wart - a real factual error about the pass's report vocabulary, but
isolated to one sentence that three other places contradict correctly.
Disposition: fix - DOC (the code, the mirror, the README and the guide's
Failure row all agree and are right; a maintainer fixes the sentence).
Named trigger: the formal-docs consistency pass (F43-F45), or the next edit
to class_dictionaries.md.

## F43 - the formal docs' citation census says 89 in one breath and 70/73 in the next; 70 no longer counts anything (Formalist, run 20261218-162225; DOC bug)

Captured from the automated Formalist run (drift row B1).

`formal/README.md` "What is in this directory" states 89 `Mirrors` citations
- correct, re-derived this run (`grep -c 'Mirrors '` = 89, all comment
lines; the gate at `check.sh:86` counts 89; the README's own recorded gate
block prints 89 and "citation coverage 1-89"). But item 11 (:187) says the
mirror-seam audit "read all 70 `Mirrors` citations", and the census
paragraph (:377) says "`Mirrors` counts 70 because the gate counts `Mirrors`
lines only ... to get 73 citation markers spread over 126 top-level
declarations". 70 is the pre-contextual-block count: the report-side mirror
block (`Theorems.lean:3061-3214`) carries exactly 19 citations, 70+19=89.
The census paragraph is wrong on its own terms ("the gate counts 70"
contradicts the gate block in the same README) and on its tail (live
declarations are 148 = 109 def + 23 inductive + 9 structure + 7 abbrev;
126 is the theorem count). `guides/understanding_the_formal_proof.md` carries
the same dead numbers: :682 "There are 70 lines containing `Mirrors `, 3
containing `Measures ` - 73 code citations", :1736 "two independent passes
over all 70 `Mirrors` citations", and a recorded awk output "126 68 58"
that does not reproduce (live: "148 86 62").

Severity: substantive - the census and the audit-coverage story are the
formal docs' credibility spine ("re-measure, don't trust"), and item 11
directly contradicts item 12's recorded "coverage 1-89" in the same
document. Disposition: fix - DOC. Named trigger: the formal-docs consistency
pass (F44, F45).

## F44 - the README bridge table's line anchors are systematically 5 low, and the citation gate does not cover its link format (Formalist, run 20261218-162225; DOC bug + tooling gap)

Captured from the automated Formalist run (drift row B5).

45 bridge-table citations in `formal/README.md` checked, every one 5 lines
below the live declaration except the last three (`dictInsert_replaces`
3567, `nodes_other_is_a_leaf` 3576, `rewrite_other_unchanged` 3578 - correct).
Examples: `candidates_eq` 1324 vs live 1329; `t1_exact_hides_blanket` 1416
vs 1421; `t2_ambiguous_shape` 2053 vs 2058; `rewrite_needs_no_fuel` 2885 vs
2890 - where the understanding guide's 2890 lands on the declaration. Also
stale in the same direction: the README's "`elaborate` at Theorems.lean:1136"
(live def :1141); the guide's layer map "elaborate at 1136, nodes at 974,
rewrite at 1000" (live :1141/:979/:1005); the guide's Failure row :771 vs
793, Head row :308-317 vs 346-356, FirstPass :1052-1056 vs 1057, Check
:1061-1062 vs 1066, guide_program1 :1985 vs 1990.

Why a citation gate did not catch it: the README's bridge table writes
citations in link form `` `name [`NNNN`](./lean/Theorems.lean)` ``, and
`check_citations.sh` greps inline `name` :NNNN citations - the link format is
outside its coverage (the report's own "What worked well" section says the
same). Every anchor is recoverable by theorem name, which is why the drift
is a wart rather than a dead end.

Severity: wart (anchors) + tooling gap (the gate's blind spot). Disposition:
fix - DOC part (re-derive the anchors); the gate extension is a tooling
change, not a doc fix. Named trigger: the next `Theorems.lean` change - the
one that shifts line numbers again - re-derive the anchors AND extend
`check_citations.sh` to the link format in the same commit.

## F45 - the README's axiom-audit prose (88/2/47/23/16) contradicts the same README's recorded gate (126/4/122) (Formalist, run 20261218-162225; DOC bug)

Captured from the automated Formalist run (drift row B6).

`formal/README.md`:95: "of the 88 printed axiom sets 2 depend on no axioms
at all while the other 86 name one, two or three of Lean's own three axioms:
47 name all of `propext`, `Classical.choice` and `Quot.sound`, 23 name two,
16 name exactly one." The SAME README's recorded gate block prints "#print
axioms lines printed 126 / printing no axioms at all 4 / listing Lean's
built-in axioms only 122". Live `grep -c '^#print axioms' Theorems.lean` =
126 - the file sides with the gate block, and the guide's distribution table
(4 none / 61 all-three / 28 two / 32 propext / 1 Quot.sound = 126, "122 of
the 126 name something") independently sides with it too. The guide carries
the stale number once more at :1622 ("The gate checks that 88 Lean theorems
are proved with no sorry and no postulates"). The live per-theorem split is
UNVERIFIABLE this run - re-deriving it needs the Lean toolchain, which the
operator constraint forbids - but the prose-vs-recorded-gate tension is
arithmetic inside one document against a count that reproduces by grep, and
it is real.

Severity: wart - misleading counts in a headline section; a reader quoting
the prose propagates numbers the repository's own gate refutes. Disposition:
fix - DOC. Named trigger: the formal-docs consistency pass (F43, F44).

## F46 - the spec/README quote anchor moved from :8-9 to :15-16; the understanding guide's citation is stale (Formalist, run 20261218-162225; DOC bug)

Captured from the automated Formalist run (drift row C1).

`guides/understanding_the_formal_proof.md` "Surface language versus IR"
cites `spec/README.md:8-9` for the doctrine quote. The quote exists verbatim
- including the "representaion" typo the guide marks [sic] - at
`spec/README.md:15-16`: the "Normative status" paragraph that now opens the
file displaced the quote downward. Lines 8-9 are now different prose. The
substance of the claim (the doctrine is declared in spec/README.md, word for
word) is intact; only the line anchor is stale.

Severity: friction - a reader following :8-9 lands on unrelated prose, but
the quoted text is one grep away. Disposition: fix - DOC. Named trigger: the
guides consistency pass (F47, F48).

## F47 - ir.md attributes `parse_with/3` to loam/source.gleam; it lives in touch_grass/source.gleam (Formalist, run 20261218-162225; DOC bug)

Captured from the automated Formalist run (drift row C3).

`guides/ir.md` intro: "the proof that it is true in code is one line:
`loam/source.gleam`'s `parse_with/3` tries `json.parse(code, dag_json.decoder(...))`
**before** it tries the text parser." Actual: `parse_with/3` is defined at
`languages/gmo/packages/touch_grass/src/touch_grass/source.gleam:71`; `loam/source.gleam`
is a 39-line input/path helper (`read_input`, `resolve_filepath`) that
imports touch_grass/source and defines no parse function. The behaviour
itself is real and was reproduced exactly: both parses print byte-identical
JSON, and `eval` of the IR JSON prints `1`.

Pattern note: this is the same class as the prior reviewer's P4.9
(`publishing_modules.md` cites `parse_input` at `loam/source.gleam:64-68`;
it lives in `touch_grass/source.gleam:203`) - a recurring loam/touch_grass
citation confusion. The docs pass should grep every `loam/source` citation.

Severity: friction - the one-line proof is real but a reader sent to
loam/source.gleam finds nothing there. Disposition: fix - DOC. Named
trigger: the guides consistency pass.

## F48 - the host binary is `eyg dev`, not `eyg v0.1.0`, and the guide's help list is not exhaustive (Formalist, run 20261218-162225; DOC bug; re-confirms P4.10 - its named trigger has fired)

Captured from the automated Formalist run (drift row D5).

`guides/understanding_the_formal_proof.md`:67 and :106: "The `eyg` binary
installed on this host (`~/.local/bin/eyg`, `eyg --version` -> `eyg v0.1.0`)
has neither the flag nor an `elaborate` subcommand", and its `--help` "lists
`shell, tui, script, eval, check, run, compile, parse, share, fetch, publish,
signatory, overlay` and nothing else". Actual: `~/.local/bin/eyg --version`
-> `eyg dev` (a Dec 16 build; this branch's `$CLI` also prints `eyg dev`),
and `--help` lists 16 commands including `lsp` - the guide's 13-name list
omits `lsp` (a real runtime command) plus version/help, so "and nothing
else" is checkably false. The substantive claim DOES hold: zero hits for
`elaborate`/`--classes`/`--table` in the host help, so on this host no
command runs the class pass; `class_dictionaries.md:27` ("`elaborate` is not
in a published `eyg` binary yet") remains consistent.

This re-confirms the prior reviewer's P4.10 (defer-with-named-trigger:
"re-pin the version string the next time the shared checkout's binary changes
meaningfully"). The binary has changed meaningfully (it now reports `eyg
dev` and carries `lsp`). The trigger has fired: the guide text is due. The
worked example at :1331 also builds on the v0.1.0 string.

Severity: wart. Disposition: fix - DOC, now due (P4.10's trigger fired).
Named trigger: fired 2026-12-18 by this run's independent re-derivation; the
guides consistency pass carries it.

## F49 - the Formalist run deferred its incremental writes and the budget cut the final MISSION line (Formalist, run 20261218-162225; harness observation)

Captured from the run record (`run-meta.txt`: `pi exit: 124`, `wall: 2400s
(budget 2400s)`; assertion M3 FAIL).

The persona completed all 23 claim rows and the full 248-line report before
the budget expired, but was cut off mid-sentence ("Now the complete manifest
with all 23 claims:") before emitting the MISSION declaration, so the record
shows a substantively complete run without its closing line. The brief's
"update both files after EACH claim" was honoured only at the end - the
persona batched the trace, then wrote everything. Measured cost: 69 tool
calls in 2400 s = 34.8 s per tool call (Run 1 measured ~22 s; the
reading-heavy mission with large tool results is slower than the estimate
the budget was built on).

Harness fixes named, not implemented (out of this run's scope): (a) the
brief forces a manifest checkpoint after every claim or at most every 5 -
no batching; (b) the budget is derived from the measured cost (~35 s/call),
not from Run 1's 22 s; (c) optionally, the assertion side records "
substantively complete, declaration cut" when the manifest is complete at
timeout instead of a bare M3 FAIL (the run's audit-adjudication.md does this
by hand).

Severity: harness (doc-class). Disposition: deferred. Named trigger: the Run
3 (Wielder) harness authorship - carry the checkpoint rule and the 35 s/call
estimate into it.

## F50 - the persona-4 audit flagged 6 lines, all false positives or benign; two heuristic warts named (Formalist, run 20261218-162225; harness observation)

Captured from the run record (assertion A7 FAIL; full adjudication in
`uat/reports/persona-runs/20261218-162225/audit-adjudication.md`, which reads
every flagged call in full).

The machine audit scanned 69 tool calls and flagged 6: (1) an `ls .../notes/`
directory listing - explicitly permitted by the brief's own "listing a
directory to find something is fine"; (2-3) the worktree-write redirect
heuristic matching the `>` of awk's `i>=NR-4` comparison and of an ASCII
arrow `string->Expr` inside an echo label; (4) the forbidden-path scan
matching `notes/…` inside a quoted gate command in the report text; (5-6) the
forbidden-path scan matching `uat/reports` and `formal/lean/audit` inside the
report's compliance paragraph that NAMES those paths to declare them unread.

Verdict: zero real violations - no forbidden file content read, no worktree
write (L1 confirms pre/post git status identical), no real-hub reach (the
runner also exports the dead origin for the whole run). The audit's design
("a signal, not a verdict - a human reads every flag") handled exactly what
it was built for.

Two heuristic warts named for the backlog, not fixed (out of this run's
scope): the redirect heuristic should not match `>` followed by `=` or by a
non-path token inside single quotes; the forbidden-path scan could skip
quoted report text. Both are signal-preserving (over-flagging, the safe
direction).

Severity: harness (doc-class). Disposition: deferred. Named trigger: the Run
3 (Wielder) harness authorship, or the next audit-transcript change.

## F51 - the origin table in compilation_pipeline.md names variants the shipped `Origin` type does not have (delegate A' doc sweep, 2026-12-18; DOC bug)

Captured while sweeping every `loam/source` citation in `guides/` for the F47 pattern note
(the P4.9 recurrence check). The origin table in `guides/compilation_pipeline.md` section 2
lists `Disk(path)`, `Inline`, `Pipe`, `Repl` and `Content(cid)`/`Release(package, version,
cid)`. The shipped type at `languages/gmo/packages/touch_grass/src/touch_grass/source.gleam:31-36` has
exactly four variants: `Inline`, `Content(cid)`, `Release(package, version, cid)`,
`Host(path)`.

So `Disk(path)` is a stale name for `Host(path)` - the table's meaning column still describes
`Host` correctly (relative paths resolve against its directory, via `base`) - and `Pipe`
(stdin) and `Repl` (shell) name variants that do not exist: stdin is an `Input`
(`Input.Stdin`, touch_grass/source.gleam:20), not an origin. What origin the CLI assigns a
stdin or shell session was not established during this sweep; the table needs that check
before it can be rewritten honestly, which is why it is not fixed here.

The loam/source sweep itself is clean after the A' pass: the only remaining `loam/source.gleam`
citations name what genuinely lives there (`read_input`, `resolve_filepath`).

Severity: friction - a reader chasing `Disk`/`Pipe`/`Repl` in the source finds nothing.
Disposition: fix - DOC. Named trigger: the next guides consistency pass, or the first reader
who cannot map the table to `Origin`.

## F52 - guides/packages.md says `cultivar resolve` does not make `@name` resolve; it does (Wielder, run 20261218-191604; DOC bug)

Captured from the run record (`uat/reports/persona-runs/20261218-191604/`,
report.md finding F1; full evidence in the record's `evidence/` tree).

The "What lands" paragraph for first contact (guides/packages.md, ~:268-278)
says: "What does not land: a record-registry entry - `@hello` in a program
still rides the lockfile, record-registry and hub ladder at the top of this
page, so an app that imports the cultivar by name still lands a bundle with
`eyg add`". The run contradicts it: after `cultivar resolve --directory
<anchor> --fingerprint <keyid>` in a fresh subscriber HOME with no `eyg add`
ever run there, a consumer file whose only reference is
`@wl_uat3_20261218191604` ran offline (dead origin, assertion W2: exit 0,
output RENT 135000 / FORMAT $1350.00 / DOLLARS 4500). The resolve landed
`records/<name>.json`, `names/<name>.json` and `record-blocks/<cid>` in the
subscriber HOME alongside the module block. The persona's ladder probe:
moving `names/<name>.json` aside did not break the run either (restored
afterwards) - the record-tier landing carries `@name` resolution without the
bundle track.

The product over-delivers; the guide under-promises. The paragraph tells a
developer they must still `eyg add` a bundle to consume by name, while the
product resolves the name from the record-tier landing. Not fixed here: the
paragraph is load-bearing prose (it also describes the `eyg add` bundle
track, which is real) and the rewrite needs the same verification discipline
as F47/F48 - which mechanism answers (`records/` vs `names/` vs block store)
is not yet pinned down by a test.

Severity: friction - a developer following the guide does unnecessary work
(an `eyg add` they do not need). Disposition: fix - DOC. Named trigger: the
next guides consistency pass, or the first developer who runs an `eyg add`
the guide told them to run and finds the product already resolves the name.

## F53 - the audit's `sed -i` rule over-flags: it fires without checking the target, against its own docstring (Wielder, run 20261218-191604; harness observation)

Captured from the run record (`assertions-detail.log` lines 19177, 41974;
full adjudication in `uat/reports/persona-runs/20261218-191604/audit-adjudication.md`,
which reads both flagged calls in full).

`worktree_write()` in `uat/harness/audit_transcript.py` fires "sed -i edits
in place, worktree named" whenever a command contains `sed -i` AND names the
worktree anywhere - it does not resolve the `sed -i` target. Both Run 3
flags are false positives of this: the `sed -i` targets were
`$SUB/consume.eyg` and `$W/s6live.eyg` (both under `/tmp`), and the worktree
path appeared only as the `CLI=` variable naming the built binary. The rule
contradicts its own docstring ("mkdir/touch/tee/sed -i targeting the
worktree"): the mkdir/touch/tee rules DO check operands via `_operands_after`
+ `startswith(WORKTREE)`; only `sed -i` does not. Third wart of the F50
over-flagging class (F50 named the `>=`/`->` redirect matches and the
quoted-text forbidden-path matches).

Not fixed mid-recording: changing the audit tool between runs would make the
record's machine result incomparable with the next run's (persona-4
precedent: hand adjudication, tool unchanged). Both flags were adjudicated
FALSE POSITIVE in the record's `audit-adjudication.md`; the run is recorded
as clean on the worktree-write rule.

Severity: harness (doc-class) - over-flagging, the safe direction; a human
read every flag, as the design intends. Disposition: deferred. Named trigger:
the next audit-transcript change. Fix shape: resolve the `sed -i` operands
(expand `$W`/`$SUB` where the command defines them, as the redirect rule
does for relative targets) and check them against the worktree, matching the
mkdir/touch/tee treatment; re-prove the default profile's invariance after
the change (the F50 commit's invariance proof is the template).
