# EYG CLI help surface - captured 2026-12-17 from dist/eyg-pkg-mgr (feat/package-manager @ 37d532e7)

## Top-level help
```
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
  check --offline        refuse every network fetch; references resolve from
                         the block store, records and the file system only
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
  compile --refs <file>  resolve content references from <file>, a JSON map of
                         CID to module block; nothing else supplies a reference
  compile --offline      refuse every network fetch; references resolve from
                         the refs file, the block store, records and the
                         file system only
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
                         opt in to the class-dictionary pass and the """ string
                         blocks for run, eval, check, compile, parse and script;
                         --classes - reads the table from stdin
  share <file>           share EYG source from file
  share -, --stdin       share EYG source read from stdin
  share -c, --code <code>share inline EYG source
  cid <file>             print the root CID of a module; nothing is uploaded
  cid -, --stdin         print the root CID of EYG source read from stdin
  cid -c, --code <code>  print the root CID of inline EYG source
  fetch <cid>            fetch a module by content id
  diff <cid> <cid>       the two CIDs of one module pair: the edits between
                         them by node path, the interface delta (exports,
                         arity, effect rows), and what in --consumer's closure
                         reaches each change
  diff --consumer <src>  trace the consumer's selection sites; <src> is a
                         file, -c <code> or -
  show <cid>             print a block's IR and the record that binds it
  rebuild <cid>          the independent rebuilder: re-emit the block's bytes from
                         its IR and compare addresses; a match produces a repro/v1
                         attestation (the subject is the CID), a mismatch refuses;
                         --out <file> records the attestation's bytes
  attest show <cid>      list the attestations filed under a subject CID: the
                         predicate type, the issuance, the issuer's hex key, the
                         record address, and whether the signature verifies
  attest verify <cid>    the trust verdict on every attestation filed under a CID:
                         the signature, the issuer's place in the policy, and the
                         max age decide "trusted", "expired - not trusted",
                         "issuer not in policy - not trusted" or "signature
                         invalid - not trusted"; exit 0 only when at least one is
                         trusted; --policy <file> names the policy (default
                         <config dir>/eyg/attest-policy.json; no policy file
                         trusts no issuer)
  attest add <file>      land a signed attestation envelope in the local store:
                         the signature must verify and the statement must be
                         canonically encoded before the record lands
  attest sign <stmt>     sign a statement file into an envelope: --key <pem> names
                         the PEM private key, --out <file> the envelope; the
                         statement must be canonically encoded, and the record's
                         CID goes to stdout
  pack --entry <ref> --out <file> [--classes <table>]
                         pack a module and its local imports into a .eygpkg bundle;
                         --classes runs the class-dictionary pass before hashing, so
                         the bundle carries the resolved selection, not the hole
  add <file>             land a .eygpkg bundle in the block store and record it
  add <file> --as <name> record the bundle under <name> instead of the file stem
  lock <file>            write eyg.lock beside <file>: the CIDs its @name
  lock -, --stdin         references resolve to, and which tier vouched for
  lock -c, --code <code>  each; an inline source locks into the cwd. A name
                         that does not resolve is named, and nothing is written
  lock --verify <src>     re-resolve every @name reference and diff against the
                         lockfile: drift, missing and stale pins fail the run
                         with exit 1
  lock --merge <base> <ours> <theirs>
                         the git merge driver: the union of ours and theirs by
                         name, written to <ours>; a same-name-different-CID
                         conflict is named and exits non-zero
  upgrade <name> <src>   move one pinned name to the newest release whose
  upgrade <src>          accepts carries the pin's interface: re-resolve the
  upgrade --iface <cid>  record through the trust locator, prove the program
                         against the new pin, and write the lockfile - a type
                         error refuses the write, the lockfile stays unchanged
                         (see `eyg trust`: a name with no pin does not resolve)
  publish <pkg> <file>   publish a module under a package name (the hub is a
                        legacy name tier, never an authority)
  record init <name>     sign the genesis record for <name> and place it at
                        --anchor <origin>; --release <token>=<cid> names a
                        release (repeat for more), --key <alias> the signatory,
                        --latest <token> what the record points at, --token-env
                        <VAR> the anchor's bearer token variable (default
                        EYG_ANCHOR_TOKEN); without --anchor the signed bytes
                        and the placement instructions are printed
  record publish <name>  extend the record: seq bumps, releases append, the
                        chain is re-verified first, and the new record is
                        placed at --anchor as above
  record show <name>     render the local record chain, re-verifying every
                        link and every signature against the local store
  blame <name>           attribute a name's supersession chain: every record
                        that superseded the last, each naming its signer -
                        authorship metadata is a hint, not a signature; blocks
                        carry no authorship
  gc [--sweep]           collect the block store: mark from the lockfile, the
                        record registry, the release CIDs name-records pin and
                        kept attestations; dry-run (report only) unless --sweep
  trust <name> <pubkey>  pin the key a name's records must be signed by -
                        the known_hosts of the record tier: <pubkey> is PEM
                        or the hex of the raw ed25519 public key bytes,
                        --from <origin> is the anchor the key was seen at
                        and the one re-resolved through, --anchor <kind>
                        records the anchor kind (dns-txt, well-known, git)
                        the locator belongs to; a name with no pin never
                        resolves, and an existing pin refuses unless --force
                        overwrites it
  trust list             list the trusted keys
  trust --export <file>  write the whole pin set as one JSON document
  trust --import <file>  land a pin set; a name already pinned refuses the
                        import whole unless --force overwrites it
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
  EYG_ORIGINS            semicolon-separated origin fallbacks, tried in order
                         when the hub does not serve a CID

```

## eyg package
```
usage: eyg package init <name> [--key <alias>] --release <token>=<cid> [--release <token>=<cid> ...] [--latest <token>] [--anchor <origin>] [--token-env <VAR>] [--gateway <origin> ...] [--domain <domain>] [--witness <ots-file>] | eyg package publish <name> [--key <alias>] [--release <token>=<cid> ...] [--latest <token>] [--anchor <origin>] [--token-env <VAR>] [--gateway <origin> ...] [--domain <domain>] [--witness <ots-file>] | eyg package show <name>
```

## eyg package init
```
the record ceremony needs a name: usage: eyg package init <name> [--key <alias>] --release <token>=<cid> [--release <token>=<cid> ...] [--latest <token>] [--anchor <origin>] [--token-env <VAR>] [--gateway <origin> ...] [--domain <domain>] [--witness <ots-file>] | eyg package publish <name> [--key <alias>] [--release <token>=<cid> ...] [--latest <token>] [--anchor <origin>] [--token-env <VAR>] [--gateway <origin> ...] [--domain <domain>] [--witness <ots-file>] | eyg package show <name>
```

## eyg package publish
```
the record ceremony needs a name: usage: eyg package init <name> [--key <alias>] --release <token>=<cid> [--release <token>=<cid> ...] [--latest <token>] [--anchor <origin>] [--token-env <VAR>] [--gateway <origin> ...] [--domain <domain>] [--witness <ots-file>] | eyg package publish <name> [--key <alias>] [--release <token>=<cid> ...] [--latest <token>] [--anchor <origin>] [--token-env <VAR>] [--gateway <origin> ...] [--domain <domain>] [--witness <ots-file>] | eyg package show <name>
```

## eyg package show
```
usage: eyg package show <name>
```

## eyg package resolve
```
resolve needs a name: usage: eyg package resolve <name> --anchor <origin> (--fingerprint <fp> | --key <pubkey>) [--force]
```

## eyg bundle
```
usage: eyg bundle --entry <ref> --out <file.eygpkg> [--classes <table>]
```

## eyg add
```
usage: eyg add <file.eygpkg> [--as <name>]
```

## eyg lock
```
usage: eyg lock <file> | -c <code> | - [--verify]
```

## eyg upgrade
```
usage: eyg upgrade <name> <src>   upgrade one pinned name
       eyg upgrade <src>          upgrade every lockfile pin
       eyg upgrade --iface <cid>  supply the interface identity a pin
                                 does not carry (single-name form)
```

## eyg trust
```
usage: eyg trust <name> <pubkey> --from <origin> [--anchor <dns-txt|well-known|git>] [--force] | eyg trust list | eyg trust --export <file> | eyg trust --import <file> [--force]
```

## eyg signatory
```
usage: eyg signatory initial <name> | eyg signatory list | eyg signatory show <name>
```

## eyg publish
```
error: no such file: /home/chexxor/Git/eyg-pkg-mgr/publish
hint: check the path and that the file exists, relative to the current working directory
```

## eyg attest
```
usage: eyg attest show <cid> | eyg attest verify <cid> [--policy <file>] | eyg attest add <file> | eyg attest sign <statement> --key <pem> --out <record>
```

## eyg gc
```
gc: dry-run over the block store
mark roots: lockfile 0, records 0, name-record releases 0, kept attestations 0
lockfile: /home/chexxor/Git/eyg-pkg-mgr/eyg.lock
blocks: 0 kept, 0 swept
attestations: 0 kept, 0 pruned
dry-run: nothing was removed; `eyg gc --sweep` removes the swept blocks and prunes the attestations named above
```

## eyg elaborate
```
usage: eyg elaborate <file> | - | -c <code> [--table <file> | --table -] (--classes is a synonym of --table)
```

## eyg diff
```
usage: eyg diff <cid> <cid> [--consumer <file> | -c <code> | -]
```

## eyg rebuild
```
usage: eyg rebuild <cid> [--out <file>]
```

## eyg share
```
error: no such file: /home/chexxor/Git/eyg-pkg-mgr/share
hint: check the path and that the file exists, relative to the current working directory
```

## eyg fetch
```
error: no such file: /home/chexxor/Git/eyg-pkg-mgr/fetch
hint: check the path and that the file exists, relative to the current working directory
```

## eyg cid
```
error: no such file: /home/chexxor/Git/eyg-pkg-mgr/cid
hint: check the path and that the file exists, relative to the current working directory
```

## eyg show
```
usage: eyg show <cid>
```

## eyg blame
```
usage: eyg blame <name>
```

