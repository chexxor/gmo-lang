---
name: Command reference
description: Every eyg command, flag and input form, generated from the CLI's own help text - the page that cannot drift from the binary.
group: Tooling
order: 270
---

# Command reference

This page exists because `eyg --help` is the only place that lists every
command, and a hand-written copy of it drifts the moment a flag is added.
This page is generated from the `help_commands` records in
`packages/gleam_cli/src/eyg/cli/args.gleam`, which `help_text()` renders
into the exact string the binary prints - by `scripts/gen-commands.mjs`. Regenerate with
`node scripts/gen-commands.mjs`; `bin/agent/audit.sh` fails when the
committed page differs from what the source would generate.

Links are relative file paths, so they resolve both on the website
(slug = frontmatter `name`) and when reading the tree directly.

## Commands

The list below is the `commands:` section of `eyg --help`, rendered one
entry per line with each command name linked to its prose page. A fenced
block cannot carry links - fences are literal - so this linked list, not a
fence, is the form that links; `eyg --help` still prints the raw text.
Every command with a prose page is linked here; the generated pages live
under [commands/](./commands/). For how diagnostics travel on the failure channel, see
[The `eyg` command line](./cli.md).

- (no args)              start the shell
- [shell](./commands/shell.md) <file>           start a shell with the file as shell config
- [shell](./commands/shell.md) #<mod>, @<pkg>   start a shell with a module or package as shell config
- [shell](./commands/shell.md) -, --stdin       start a shell with stdin as shell config
- [shell](./commands/shell.md) -c, --code <code>start a shell with inline shell config
- [tui](./commands/tui.md)                    start the tui
- [tui](./commands/tui.md) <file>             start a tui with the file as shell config
- [tui](./commands/tui.md) #<mod>, @<pkg>     start a tui with a module or package as shell config
- [tui](./commands/tui.md) -, --stdin         start a tui with stdin as shell config
- [tui](./commands/tui.md) -c, --code <code>  start a tui with inline shell config
- [script](../learn/writing_scripts.md) <file>          run the script from the provided file
- [script](../learn/writing_scripts.md) -, --stdin      run a script read from stdin
- [script](../learn/writing_scripts.md) -c, --code <code>
- [script](../learn/writing_scripts.md) #<mod>, @<pkg>  run a script from a module or package
  run a script from inline source
- [script](../learn/writing_scripts.md) --policy <m> <file> [args...]
  run a script with every effect decided by the policy
  module <m>
- <file> [args...]       run a script with the remaining CLI args
- #<cid> [args...]       run a script fetched by content id
- @<pkg> [args...]       run a script from a published package
- [eval](./cli.md) <file>            evaluate and print an expression with no side effects
- [eval](./cli.md) -, --stdin        evaluate EYG source read from stdin
- [eval](./cli.md) -c, --code <code> evaluate inline EYG source with no side effects
- [eval](./cli.md) --policy <m>      load the policy module <m>, then evaluate as above
- [eval](./cli.md) #<mod>, @<pkg>    evaluate a module or package
- [check](./cli.md) <file>           type check a script
- [check](./cli.md) -, --stdin       type check EYG source read from stdin
- [check](./cli.md) -c, --code <code>type check inline EYG source
- [check](./cli.md) #<mod>, @<pkg>   type check a module or package
- [run](./cli.md) <file>             run EYG source from file
- [run](./cli.md) -, --stdin         run EYG source read from stdin
- [run](./cli.md) -c, --code <code>  run inline EYG source
- [run](./cli.md) --policy <m> <src>
  run EYG source with every effect decided by the policy
  module <m>; <src> is a file, -, --stdin, -c <code> or #<cid>
- [run --answer](../build/extern.md) <name>=<source> <src>
  run EYG source with <source> as the host answer for the
  extern <name>; repeat --answer for each extern. Coverage
  and ascription refusals come before any module code
  runs; does not combine with --policy yet
- [run](./cli.md) #<mod>, @<pkg>     run a module or package
- [compile](./compiling-to-javascript.md) <file>         compile a script to JavaScript
- [compile](./compiling-to-javascript.md) -, --stdin     compile EYG source read from stdin
- [compile](./compiling-to-javascript.md) -c, --code <code>
  compile inline EYG source to JavaScript
- [compile](./compiling-to-javascript.md) #<mod>, @<pkg> Compile a module or package to JavaScript
- [parse](./cli.md) <file>           parse EYG source from file and write JSON to stdout
- [parse](./cli.md) -, --stdin       parse EYG source read from stdin and write JSON to stdout
- [parse](./cli.md) -c, --code <code>parse inline EYG source and write JSON to stdout
- [parse](./cli.md) #<mod>, @<pkg>   parse a module or package and write JSON to stdout
- [elaborate](./class_dictionaries.md) <file>       run the class-dictionary pass over a script
- [elaborate](./class_dictionaries.md) -, --stdin   elaborate EYG source read from stdin
- [elaborate](./class_dictionaries.md) -c, --code <code>
  elaborate inline EYG source
- [elaborate](./class_dictionaries.md) --table <file>
  the class table, as JSON (see the flag after any form;
  --table - reads the table from stdin)
- [--classes](./class_dictionaries.md) <file>
  opt in to the class-dictionary pass and the \"\"\" string
  blocks for run, eval, check, compile, parse and script;
  --classes - reads the table from stdin
- [share](./packages.md) <file>           share EYG source from file
- [share](./packages.md) -, --stdin       share EYG source read from stdin
- [share](./packages.md) -c, --code <code>share inline EYG source
- [fetch](./packages.md) <cid>            fetch a module by content id
- [publish](./packages.md) <pkg> <file>   publish a module under a package name
- [publish](./packages.md) <pkg> <file>   publish a module under a packet name (the hub is a
  legacy name tier, never an authority)
- bundle --entry <file> --out <file> [--classes <table>] [--with-source]
  bundle a module and its import closure into one
  file; with --classes the class-dictionary pass runs
  before hashing, so the bundle carries the resolved
  selection, not the hole; with --with-source the
  bundle carries eyg/source/1 and eyg/sourcemap/1
  attachments for the entry and its imports
- add <file> [--as <name>]
  land a bundle in the block store and record it;
  without --as the name is the file's stem
- [packet](./packages.md) <action>      the packet (package) commands: init, publish,
  show, resolve, procure
- [packet](./packages.md) init <name>   sign the genesis record for <name> and place it at
  --directory <origin>; --release <token>=<cid> names a
  release (repeat for more), --key <alias> the signatory,
  --latest <token> what the record points at, --token-env
  <VAR> the directory's bearer token variable (default
  EYG_ANCHOR_TOKEN); without --directory the signed bytes
  and the placement instructions are printed
- [packet](./packages.md) publish <name>
  extend the record: seq bumps, releases append, the
  chain is re-verified first, and the new record is
  placed at --directory as above
- [packet](./packages.md) show <name>   render the local record chain, re-verifying every
  link and every signature against the local store
- [packet](./packages.md) procure <name>
  resolve a name from the directory and land its module
  in the block store, verified; a later `eyg eval @<name>`
  resolves offline from the store
- [packet](./packages.md) resolve <name>
  first contact with a name's record: --directory
  <origin> plus --fingerprint <fp> (the key fingerprint
  was told out of band) or --key <pubkey>; the pin lands,
  and a later resolve moves it only with --force
- [signatory](./managing_signatories.md) initial <n>  create a signatory principal called <n>
- [signatory](./managing_signatories.md) list         list local signatory metadata and current hub status
- [signatory](./managing_signatories.md) show <name>  show signatory metadata and complete hub event history
- [overlay](./commands/overlay.md) <file>         start an overlay session with config file
- [overlay](./commands/overlay.md) -, --stdin     start an overlay session with config from stdin
- [overlay](./commands/overlay.md) -c, --code <code>
  start an overlay session with inline config
- help, --help, -h       show this message
- version, --version, -V show the eyg version
- completions script [SHELL]
  print a completion script for bash (default),
  zsh, fish or pwsh; the script calls the hidden
  `eyg __complete` for candidates

## Subcommands

- [`eyg packet init`](./commands/packet-init.md) - sign the genesis record for a packet
- [`eyg packet publish`](./commands/packet-publish.md) - extend a packet record
- [`eyg packet show`](./commands/packet-show.md) - render a local packet record chain
- [`eyg packet procure`](./commands/packet-procure.md) - resolve a name and land its module in the store
- [`eyg packet resolve`](./commands/packet-resolve.md) - first contact with a packet record
- [`eyg blame`](./commands/blame.md) - attribute a name's supersession chain
- [`eyg gc`](./commands/gc.md) - collect the block store
- [`eyg trust`](./commands/trust.md) - pin the key a name's records must be signed by
- [`eyg config`](./commands/config.md) - read and write saved config values
- [`eyg signatory initial`](./commands/signatory-initial.md) - create a signatory principal
- [`eyg signatory list`](./commands/signatory-list.md) - list local signatory metadata
- [`eyg signatory show`](./commands/signatory-show.md) - show signatory metadata and hub history

## Diagnostics and environment

```text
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
