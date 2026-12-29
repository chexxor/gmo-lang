# Persona 4 - docs-vs-CLI reviewer

- Date: 2026-12-17
- Worktree: `/home/chexxor/Git/eyg-pkg-mgr`, branch `feat/package-manager`, HEAD `d9cfbcc4715fd434e618d5882bae575878caf318`
- CLI identity: `/home/chexxor/Git/eyg-pkg-mgr/packages/gleam_cli/dist/eyg-pkg-mgr version` → `eyg "dev"` (binary mtime 2026-12-17 02:18)
- HOME for every run: `/tmp/eyg-uat-persona-4`; `EYG_ORIGIN=http://127.0.0.1:1` on every invocation, so nothing reached the real hub. One `share` and one `fetch` did attempt the network and died on ECONNREFUSED to 127.0.0.1:1, as designed.

**Environment note that conditions every row below.** The worktree carries uncommitted changes (70 modified files, made 04:21-04:22, after the binary was built at 02:18): `args.gleam` (help-text rename `record`→`package`, `pack`→`bundle`, `package resolve` added to help and to `record_usage`), `resolve.gleam` (the F4 summary wording), `guides/syntax.md` (the trailing-comma rule), `guides/cli.md` (`pack`→`bundle`), `guides/packages.md` (the witness-tier wording), plus `docs/world/` refreshes. The guides audited here are the **working-tree** versions; the binary is the **committed-state** build. Where the two disagree, the row says which artifact shows what.

## Mission

Compare what the repository claims the CLI does against what the CLI actually does, and produce a drift table. Re-verify every entry of the existing findings log (`uat/reports/findings.md`, F1-F5) before listing it, and look for drift the log does not yet have. Specifically: capture the top-level help and every command/group usage line and compare against the guides; check every command, subcommand and flag named by the package-related guides (`packages.md`, `publishing_modules.md`, `managing_signatories.md`, `name_resolution.md`, `running_name_services.md`, `key_custody.md`, `consuming_shared_modules.md`, `cli.md`) against the real binary, running at least the usage-level invocation of each; check the syntax guide's literal claims against the parser via `eval`/`check`/`parse`; one row per claim with verdict DRIFT / ACCURATE / UNVERIFIABLE. Observe only - no fixes, no worktree edits beyond this report.

## Drift table

Verdicts are against `$CLI` (the dist binary) and the working-tree guides. "worktree-fix" means the fix exists uncommitted in the tree but the binary predates it.

### Top-level help surface

| # | Claim (source) | Actual CLI behaviour | Verdict |
| --- | --- | --- | --- |
| H1 | Help names `record init/publish/show` | `eyg record` → `error: no such file: .../record`; the live commands are `eyg package init/publish/show`. worktree-fix: args.gleam help text renamed, uncommitted | DRIFT (F1 re-confirmed) |
| H2 | Help names `pack --entry <ref> --out <file>` | `eyg pack` → `error: no such file: .../pack`; live command is `eyg bundle`. worktree-fix (same uncommitted diff) | DRIFT (F1 re-confirmed) |
| H3 | (help never names `package`, `bundle`, `package resolve`) | All three exist and dispatch (`eyg package` → group usage; `eyg bundle` → usage; `eyg package resolve` → its own usage) | DRIFT (commands exist, help never names them) |
| H4 | Help: `--format` "goes first or straight after the command" | Rejected straight after `package`, `trust`, `gc`, `attest`, `blame`, `rebuild` (six words missing from the parser's `commands` list); accepted first and after the other 23 | DRIFT (new) |
| H5 | (help omits `--contract`, `--ffi`, `--certificate`) | All three are real global flags, pulled out of argv anywhere before dispatch (`take_declared`, args.gleam:128-172); `eyg add --contract` alone gives a proper usage error; absent from help in binary **and** in the uncommitted help source | DRIFT (new) |
| H6 | Help `lock --verify` and `lock --merge` lines | Both exist and work (verified below); the `eyg lock` **group** usage line (`usage: eyg lock <file> \| -c <code> \| - [--verify]`) omits `--merge`, still so in the worktree source (args.gleam:1250) | DRIFT (new, wart - same class as F2) |
| H7 | Help line `script -c, --code <code>` | Description ("run a script from inline source") renders on the wrong line under the binary; cosmetic; also unfixed in the worktree help source | DRIFT (wart, cosmetic) |

### guides/cli.md

| # | Claim | Actual | Verdict |
| --- | --- | --- | --- |
| C1 | "`eyg help` lists every command and flag" | `--contract`, `--ffi`, `--certificate` missing (H5); `package`/`bundle`/`resolve` missing or dead-named (H1-H3) | DRIFT |
| C2 | "`--format` ... goes first or straight after the command word" | False for six command words (H4) | DRIFT |
| C3 | stdout carries what the command produced; stderr the report; failing command prints nothing on stdout | `check -c 'missing_thing' 2>/dev/null` → empty, exit 1; `1>/dev/null` → report on stderr | ACCURATE |
| C4 | Exit status is the failure signal; "`eyg script` is the exception: it exits with the program's own integer" | `eyg script -c '{script: (_) -> { 3 }}'` → exit 3; failing script → exit 1 | ACCURATE |
| C5 | Machine-form JSON transcripts (parse error for `let x 5`; emoji example span `[20,35]`, line 1 column 16; text-form caret block) | Byte-for-byte match, including the emoji span and the `stage`/`severity`/`sites` fields | ACCURATE |
| C6 | Corpus and test files named (`error_corpus_test.gleam`, `machine_form_test.gleam`, `diagnostic_test.gleam`, `spec/error_corpus/`) | All exist | ACCURATE |

### guides/packages.md

| # | Claim | Actual | Verdict |
| --- | --- | --- | --- |
| P1 | Reference forms `#cid`, `@name`, `@name:3`, `@name:3:cid`, relative import | All parse (`parse -c`); pinned form without `#` is the accepted spelling; `#` inside the pinned form is refused as an invalid CID | ACCURATE |
| P2 | Ladder: lockfile → record registry → hub; offline once a bundle is added | End-to-end in /tmp: bundled `"hello from persona 4"`, `add --as p4hello`, then `eval app/main.eyg` containing `@p4hello` → prints the value with the hub refused | ACCURATE |
| P3 | `eyg cid` prints the root CID, same number bundle reports, nothing uploaded | Same CID as the bundle run; no network | ACCURATE |
| P4 | `eyg bundle --entry ... --out ...` prints the root CID; entry is a file, `-`, `#<cid>` or `@<pkg>` | Verified run; entry forms in `pack_entry` (args.gleam:789-801) | ACCURATE |
| P5 | `--classes <table>` on bundle packs the resolved selection | Flag present in bundle usage and top-level help | ACCURATE |
| P6 | `eyg add <file> [--as <name>]`; without `--as` the name is the file stem | Usage verified; `--as` verified end-to-end | ACCURATE |
| P7 | add report: derived name split, contract line, "declared effects (under your declarations)" label, attestation count line | End-to-end add printed exactly: `requires (derived from 1 block):`, `builtins: none`, `host grants needed: none`, `contract: none reachable - the checker's default table`, `declared effects (under your declarations): none`, `attestations in the local store: none` | ACCURATE |
| P8 | `--contract <file\|cid>` on add; ladder override → `$EYG_BUILTINS` → `spec/builtins.json`; CID form refuses an uncarried CID | Flag consumed globally (verified: `add <bundle> --as x --contract ./spec/builtins.json` reaches the bundle read); ladder in `contract.gleam:212-233`; note the flag is absent from help (H5) | ACCURATE |
| P9 | Unkeyed add never overwrites: adding the same file twice is a refusal | Second add → `a record for `p4hello` already exists; an unkeyed add never overwrites a record` | ACCURATE |
| P10 | `eyg lock` writes `eyg.lock` beside the source, spec `eyg/lock/1`, provenance `"local"` or `"hub"`; whole-or-nothing | Verified: lockfile written with `"record":"local"`; unresolved-name refusal is code-documented (nothing written) | ACCURATE |
| P11 | `eyg lock --verify` fails on drift/missing/stale | Verify pass on the fresh lockfile → "is current", exit 0 | ACCURATE |
| P12 | `eyg lock --merge <base> <ours> <theirs>` unions by name into `<ours>`; same-name-different-CID conflict named, exit non-zero | Union verified; conflict → `the lockfiles disagree about alpha; resolve the pins by hand`, exit 1 | ACCURATE |
| P13 | `eyg fetch <bare-cid>` prints the block; `#<cid>` is an input form, fetch takes the CID alone | Dispatch `["fetch", cid]`; run against refused origin → `no origin served the module ... http://127.0.0.1:1` | ACCURATE |
| P14 | `check --offline`, `compile --offline`, `compile --refs <file>` | All three verified: `check --offline app/main.eyg` → String; `compile --offline` → JS; `compile --refs refs.json hello.eyg` → JS | ACCURATE |
| P15 | `eyg package resolve <name> --anchor <origin> (--fingerprint <fp> \| --key <pubkey>) [--force]`; refuses both forms, refuses neither, refuses no-anchor | All three refusals verified verbatim (`--fingerprint and --key are alternatives; give one or the other`; `resolve needs the key, one way or another...`; `resolve needs an anchor...`) | ACCURATE |
| P16 | `EYG_ORIGIN` (default https://eyg.run), `EYG_ORIGINS` fallbacks | Top-level help and `config.gleam:56-59` match | ACCURATE |
| P17 | "there is no `eyg upgrade` command today; the mechanism is the format and the library, and this page will carry the command when it exists" (final section) | `eyg upgrade` **exists**: group usage line captured, dispatch `["upgrade", ..rest]`, `--iface` form refused with its own usage; and packages.md itself says earlier "wired into `eyg upgrade`" twice | DRIFT (new, internal contradiction) |
| P18 | Qualified names do not parse: `@alice/hello`, `@hello.alice.net`, `@ed25519:<hash>/hello` | All three refused by the parser (`invalid character '/'`, `unexpected end of input`, etc.) | ACCURATE |
| P19 | `eyg elaborate` is the class pass on this branch; `--classes` is a synonym of `--table` for elaborate | Usage verified; synonym mapping in `take_classes` (args.gleam:183-195) | ACCURATE |

### guides/publishing_modules.md

| # | Claim | Actual | Verdict |
| --- | --- | --- | --- |
| B1 | `eyg publish <pkg> <file>` is the hub upload; `eyg package publish` is not an alias | Dispatch differs (`["publish", package, file]` vs `["package", ..rest]`); a 5-word `publish --signatory ...` falls through to file handling, confirming they are distinct | ACCURATE |
| B2 | Signatory check at `publish.gleam:18-32` (exactly one local signatory) | Verified: the cited lines carry the exactly-one check and both refusal messages | ACCURATE |
| B3 | `share.gleam:30-40` parse, `:50-56` bundle, `:103-146` relative rewrite, `:165-189` pin | All four ranges land on the described code (parse call at :39, `load` at :55, Relative branch in `do_load`, `pin_k` at :172) | ACCURATE |
| B4 | `source.parse_input` cited at `languages/gmo/packages/loam/src/loam/source.gleam:64-68` | That file is 39 lines and has no `parse_input`; the function lives at `languages/gmo/packages/touch_grass/src/touch_grass/source.gleam:203` | DRIFT (new, dead citation) |
| B5 | "the prebuilt `eyg v0.1.0` binary has no class pass" | Host binary `/home/chexxor/.local/bin/eyg` reports `eyg dev` (not v0.1.0); the no-class-pass half holds - its help has no `elaborate`/`--classes` | DRIFT (new, stale version pin; capability claim accurate) |
| B6 | Hub gate: `infer.pure()` per module, `422 "unsound"`; cited `controller.gleam:65-118` | `process_bundle` → `check_all` → `api_reason(422, "unsound")` verified at the cited range | ACCURATE (code-level; no hub run here) |
| B7 | "There is no `install` command" | `eyg install` → `no such file: .../install` | ACCURATE |
| B8 | Hub routes: `GET /modules/<cid>`, `GET /packages/pull`, no search, no per-CID release route; cited `router.gleam:13-42` | Route table verified; a `GET /packages/<name>/owner` also exists but carries no module content | ACCURATE |
| B9 | Store-first resolution, corrupt block is an error; cited `execute.gleam:365-386` | `lookup_reference` verified at the cited range | ACCURATE |
| B10 | Migration file for "hub stores no documentation" | `languages/gmo/packages/hub/priv/migrations/20260401191017-create_module_table.sql` exists | ACCURATE |
| B11 | "The repository's own gate is `eyg script entry.eyg` ... runs every suite in `eyg_packages/`" | 12 package directories, 12 imports in entry.eyg - "every" holds; the suite itself needs `@standard`/`@aok` in the block store (test HOME empty → `package undefined: @standard`), so the run is environment-dependent | ACCURATE (shape) / UNVERIFIABLE (full run in this sandbox) |
| B12 | Dialect split: run/eval/check/compile/parse opt-in; share/publish default; cited `opt_in.gleam:31-42` | `blocks()` at opt_in.gleam:35-37; `parse_input` default-false verified in touch_grass source | ACCURATE |

### guides/managing_signatories.md

| # | Claim | Actual | Verdict |
| --- | --- | --- | --- |
| S1 | `eyg signatory initial <name>`, `list`, `show <name>` | All three usage-level invocations verified (`initial` with no name prints the group usage; `list` on a fresh HOME → "No local signatories."; `show nobody` → credential error) | ACCURATE |
| S2 | Storage: `${XDG_CONFIG_HOME:-$HOME/.config}/eyg/signatories/` etc. | `os.gleam` (XDG/APPDATA/Library paths) + `store.gleam:148-151` (`config_dir <> "/eyg/signatories/"`) | ACCURATE (Linux path; macOS/Windows not runnable here) |
| S3 | "There is currently no flag to select among multiple signatories" | `eyg publish --signatory me pkg file.eyg` is not parsed as such - it falls through to `no such file: .../publish` | ACCURATE (no flag exists; failure mode is confusing - see observation O2) |
| S4 | "Creation requires the hub to be available. If submission fails, no local signatory is saved." | Code-level: submission precedes the local write; not runnable here (hub refused) | UNVERIFIABLE (sandbox) / code-consistent |
| S5 | "The current CLI chooses a signatory implicitly:" | The sentence dangles - a colon with nothing after it, then a paragraph break | DRIFT (new, wart - broken text) |

### guides/name_resolution.md

| # | Claim | Actual | Verdict |
| --- | --- | --- | --- |
| N1 | `eyg package init <name>` flag list (`--key`, `--release`, `--latest`, `--anchor`, `--token-env`, `--gateway`, `--domain`, `--witness`) | Exact match with the captured group usage line | ACCURATE |
| N2 | Qualified names do not parse (same claim as P18) | Verified | ACCURATE |
| N3 | resolve display: name, source, record CID + seq, key id, module CID | `first_contact_summary` (resolve.gleam:460-480) prints exactly those fields; the worktree changes the closing "pinned:" line (F4 fix, uncommitted) | ACCURATE (code-level; ceremony not re-run) |
| N4 | `eyg trust <name> <pubkey> --from <origin> [--anchor ...]`; `trust list` | Usage verified; `trust list` on fresh HOME → "no trusted keys yet; ..." | ACCURATE |
| N5 | `eyg upgrade` re-resolves a pinned name through the trust path | Usage line and dispatch verified; behaviour is anchor-track territory | ACCURATE (usage-level) |
| N6 | Pre-sign validation of gateways (strict https + probe), domain shape, witness file | `record.gleam:105-107` ("validated before anything is signed") and the flag parsers | ACCURATE (code-level) |
| N7 | `.ai-work/` research citations (response-9, -10, roadmap) | All three files exist in the worktree | ACCURATE |

### guides/running_name_services.md

| # | Claim | Actual | Verdict |
| --- | --- | --- | --- |
| R1 | "no standalone resolver daemon and no `eyg resolve` command to deploy" | `eyg resolve` → `no such file: .../resolve` (not a command; the command is `eyg package resolve`) | ACCURATE |
| R2 | `eyg upgrade <name> <src>` / `eyg upgrade <src>` wired paths | Group usage verified (both forms named) | ACCURATE |
| R3 | `--witness <file>` on `eyg package init\|publish` | Flag present in both usage lines | ACCURATE |
| R4 | Well-known paths (`/.well-known/eyg/<name>`, `/records/<cid>`, `/keys/<keyid>`, `/modules/<cid>`) | Cited in `well_known.gleam`/resolve code; fixture anchor under `uat/anchor/www/` uses the same paths | ACCURATE (code-level) |
| R5 | Failure-taxonomy refusal wording | Behavioural; covered by `uat/reports/anchor-track.md` in a prior session, not re-run here | UNVERIFIABLE (this session) |

### guides/key_custody.md

| # | Claim | Actual | Verdict |
| --- | --- | --- | --- |
| K1 | `loam/ns_record.gleam` `verify_envelope` | Exists (ns_record.gleam:192) | ACCURATE |
| K2 | `loam/anchor.gleam` `pointer_names_a_live_key` | Exists (anchor.gleam:261) | ACCURATE |
| K3 | `spec/ns_format.md` "Extension rule" | Exists (ns_format.md:309) | ACCURATE |

### guides/consuming_shared_modules.md

| # | Claim | Actual | Verdict |
| --- | --- | --- | --- |
| D1 | Five reference forms table | Parse-verified as P1; `@standard`/`@standard:3` named as latest-release conveniences | ACCURATE |
| D2 | `eyg fetch <cid>`, `eyg check -c '#<cid>'`, `eyg eval -c '#<cid>'` forms | fetch verified; `#<cid>` accepted by check/eval per dispatch (`["#" <> _]` forms) and top-level help | ACCURATE |
| D3 | "Dependencies are frozen at publish time" citing `share.gleam:165-189` | `pin_k` verified at the cited range | ACCURATE |
| D4 | CID is sha2-256 of the DAG-CBOR encoding; cited `cid.gleam:8-22` | Verified | ACCURATE |
| D5 | Hub does not accept republishing under the same address; cited `tree.gleam:49` | Comment at tree.gleam:49 says exactly that | ACCURATE |
| D6 | "no search route, only `GET /modules/<cid>` and `GET /packages/pull`" | Router table verified (B8) | ACCURATE |
| D7 | `eyg publish <package> <file>` fix path | Command exists (B1) | ACCURATE |

### guides/syntax.md

| # | Claim | Actual | Verdict |
| --- | --- | --- | --- |
| Y1 | Trailing comma: allowed in list literals and record literals, refused in call argument lists | All three verified: `[1, 2, 3,]` → `[1, 2, 3]`; `{a: 1, b: 2,}` → record; `add(1, 2,)` → `unexpected `)``. Working-tree text documents all three (uncommitted); the text committed at HEAD documents lists only (F3) | ACCURATE (worktree text + parser); F3's doc gap is fixed in the worktree, uncommitted |
| Y2 | "`{..record}` on its own parses and evaluates to `record` unchanged" | Fails: `unexpected `..` at position 16; still open: the record opened at position 15`. (`{age: 31, ..person}` works; `{new_field: 1, ..person}` fails on the missing field as documented) | DRIFT (new) |
| Y3 | "Vacant: the parser produces `Vacant` when a `let` binding is the last line of a block with no following expression" | True only for block parsing - `block_from_string`, used by `shell` and `tui` only. A program (file, `-c`, stdin) ending in `let x = 5` or `extern ...` fails with `unexpected end of input`; the expression entry has no Vacant fallback (parser.gleam:337-372 vs :210-275) | DRIFT (new, misleading generalisation) |
| Y4 | Let in expression position: `let x = 5 x` | Parses and evaluates | ACCURATE |
| Y5 | Destructuring: rename, field-omit, empty pattern | All three verified (`"Bob"`, `1`, shorthand) | ACCURATE |
| Y6 | Record update overwrite + "a named field must already exist" | Verified both ways | ACCURATE |
| Y7 | List spread `[1, ..rest]` | `[1, 2, 3]` | ACCURATE |
| Y8 | Zero-argument functions are incorrect | `() -> { 1 }` refused | ACCURATE |
| Y9 | Curried multi-arg functions; `f(a, b)` sugar | `(x, y) -> { x }` checks as `(?, ?) -> ?` | ACCURATE |
| Y10 | Infix: `infixl`/`infixr`/`infix`, required precedence, `let infix = 5` still binds `infix` | All verified (`10 subtract 3` → 7; `1 add 2 mul 3` → 7 at 5/7; `let infix = 5 infix` → 5) | ACCURATE |
| Y11 | Match: inline form, function form, else branch `\| (_)` | All verified (42, 5) | ACCURATE |
| Y12 | `"""` blocks are opt-in via `--classes`; without the flag three quotes are not a block | Both ways verified (`--classes -` with `[]` from stdin → `"select 1"`) | ACCURATE |
| Y13 | `todo`/`extern` desugar to Vacant; running one fails "tried to run a todo" | Verified verbatim | ACCURATE |
| Y14 | Unbound lowercase identifier is an error (`variable undefined`) | `eval -c 'counter1'` → `variable undefined: counter1`. (`check` words it `missing variable 'x'` - see observation O1) | ACCURATE (eval) |
| Y15 | `!list_pop` returns `Ok({head, tail})`; `!int_compare` returns `Lt/Eq/Gt` | Both verified | ACCURATE |
| Y16 | "bare statements (without a `let`) are not support." (line 30) | Typo: "support" for "supported" | DRIFT (wart) |
| Y17 | Comments, string escapes, negative integers, tags, `perform`/`handle`, node-paths pointer | Not individually re-run this session except through the examples above; no contrary evidence found | UNVERIFIABLE (not sampled) |

### Findings log entries (re-verification status)

| Log entry | Re-verified this session? | Status |
| --- | --- | --- |
| F1 (help names dead commands) | Yes - H1-H3 | Re-confirmed in the binary; fix present uncommitted in the worktree (args.gleam help text, guides/cli.md) |
| F2 (package usage omits resolve) | Yes - H3 | Re-confirmed in the binary (3-clause usage); fix present uncommitted (record_usage 4th clause, args.gleam:918) |
| F3 (trailing comma half-documented) | Yes - Y1 | Behaviour re-confirmed (list/record yes, call no); the documentation fix is present uncommitted in guides/syntax.md - the committed HEAD text still has the gap |
| F4 (resolve summary overstates offline) | Partially | The binary still carries the old line (`resolve offline through the witness tier`, grep-confirmed); the fix is uncommitted in resolve.gleam **and** guides/packages.md. The behavioural half (ceremony refuses with an unreachable anchor) belongs to anchor-track and was not re-run |
| F5 (anchor-resolved name not consumable) | No | Needs the fixture anchor plus a signatory (hub); not re-runnable in this sandbox. Left as-is in the log |

## Findings

**P4.1 (F1 re-confirmed) - top-level help names two dead commands and never names two live ones.**
`guides/`-facing surface: top-level help. Claim: `record init/publish/show` and `pack` exist. Actual: `eyg record` and `eyg pack` fall through to file-path handling (`error: no such file`); the live commands are `eyg package` and `eyg bundle`, and `eyg package resolve` is never named anywhere. The fix exists uncommitted in `languages/gmo/packages/gleam_cli/src/eyg/cli/args.gleam` (help text) and `guides/cli.md` (`pack`→`bundle`), written 04:22, after the binary was built at 02:18. Severity: friction. Disposition: **fix** - commit the worktree changes and rebuild `dist/eyg-pkg-mgr`; the in-scope task-guides-sync work already contains the text.

**P4.2 (F2 re-confirmed) - `eyg package` group usage omits `resolve`.**
Claim (implicit in the usage line): the group is init/publish/show. Actual: `resolve` is a fourth subcommand with its own correct usage; the binary's group usage lists three. The worktree source adds the fourth clause to `record_usage` (args.gleam:918, uncommitted). Severity: friction. Disposition: **fix** - same commit/rebuild as P4.1.

**P4.3 (F3 re-confirmed) - trailing-comma rule: parser behaviour and worktree text agree; committed text does not.**
Claim: syntax guide on trailing commas. Actual parser: list yes, record yes, call no (`unexpected `)``). The worktree's `guides/syntax.md` documents all three in both the Calling Functions and Lists sections; the text committed at HEAD documents lists only. Severity: friction (at HEAD). Disposition: **fix** - commit the syntax.md change already in the worktree.

**P4.4 (new) - `--format` straight after six commands is refused, contrary to the stated rule.**
Claim: `guides/cli.md` and the top-level help - "`--format` goes first or straight after the command". Actual: `eyg package --format json show`, `eyg trust --format json list`, `eyg gc --format json`, `eyg attest --format json`, `eyg blame --format json`, `eyg rebuild --format json` all fail with the flag-usage message, because the parser's `commands` list (args.gleam:245-249) omits `package`, `attest`, `blame`, `gc`, `trust`, `rebuild`. The first-position form works for all six. Severity: friction. Disposition: **fix** - add the six words to the `commands` constant (a one-line parser change, in scope for the same CLI fix pass); not a docs fix, since the docs state the rule the code breaks.

**P4.5 (new) - three global flags exist that help never names.**
Claim: `guides/cli.md` - "`eyg help` lists every command and flag". Actual: `--contract <file|cid>`, `--ffi <module.mjs>`, `--certificate <file>` are real, documented in `guides/packages.md` (for `add`), pulled out of argv anywhere before dispatch (`take_declared`, args.gleam:128-172), and absent from the top-level help in both the binary and the uncommitted help source. Severity: friction. Disposition: **fix** - name the three flags in the help text (diagnostics/environment section is the natural home); packages.md already documents their semantics.

**P4.6 (new) - packages.md says `eyg upgrade` does not exist; it does, and the guide contradicts itself.**
Claim: `guides/packages.md` final section - "there is no `eyg upgrade` command today; the mechanism is the format and the library, and this page will carry the command when it exists." Actual: `eyg upgrade` dispatches (`upgrade_args`), prints a three-form group usage (`<name> <src>`, `<src>`, `--iface <cid>`), is named in the top-level help, and packages.md itself says twice earlier that the anchor machinery is "wired into `eyg upgrade`". The true statement is narrower: the *interface-accepts upgrade rule* (version B) has no command; the re-resolving upgrade command does. Severity: friction (a reader meets the command in help and usage before the guide denies it). Disposition: **fix** - rewrite the sentence to say the accepts-rule is not wired, not that the command is absent.

**P4.7 (new) - syntax.md claims `{..record}` parses on its own; it does not.**
Claim: `guides/syntax.md`, Record Update - "`{..record}` on its own parses and evaluates to `record` unchanged". Actual: `eyg eval -c 'let r = {a: 1} {..r}'` → `error: unexpected `..` at position 16; still open: the record opened at position 15`. The guide's follow-on advice ("write `record` directly") is sound; only the parse claim is false. Severity: friction. Disposition: **fix** - delete or correct the claim in the guide (the parser refusing a no-op spread is defensible; the guide teaching it parses is not).

**P4.8 (new) - the Vacant/last-`let` rule is shell-only, but the syntax guide states it as a language rule.**
Claim: `guides/syntax.md`, Vacant - "The parser produces `Vacant` when a `let` binding is the last line of a block with no following expression". Actual: that fallback exists only in the block parser (`do_block` → `block_from_string`), which the CLI uses only for `shell` and `tui` input. A program - file, `-c` or stdin - whose last statement is `let x = 5` (or `extern ...`) fails with `unexpected end of input` (`parser.expression`, args-side entry, has no fallback). A reader who follows the guide writes a trailing `let` into a program and gets a parse error the guide never predicted. Severity: friction. Disposition: **fix** - scope the claim to shell input, or state that a program must end with an expression.

**P4.9 (new) - publishing_modules.md cites a `parse_input` that is not in the cited file.**
Claim: "`share` and `publish` ... call `source.parse_input`, which is the default dialect (`languages/gmo/packages/loam/src/loam/source.gleam:64-68`)". Actual: that file is 39 lines and contains no `parse_input`; the function is `languages/gmo/packages/touch_grass/src/touch_grass/source.gleam:203` (default `blocks: False` confirmed at `parse` :60-65). Severity: wart (a maintainer following the citation lands in the wrong file). Disposition: **fix** - correct the path; the behavioural claim itself is accurate.

**P4.10 (new) - "the prebuilt `eyg v0.1.0` binary" is stale on this host.**
Claim: `guides/publishing_modules.md` - the prebuilt v0.1.0 binary has no class pass. Actual: `/home/chexxor/.local/bin/eyg` reports `eyg dev` and its help has no `elaborate`/`--classes`, so the capability claim holds but the version pin no longer matches the binary it describes (the host binary tracks the shared checkout's branch). Severity: wart. Disposition: **defer-with-named-trigger** - re-pin the version string the next time the shared checkout's binary changes meaningfully; or drop the version and say "the prebuilt binary".

**P4.11 (new) - the `eyg lock` group usage omits `--merge`.**
Claim (implicit): the group is `<file> | -c | - | [--verify]`. Actual: `--merge <base> <ours> <theirs>` is real (verified: union into `<ours>`, conflict named, exit 1) and is named in the top-level help, but absent from the group usage line (`lock_usage`, args.gleam:1250) - still absent in the uncommitted worktree source. Same class as F2. Severity: wart. Disposition: **fix** - one-line usage-string change in the same CLI fix pass.

**P4.12 (new) - managing_signatories.md has a sentence with no end.**
"The current CLI chooses a signatory implicitly:" is followed by a blank line and then "There is currently no flag to select among multiple signatories." The colon promises content that never arrives. Severity: wart. Disposition: **fix** - complete or delete the sentence in the same docs pass.

**P4.13 (new) - syntax.md typo: "bare statements (without a `let`) are not support." (line 30).** Severity: wart. Disposition: **fix** - "supported".

**P4.14 (meta) - the audit artifact predates the tree it should represent.**
The dist binary (02:18) was built before the uncommitted F1/F2/F4 fixes (04:21-04:22) landed, so every help/usage-level DRIFT row above is a behaviour of the stale binary, while the guides audited are the newer worktree texts. The fixes are real but uncommitted and unbuilt. Severity: friction for anyone auditing or demoing this worktree. Disposition: **escalate** to the operator - commit the worktree changes (they are the task-guides-sync fixes the findings log already names) and rebuild `dist/eyg-pkg-mgr`, then re-run the help/usage rows of this table as the regression check.

## What worked well

- The CLI's refusal wording is excellent and consistently matches the guides' prose: the three `package resolve` key-form refusals, the double-add refusal, the lock-merge conflict, the `--contract`-needs-a-value message, and the `--format` placement message all read like the guides describe them, which is what made the few genuine drifts stand out.
- The diagnostic machine form is exactly as documented: the two JSON transcripts in `cli.md` reproduce byte-for-byte, including byte-span/character-column mapping on multi-byte emoji, and `stage: host` with empty `sites` for boundary failures.
- The content-addressed loop works offline end to end: bundle → add → lock → `@name` eval, all with the hub refused, in five seconds, with the add report matching `packages.md` line for line - the guide's central promise ("once a bundle is added, resolution never needs the network again") is literally true on this binary.
- Code citations in the guides are overwhelmingly accurate: of ~25 file:line citations checked across `publishing_modules.md`, `consuming_shared_modules.md` and `name_resolution.md`, all but one (P4.9) land on the code they describe.
- The existing findings log (F1-F5) is trustworthy: every entry re-verified here behaved as logged, and the worktree already carries in-progress fixes for F1-F4 - the previous session's work is sound, it just has not been committed or built into the binary.