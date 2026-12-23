---
name: Command reference
description: Every eyg command, flag and input form, generated from the CLI's own help text - the page that cannot drift from the binary.
group: Tooling
order: 270
---

# Command reference

This page exists because `eyg --help` is the only place that lists every
command, and a hand-written copy of it drifts the moment a flag is added.
This page is generated from `pub const help_text` in
`packages/gleam_cli/src/eyg/cli/args.gleam` - the exact string the binary
prints - by `scripts/gen-commands.mjs`. Regenerate with
`node scripts/gen-commands.mjs`; `bin/agent/audit.sh` fails when the
committed page differs from what the source would generate.

Links below are relative file paths, so they resolve both on the website
(slug = frontmatter `name`) and when reading the tree directly.

For how diagnostics travel on the failure channel, see
[The `eyg` command line](./cli.md). For the package commands in
practice, see [Cultivars and names](./packages.md). For extern answers,
see [Externs](../build/extern.md).

## Where each command is documented

| Command | Read |
| --- | --- |
| `run`, `eval`, `check`, `parse` | [The `eyg` command line](./cli.md) — streams, `--format`, exit status |
| `script` | [Writing scripts](../learn/writing_scripts.md) |
| `compile` | [Compiling to JavaScript](./compiling-to-javascript.md) |
| `elaborate`, `--classes` | [Class dictionaries](./class_dictionaries.md) |
| `run --answer` | [Externs and link](../build/extern.md) |
| `share`, `fetch`, `publish`, `cultivar` | [Cultivars and names](./packages.md), [Publishing modules](./publishing_modules.md) |
| `signatory` | [Managing signatories](./managing_signatories.md) |
| `shell`, `tui`, `overlay` | No dedicated page yet — `--help` above is the reference. |

```text
eyg — run EYG programs and interact with the EYG hub
usage: eyg [--format text|json] [<command> [<args>]]
commands:
  (no args)              start the shell
  shell <file>           start a shell with the file as shell config
  shell #<mod>, @<pkg>   start a shell with a module or package as shell config
  shell -, --stdin       start a shell with stdin as shell config
  shell -c, --code <code>start a shell with inline shell config
  tui                    start the tui
  tui <file>             start a tui with the file as shell config
  tui #<mod>, @<pkg>     start a tui with a module or package as shell config
  tui -, --stdin         start a tui with stdin as shell config
  tui -c, --code <code>  start a tui with inline shell config
  script <file>          run the script from the provided file
  script -, --stdin      run a script read from stdin
  script -c, --code <code>
  script #<mod>, @<pkg>  run a script from a module or package
                         run a script from inline source
  script --policy <m> <file> [args...]
                         run a script with every effect decided by the policy
                         module <m>
  <file> [args...]       run a script with the remaining CLI args
  #<cid> [args...]       run a script fetched by content id
  @<pkg> [args...]       run a script from a published package
  eval <file>            evaluate and print an expression with no side effects
  eval -, --stdin        evaluate EYG source read from stdin
  eval -c, --code <code> evaluate inline EYG source with no side effects
  eval --policy <m>      load the policy module <m>, then evaluate as above
  eval #<mod>, @<pkg>    evaluate a module or package
  check <file>           type check a script
  check -, --stdin       type check EYG source read from stdin
  check -c, --code <code>type check inline EYG source
  check #<mod>, @<pkg>   type check a module or package
  run <file>             run EYG source from file
  run -, --stdin         run EYG source read from stdin
  run -c, --code <code>  run inline EYG source
  run --policy <m> <src>
                         run EYG source with every effect decided by the policy
                         module <m>; <src> is a file, -, --stdin, -c <code> or #<cid>
  run --answer <name>=<source> <src>
                         run EYG source with <source> as the host answer for the
                         extern <name>; repeat --answer for each extern. Coverage
                         and ascription refusals come before any module code
                         runs; does not combine with --policy yet
  run #<mod>, @<pkg>     run a module or package
  compile <file>         compile a script to JavaScript
  compile -, --stdin     compile EYG source read from stdin
  compile -c, --code <code>
                         compile inline EYG source to JavaScript
  compile #<mod>, @<pkg> Compile a module or package to JavaScript
  parse <file>           parse EYG source from file and write JSON to stdout
  parse -, --stdin       parse EYG source read from stdin and write JSON to stdout
  parse -c, --code <code>parse inline EYG source and write JSON to stdout
  parse #<mod>, @<pkg>   parse a module or package and write JSON to stdout
  elaborate <file>       run the class-dictionary pass over a script
  elaborate -, --stdin   elaborate EYG source read from stdin
  elaborate -c, --code <code>
                         elaborate inline EYG source
  elaborate --table <file>
                         the class table, as JSON (see the flag after any form;
                         --table - reads the table from stdin)
  --classes <file>
                         opt in to the class-dictionary pass and the \"\"\" string
                         blocks for run, eval, check, compile, parse and script;
                         --classes - reads the table from stdin
  share <file>           share EYG source from file
  share -, --stdin       share EYG source read from stdin
  share -c, --code <code>share inline EYG source
  fetch <cid>            fetch a module by content id
  publish <pkg> <file>   publish a module under a package name
  publish <pkg> <file>   publish a module under a cultivar name (the hub is a
                        legacy name tier, never an authority)
  cultivar <action>      the cultivar (package) commands: init, publish,
                        show, resolve, procure
  cultivar init <name>   sign the genesis record for <name> and place it at
                        --directory <origin>; --release <token>=<cid> names a
                        release (repeat for more), --key <alias> the signatory,
                        --latest <token> what the record points at, --token-env
                        <VAR> the directory's bearer token variable (default
                        EYG_ANCHOR_TOKEN); without --directory the signed bytes
                        and the placement instructions are printed
  cultivar publish <name>
                        extend the record: seq bumps, releases append, the
                        chain is re-verified first, and the new record is
                        placed at --directory as above
  cultivar show <name>   render the local record chain, re-verifying every
                        link and every signature against the local store
  cultivar procure <name>
                        resolve a name from the directory and land its module
                        in the block store, verified; a later `eyg eval @<name>`
                        resolves offline from the store
  cultivar resolve <name>
                        first contact with a name's record: --directory
                        <origin> plus --fingerprint <fp> (the key fingerprint
                        was told out of band) or --key <pubkey>; the pin lands,
                        and a later resolve moves it only with --force
  signatory initial <n>  create a signatory principal called <n>
  signatory list         list local signatory metadata and current hub status
  signatory show <name>  show signatory metadata and complete hub event history
  overlay <file>         start an overlay session with config file
  overlay -, --stdin     start an overlay session with config from stdin
  overlay -c, --code <code>
                         start an overlay session with inline config
  help, --help, -h       show this message
  version, --version, -V show the eyg version
diagnostics:
  A command that fails writes its report to standard error and exits non-zero;
  standard output keeps only what the command produced. --format chooses the
  encoding of that report, the stream does not change with it.
  --format text          default: error:, hint:, then the file, line and caret
  --format json          the same diagnostics as a JSON array
  --format goes first or straight after the command; a script's own arguments
  are passed to the script
environment:
  EYG_ORIGIN             override the hub origin (default: https://eyg.run)
```
