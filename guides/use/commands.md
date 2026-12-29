---
languages: EYG, GMO
name: Command reference
description: Every eyg command, flag and input form, generated from the CLI's own help text - the page that cannot drift from the binary.
group: Tooling
order: 270
---

# Command reference

`eyg --help` is the only place that lists every command, and a
hand-written copy of it drifts the moment a flag is added. This page is
generated from the `help_commands` records in
`languages/gmo/packages/gleam_cli/src/eyg/cli/args.gleam`, which `help_text()` renders
into the exact string the binary prints - by `scripts/gen-commands.mjs`. Regenerate with
`node scripts/gen-commands.mjs`; `bin/agent/audit.sh` fails when the
committed page differs from what the source would generate.

Links are absolute `/guides/<slug>` paths (slug = frontmatter `name`), as
the website serves guides under trailing-slash URLs.

## Commands

The list below is the `commands:` section of `eyg --help`, rendered one
entry per line with each command name linked to its prose page. A fenced
block cannot carry links - fences are literal - so this linked list, not a
fence, is the form that links; `eyg --help` still prints the raw text.
Every command with a prose page is linked here; the generated pages live
under the generated `commands/` pages. For how diagnostics travel on the failure channel, see
[The `eyg` command line](/guides/cli).

- (no args)              start the shell
- [shell](/guides/eyg-shell) <file>           start a shell with the file as shell config
- [shell](/guides/eyg-shell) #<mod>, @<pkg>   start a shell with a module or package as shell config
- [shell](/guides/eyg-shell) -, --stdin       start a shell with stdin as shell config
- [shell](/guides/eyg-shell) -c, --code <code>start a shell with inline shell config
- [tui](/guides/eyg-tui)                    start the tui
- [tui](/guides/eyg-tui) <file>             start a tui with the file as shell config
- [tui](/guides/eyg-tui) #<mod>, @<pkg>     start a tui with a module or package as shell config
- [tui](/guides/eyg-tui) -, --stdin         start a tui with stdin as shell config
- [tui](/guides/eyg-tui) -c, --code <code>  start a tui with inline shell config
- [script](/guides/writing-scripts) <file>          run the script from the provided file
- [script](/guides/writing-scripts) -, --stdin      run a script read from stdin
- [script](/guides/writing-scripts) -c, --code <code>
- [script](/guides/writing-scripts) #<mod>, @<pkg>  run a script from a module or package
  run a script from inline source
- [script](/guides/writing-scripts) --policy <m> <file> [args...]
  run a script with every effect decided by the policy
  module <m>
- <file> [args...]       run a script with the remaining CLI args
- #<cid> [args...]       run a script fetched by content id
- @<pkg> [args...]       run a script from a published package
- [eval](/guides/cli) <file>            evaluate and print an expression with no side effects
- [eval](/guides/cli) -, --stdin        evaluate EYG source read from stdin
- [eval](/guides/cli) -c, --code <code> evaluate inline EYG source with no side effects
- [eval](/guides/cli) --policy <m>      load the policy module <m>, then evaluate as above
- [eval](/guides/cli) #<mod>, @<pkg>    evaluate a module or package
- [check](/guides/cli) <file>           type check a script
- [check](/guides/cli) -, --stdin       type check EYG source read from stdin
- [check](/guides/cli) -c, --code <code>type check inline EYG source
- [check](/guides/cli) #<mod>, @<pkg>   type check a module or package
- [run](/guides/cli) <file>             run EYG source from file
- [run](/guides/cli) -, --stdin         run EYG source read from stdin
- [run](/guides/cli) -c, --code <code>  run inline EYG source
- [run](/guides/cli) --policy <m> <src>
  run EYG source with every effect decided by the policy
  module <m>; <src> is a file, -, --stdin, -c <code> or #<cid>
- [run --answer](/guides/externs-and-link) <name>=<source> <src>
  run EYG source with <source> as the host answer for the
  extern <name>; repeat --answer for each extern. Coverage
  and ascription refusals come before any module code
  runs; does not combine with --policy yet
- [run](/guides/cli) #<mod>, @<pkg>     run a module or package
- [compile](/guides/compiling-to-javascript) <file>         compile a script to JavaScript
- [compile](/guides/compiling-to-javascript) -, --stdin     compile EYG source read from stdin
- [compile](/guides/compiling-to-javascript) -c, --code <code>
  compile inline EYG source to JavaScript
- [compile](/guides/compiling-to-javascript) #<mod>, @<pkg> Compile a module or package to JavaScript
- [parse](/guides/cli) <file>           parse EYG source from file and write JSON to stdout
- [parse](/guides/cli) -, --stdin       parse EYG source read from stdin and write JSON to stdout
- [parse](/guides/cli) -c, --code <code>parse inline EYG source and write JSON to stdout
- [parse](/guides/cli) #<mod>, @<pkg>   parse a module or package and write JSON to stdout
- [elaborate](/guides/class-dictionaries) <file>       run the class-dictionary pass over a script
- [elaborate](/guides/class-dictionaries) -, --stdin   elaborate EYG source read from stdin
- [elaborate](/guides/class-dictionaries) -c, --code <code>
  elaborate inline EYG source
- [elaborate](/guides/class-dictionaries) --table <file>
  the class table, as JSON (see the flag after any form;
  --table - reads the table from stdin)
- [--classes](/guides/class-dictionaries) <file>
  opt in to the class-dictionary pass and the \"\"\" string
  blocks for run, eval, check, compile, parse and script;
  --classes - reads the table from stdin
- [share](/guides/packages) <file>           share EYG source from file
- [share](/guides/packages) -, --stdin       share EYG source read from stdin
- [share](/guides/packages) -c, --code <code>share inline EYG source
- [fetch](/guides/packages) <cid>            fetch a module by content id
- [publish](/guides/packages) <pkg> <file>   publish a module under a package name
- [publish](/guides/packages) <pkg> <file>   publish a module under a packet name (the hub is a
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
- [packet](/guides/packages) <action>      the packet (package) commands: init, publish,
  show, resolve, procure
- [packet](/guides/packages) init <name>   sign the genesis record for <name> and place it at
  --directory <origin>; --release <token>=<cid> names a
  release (repeat for more), --key <alias> the signatory,
  --latest <token> what the record points at, --token-env
  <VAR> the directory's bearer token variable (default
  EYG_ANCHOR_TOKEN); without --directory the signed bytes
  and the placement instructions are printed
- [packet](/guides/packages) publish <name>
  extend the record: seq bumps, releases append, the
  chain is re-verified first, and the new record is
  placed at --directory as above
- [packet](/guides/packages) show <name>   render the local record chain, re-verifying every
  link and every signature against the local store
- [packet](/guides/packages) procure <name>
  resolve a name from the directory and land its module
  in the block store, verified; a later `eyg eval @<name>`
  resolves offline from the store
- [packet](/guides/packages) resolve <name>
  first contact with a name's record: --directory
  <origin> plus --fingerprint <fp> (the key fingerprint
  was told out of band) or --key <pubkey>; the pin lands,
  and a later resolve moves it only with --force
- [signatory](/guides/managing-signatories) initial <n>  create a signatory principal called <n>
- [signatory](/guides/managing-signatories) list         list local signatory metadata and current hub status
- [signatory](/guides/managing-signatories) show <name>  show signatory metadata and complete hub event history
- [overlay](/guides/eyg-overlay) <file>         start an overlay session with config file
- [overlay](/guides/eyg-overlay) -, --stdin     start an overlay session with config from stdin
- [overlay](/guides/eyg-overlay) -c, --code <code>
  start an overlay session with inline config
- help, --help, -h       show this message
- version, --version, -V show the eyg version
- completions script [SHELL]
  print a completion script for bash (default),
  zsh, fish or pwsh; the script calls the hidden
  `eyg __complete` for candidates

## Subcommands

- [`eyg packet init`](/guides/eyg-packet-init) - sign the genesis record for a packet
- [`eyg packet publish`](/guides/eyg-packet-publish) - extend a packet record
- [`eyg packet show`](/guides/eyg-packet-show) - render a local packet record chain
- [`eyg packet procure`](/guides/eyg-packet-procure) - resolve a name and land its module in the store
- [`eyg packet resolve`](/guides/eyg-packet-resolve) - first contact with a packet record
- [`eyg blame`](/guides/eyg-blame) - attribute a name's supersession chain
- [`eyg gc`](/guides/eyg-gc) - collect the block store
- [`eyg trust`](/guides/eyg-trust) - pin the key a name's records must be signed by
- [`eyg config`](/guides/eyg-config) - read and write saved config values
- [`eyg signatory initial`](/guides/eyg-signatory-initial) - create a signatory principal
- [`eyg signatory list`](/guides/eyg-signatory-list) - list local signatory metadata
- [`eyg signatory show`](/guides/eyg-signatory-show) - show signatory metadata and hub history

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
