import eyg/cli/report.{type Format, Json, Text}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import touch_grass/source

/// A parsed command line. The commands that read a program also carry the class table
/// the caller opted in with; `None` means no `--classes` flag was given.
pub type Args {
  Shell(Option(source.Input))
  Tui(Option(source.Input))
  Run(
    input: source.Input,
    policy: Option(source.Input),
    answers: List(#(String, String)),
    classes: Option(source.Input),
  )
  Script(
    input: source.Input,
    arguments: List(String),
    policy: Option(source.Input),
    classes: Option(source.Input),
  )
  Eval(
    input: source.Input,
    policy: Option(source.Input),
    classes: Option(source.Input),
  )
  Check(input: source.Input, classes: Option(source.Input), offline: Bool)
  Compile(
    input: source.Input,
    classes: Option(source.Input),
    refs: Option(String),
    offline: Bool,
    module: Bool,
    uncurried: Bool,
    answers: List(#(String, String)),
    externs: List(#(String, String, String, Int)),
  )
  Parse(input: source.Input, classes: Option(source.Input))
  Elaborate(input: source.Input, table: source.Input)
  Share(input: source.Input)
  Cid(input: source.Input)
  Fetch(cid: String)
  Diff(before: String, after: String, consumer: Option(source.Input))
  Show(cid: String)
  Rebuild(cid: String, out: Option(String))
  AttestShow(cid: String)
  AttestVerify(cid: String, policy: Option(String))
  AttestAdd(file: String)
  AttestSign(statement: String, key: String, out: String)
  Pack(entry: source.Input, out: String, classes: Option(source.Input))
  Add(file: String, name: Option(String))
  Lock(input: source.Input, verify: Bool)
  LockMerge(base: String, ours: String, theirs: String)
  Upgrade(input: source.Input, name: Option(String), iface: Option(String))
  SignatoryInitial(name: String)
  SignatoryList
  SignatoryShow(alias: String)
  Publish(package: String, file: String)
  RecordInit(
    name: String,
    keys: List(String),
    threshold: Option(Int),
    next: Option(String),
    rotate: Option(String),
    anchor: Option(String),
    token_env: Option(String),
    releases: List(#(String, String)),
    latest: Option(String),
    gateways: List(String),
    domain: Option(String),
    witness: Option(String),
  )
  RecordPublish(
    name: String,
    keys: List(String),
    threshold: Option(Int),
    next: Option(String),
    rotate: Option(String),
    anchor: Option(String),
    token_env: Option(String),
    releases: List(#(String, String)),
    latest: Option(String),
    gateways: List(String),
    domain: Option(String),
    witness: Option(String),
  )
  RecordShow(name: String)
  PackageResolve(
    name: String,
    anchor: Option(String),
    fingerprint: Option(String),
    key: Option(String),
    force: Bool,
  )
  CultivarProcure(name: String)
  Blame(name: String)
  Gc(sweep: Bool)
  TrustAdd(
    name: String,
    public_key: String,
    from: String,
    force: Bool,
    anchor_kind: Option(String),
  )
  TrustList
  ConfigGet(key: String)
  ConfigSet(key: String, value: String)
  ConfigUnset(key: String)
  ConfigList
  TrustExport(file: String)
  TrustImport(file: String, force: Bool)
  Overlay(input: source.Input)
  InvalidArguments(message: String)
  Help
  Version
}

/// What the host declared before the program ran.
///
/// `--contract <file|cid>` says which contract declares the builtin set: a
/// file path, or a CID the content store carries (a CID it does not carry is
/// a refusal, never a silent fall-through). `--ffi <module.mjs>`
/// says which module the host is willing to run; it may be given more than once.
/// `--certificate <file>` says where a host's declaration is written, which lets a
/// module keep its own source untouched: the declaration is data the host supplies,
/// not something the module has to export.
///
/// All three are pulled out of argv in one pass, before the command is read, so they
/// may sit on either side of the program.
pub type Declared {
  Declared(
    contract: Option(String),
    ffi: List(String),
    certificates: List(String),
  )
}

pub const undeclared: Declared =
  Declared(contract: None, ffi: [], certificates: [])

pub fn take_declared(
  args: List(String),
) -> Result(#(List(String), Declared), String) {
  pull_declared(args, [], undeclared)
}

fn pull_declared(
  args: List(String),
  before: List(String),
  declared: Declared,
) -> Result(#(List(String), Declared), String) {
  case args {
    [] -> Ok(#(list.reverse(before), declared))
    ["--ffi", module, ..rest] ->
      pull_declared(
        rest,
        before,
        Declared(..declared, ffi: list.append(declared.ffi, [module])),
      )
    ["--ffi"] -> Error("--ffi needs a module: --ffi <file.mjs>")
    ["--contract", file, ..rest] ->
      pull_declared(rest, before, Declared(..declared, contract: Some(file)))
    ["--contract"] ->
      Error(
        "--contract needs a contract file or CID: --contract <builtins.json|cid>",
      )
    ["--certificate", file, ..rest] ->
      pull_declared(
        rest,
        before,
        Declared(
          ..declared,
          certificates: list.append(declared.certificates, [file]),
        ),
      )
    ["--certificate"] ->
      Error(
        "--certificate needs the certificate file: --certificate <declarations.json>",
      )
    [first, ..rest] -> pull_declared(rest, [first, ..before], declared)
  }
}

/// `--classes <table>` turns on the class-dictionary pass and, with it, the `"""`
/// string blocks: one flag, both experiments, and without it a program means exactly
/// what it meant before.
///
/// The flag is pulled out of the argument list before the command is read, so it may
/// sit on either side of the program. For `elaborate`, which already names its table,
/// `--classes` is a synonym of `--table`.
pub fn take_classes(
  args: List(String),
) -> Result(#(List(String), Option(source.Input)), String) {
  case args {
    ["elaborate", ..rest] ->
      Ok(#(
        [
          "elaborate",
          ..list.map(rest, fn(arg) {
            case arg {
              "--classes" -> "--table"
              _ -> arg
            }
          })
        ],
        None,
      ))
    _ -> pull(args, [])
  }
}

fn pull(
  args: List(String),
  before: List(String),
) -> Result(#(List(String), Option(source.Input)), String) {
  case args {
    [] -> Ok(#(list.reverse(before), None))
    ["--classes", table, ..rest] ->
      Ok(#(
        list.append(list.reverse(before), rest),
        Some(class_table_input(table)),
      ))
    ["--classes"] ->
      Error("--classes needs a class table: --classes <file> or --classes -")
    [first, ..rest] -> pull(rest, [first, ..before])
  }
}

fn class_table_input(table: String) -> source.Input {
  case table {
    "-" -> source.Stdin
    _ -> source.File(table)
  }
}

/// Parse CLI arguments and the encoding the diagnostic channel should use.
///
/// The declaration flags are taken out before this, by the caller: they name files
/// the host has to open before a program can be checked or run. The class table is
/// pulled next, because it may sit on either side of the program too. The format is
/// taken out after that, because it is a flag on the tool, not an argument to the
/// program being run: `--format` belongs first or straight after the command word,
/// and anywhere else it is refused rather than handed to a script that never asked
/// for it.
pub fn parse(arguments: List(String)) -> #(Args, Format) {
  case take_classes(arguments) {
    Ok(#(rest, classes)) ->
      case take_format(rest) {
        Ok(#(format, words)) -> #(command(words, classes), format)
        Error(message) -> #(InvalidArguments(message), Text)
      }
    Error(message) -> #(InvalidArguments(message), Text)
  }
}

/// The commands, so a flag straight after one is a flag on the tool.
const commands = [
  "shell", "tui", "run", "eval", "script", "check", "compile", "parse",
  "elaborate", "share", "cid", "fetch", "diff", "show", "bundle", "add", "lock",
  "upgrade", "publish", "signatory", "overlay", "help", "version", "cultivar",
  "attest", "blame", "gc", "trust", "rebuild", "config",
]

const flag_usage =
  "--format takes text or json and goes first or straight after the command; the arguments after a script are the script's own"

fn take_format(
  arguments: List(String),
) -> Result(#(Format, List(String)), String) {
  case arguments {
    ["--format"] -> Error("--format needs a value: text or json")
    ["--format", value, ..rest] ->
      // A second `--format` is refused, not consumed: the flag is on the tool,
      // and one that silently means something else is the failure mode this
      // whole rule is about.
      case duplicated_format(rest) {
        True -> Error(flag_usage)
        False ->
          value
          |> format_value
          |> result.map(fn(format) { #(format, rest) })
      }
    [command, "--format", value, ..rest] ->
      case list.contains(commands, command) {
        // `check --format json -c 'x'`: the flag is on the tool.
        True ->
          case duplicated_format(rest) {
            True -> Error(flag_usage)
            False ->
              value
              |> format_value
              |> result.map(fn(format) { #(format, [command, ..rest]) })
          }
        // `prog.eyg --format json`: past the command position that token is one
        // of the script's own arguments, so it is refused rather than handed to
        // a program that never asked for it.
        False -> Error(flag_usage)
      }
    _ ->
      // A `--format` further down the line is in a script's arguments. It is
      // refused: a flag that silently means something else is worse than one
      // that says where it belongs.
      case list.contains(arguments, "--format") {
        True -> Error(flag_usage)
        False -> Ok(#(Text, arguments))
      }
  }
}

fn format_value(value: String) -> Result(Format, String) {
  case value {
    "text" -> Ok(Text)
    "json" -> Ok(Json)
    other -> Error("unknown format '" <> other <> "', expected text or json")
  }
}

/// A `--format` still in the words after the tool's own flag was taken: a
/// duplicated flag is refused, not consumed into the program's arguments.
fn duplicated_format(words: List(String)) -> Bool {
  list.contains(words, "--format")
}

/// The class table a parsed command line asked for, `None` when it named no flag. The
/// commands that can take one are the ones that read a program.
pub fn classes(parsed: Args) -> Option(source.Input) {
  case parsed {
    Run(input: _, policy: _, answers: _, classes: classes) -> classes
    Script(input: _, arguments: _, policy: _, classes: classes) -> classes
    Eval(input: _, policy: _, classes: classes) -> classes
    Check(input: _, classes: classes, offline: _) -> classes
    Compile(
      input: _,
      classes: classes,
      refs: _,
      offline: _,
      module: _,
      uncurried: _,
      answers: _,
      externs: _,
    ) -> classes
    Parse(input: _, classes: classes) -> classes
    Pack(entry: _, out: _, classes: classes) -> classes
    _ -> option.None
  }
}

fn command(args: List(String), classes: Option(source.Input)) -> Args {
  case args {
    [] -> Shell(None)
    ["shell", "-c", code] | ["shell", "--code", code] ->
      Shell(Some(source.Code(code)))
    ["shell", "-"] | ["shell", "--stdin"] -> Shell(Some(source.Stdin))
    ["shell", "#" <> _ as code] | ["shell", "@" <> _ as code] ->
      Shell(Some(source.Code(code)))
    ["shell", file] -> Shell(Some(source.File(file)))
    ["tui"] -> Tui(None)
    ["tui", "-c", code] | ["tui", "--code", code] ->
      Tui(Some(source.Code(code)))
    ["tui", "-"] | ["tui", "--stdin"] -> Tui(Some(source.Stdin))
    ["tui", "#" <> _ as code] | ["tui", "@" <> _ as code] ->
      Tui(Some(source.Code(code)))
    ["tui", file] -> Tui(Some(source.File(file)))
    ["run", ..rest] -> run_args(rest, classes)
    ["eval", ..rest] -> eval_args(rest, classes)
    ["script", ..rest] -> script_args(rest, classes)
    ["check", ..rest] -> check_args(rest, classes)
    ["compile", ..rest] -> compile_args(rest, classes)
    ["parse", "-c", code] | ["parse", "--code", code] ->
      Parse(source.Code(code), classes: classes)
    ["parse", "-"] | ["parse", "--stdin"] ->
      Parse(source.Stdin, classes: classes)
    ["parse", "#" <> _ as code] | ["parse", "@" <> _ as code] ->
      Parse(source.Code(code), classes: classes)
    ["parse", file] -> Parse(source.File(file), classes: classes)
    ["elaborate"]
    | ["elaborate", "--help"]
    | ["elaborate", "-h"]
    | ["elaborate", "--table"] -> InvalidArguments(elaborate_usage)
    // inline program, class table on stdin
    ["elaborate", "-c", code, "--table", "-"]
    | ["elaborate", "--table", "-", "-c", code]
    | ["elaborate", "--code", code, "--table", "-"]
    | ["elaborate", "--table", "-", "--code", code] ->
      Elaborate(source.Code(code), source.Stdin)
    // inline program, class table from a file
    ["elaborate", "-c", code, "--table", table]
    | ["elaborate", "--table", table, "-c", code]
    | ["elaborate", "--code", code, "--table", table]
    | ["elaborate", "--table", table, "--code", code] ->
      Elaborate(source.Code(code), source.File(table))
    // program on stdin, class table from a file
    ["elaborate", "-", "--table", table]
    | ["elaborate", "--table", table, "-"]
    | ["elaborate", "--stdin", "--table", table]
    | ["elaborate", "--table", table, "--stdin"] ->
      Elaborate(source.Stdin, source.File(table))
    // program from a file, class table on stdin
    ["elaborate", file, "--table", "-"] | ["elaborate", "--table", "-", file] ->
      Elaborate(source.File(file), source.Stdin)
    // program and class table both from files
    ["elaborate", file, "--table", table]
    | ["elaborate", "--table", table, file] ->
      Elaborate(source.File(file), source.File(table))
    // no class table: an empty one, so every class name is a hole with nothing to pick
    ["elaborate", "-c", code] | ["elaborate", "--code", code] ->
      Elaborate(source.Code(code), source.Code("[]"))
    ["elaborate", "-"] | ["elaborate", "--stdin"] ->
      Elaborate(source.Stdin, source.Code("[]"))
    ["elaborate", file] -> Elaborate(source.File(file), source.Code("[]"))
    ["elaborate", ..] -> InvalidArguments(elaborate_usage)
    ["share", "-c", code] | ["share", "--code", code] ->
      Share(source.Code(code))
    ["share", "-"] | ["share", "--stdin"] -> Share(source.Stdin)
    ["share", file] -> Share(source.File(file))
    ["cid", "-c", code] | ["cid", "--code", code] -> Cid(source.Code(code))
    ["cid", "-"] | ["cid", "--stdin"] -> Cid(source.Stdin)
    ["cid", file] -> Cid(source.File(file))
    ["fetch", cid] -> Fetch(cid:)
    ["diff", ..rest] -> diff_args(rest)
    ["show", cid] -> Show(cid:)
    ["show", ..] -> InvalidArguments("usage: eyg show <cid>")
    ["rebuild", ..rest] -> rebuild_args(rest)
    ["attest", ..rest] -> attest_args(rest)
    ["bundle", ..rest] -> pack_args(rest, classes)
    ["add", ..rest] -> add_args(rest)
    ["lock", ..rest] -> lock_args(rest)
    ["upgrade", ..rest] -> upgrade_args(rest)
    ["publish", package, file] -> Publish(package:, file:)
    ["cultivar", ..rest] -> record_args(rest)
    // The old name is a redirect, not a mystery: `package` is now `cultivar`,
    // and the fall-through to a script run would name a file that does not
    // exist.
    ["package", ..] ->
      InvalidArguments(
        "`eyg package` is now `eyg cultivar`: a cultivar is the package - "
        <> "init, publish, show, resolve, procure; see `eyg --help`",
      )
    ["blame", name] -> Blame(name:)
    ["blame", ..] -> InvalidArguments("usage: eyg blame <name>")
    ["gc", ..rest] -> gc_args(rest)
    ["config", ..rest] -> config_args(rest)
    ["trust", ..rest] -> trust_args(rest)
    ["signatory", "initial", name] -> SignatoryInitial(name:)
    ["signatory", "list"] -> SignatoryList
    ["signatory", "show", alias] -> SignatoryShow(alias:)
    ["signatory", ..] ->
      InvalidArguments(
        "usage: eyg signatory initial <name> | eyg signatory list | eyg signatory show <name>",
      )
    ["overlay"] | ["overlay", "--help"] | ["overlay", "-h"] ->
      InvalidArguments(
        "usage: eyg overlay <file> | eyg overlay -c <code> | eyg overlay -",
      )
    ["overlay", "-c", code] | ["overlay", "--code", code] ->
      Overlay(source.Code(code))
    ["overlay", "-"] | ["overlay", "--stdin"] -> Overlay(source.Stdin)
    ["overlay", file] -> Overlay(source.File(file))
    // overlay doesn't support using a release or content reference as auth should not be included
    ["help"] | ["--help"] | ["-h"] -> Help
    ["version"] | ["--version"] | ["-V"] -> Version
    ["#" <> _ as code, ..arguments] | ["@" <> _ as code, ..arguments] ->
      Script(source.Code(code), arguments, None, classes)
    [file, ..arguments] -> Script(source.File(file), arguments, None, classes)
  }
}

pub const elaborate_usage =
  "usage: eyg elaborate <file> | - | -c <code> [--table <file> | --table -]"
  <> " (--classes is a synonym of --table)"

pub const help_text =
  "eyg — run EYG programs and interact with the EYG hub
usage: eyg [--format text|json] [<command> [<args>]]
commands:
  (no args)              start the shell
  shell <file>           start a shell with the file as shell config
  shell #<mod>, @<pkg>   start a shell with a module or cultivar (package) as shell config
  shell -, --stdin       start a shell with stdin as shell config
  shell -c, --code <code>start a shell with inline shell config
  tui                    start the tui
  tui <file>             start a tui with the file as shell config
  tui #<mod>, @<pkg>     start a tui with a module or cultivar as shell config
  tui -, --stdin         start a tui with stdin as shell config
  tui -c, --code <code>  start a tui with inline shell config
  script <file>          run the script from the provided file
  script -, --stdin      run a script read from stdin
  script -c, --code <code>
                         run a script from inline source
  script #<mod>, @<pkg>  run a script from a module or cultivar
  script --policy <m> <file> [args...]
                         run a script with every effect decided by the policy
                         module <m>
  <file> [args...]       run a script with the remaining CLI args
  #<cid> [args...]       run a script fetched by content id
  @<pkg> [args...]       run a script from a published cultivar
  eval <file>            evaluate and print an expression with no side effects
  eval -, --stdin        evaluate EYG source read from stdin
  eval -c, --code <code> evaluate inline EYG source with no side effects
  eval --policy <m>      load the policy module <m>, then evaluate as above
  eval #<mod>, @<pkg>    evaluate a module or cultivar
  check <file>           type check a script
  check -, --stdin       type check EYG source read from stdin
  check -c, --code <code>type check inline EYG source
  check #<mod>, @<pkg>   type check a module or cultivar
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
  run #<mod>, @<pkg>     run a module or cultivar
  compile <file>         compile a script to JavaScript
  compile -, --stdin     compile EYG source read from stdin
  compile -c, --code <code>
                         compile inline EYG source to JavaScript
  compile #<mod>, @<pkg> Compile a module or cultivar to JavaScript
  compile --refs <file>  resolve content references from <file>, a JSON map of
                         CID to module block; nothing else supplies a reference
  compile --offline      refuse every network fetch; references resolve from
                         the refs file, the block store, records and the
                         file system only
  parse <file>           parse EYG source from file and write JSON to stdout
  parse -, --stdin       parse EYG source read from stdin and write JSON to stdout
  parse -c, --code <code>parse inline EYG source and write JSON to stdout
  parse #<mod>, @<pkg>   parse a module or cultivar and write JSON to stdout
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
                         max age decide \"trusted\", \"expired - not trusted\",
                         \"issuer not in policy - not trusted\" or \"signature
                         invalid - not trusted\"; exit 0 only when at least one is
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
  bundle --entry <ref> --out <file> [--classes <table>]
                         bundle a module and its local imports into a .eygpkg file;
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
                        --from <origin> is the directory the key was seen at
                        and the one re-resolved through, --directory <kind>
                        records the directory kind (dns-txt, well-known, git)
                        the locator belongs to; a name with no pin never
                        resolves, and an existing pin refuses unless --force
                        overwrites it
  trust list             list the trusted keys
  trust --export <file>  write the whole pin set as one JSON document
  trust --import <file>  land a pin set; a name already pinned refuses the
                        import whole unless --force overwrites it
  config get <key>       print a saved config value (origin, origins)
  config set <key> <v>  save a value in ~/.config/eyg/config.toml (or
                        $EYG_CONFIG); trust values are never persisted
  config unset <key>     remove a saved config value
  config list            list every saved config value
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
declared flags (read from anywhere before the command's own arguments):
  --contract <file|cid>  the builtins contract the checker applies: the flag,
                         then $EYG_BUILTINS, then spec/builtins.json
  --ffi <module.mjs>     the host module a foreign-function interface (FFI)
                         declaration is satisfied by (guides/build/ffi_overview.md)
  --certificate <file>   a declarations file for an FFI declaration
environment:
  EYG_ORIGIN             override the hub origin (default: https://eyg.run)
  EYG_ORIGINS            semicolon-separated origin fallbacks, tried in order
                         when the hub does not serve a CID
"

// `--policy <module.eyg>` is a runner side flag: it is read before the source
// argument so one flag form covers every way of giving the program a source.
// `--answer <name>=<source>` is a runner side flag too, repeatable: it supplies
// the host answers `loam/link` checks and fills before any module code runs.
// The two do not combine yet - the policy path links separately - so the
// parser refuses the pairing instead of dropping either flag.
fn run_args(rest, classes) {
  case take_answers(rest, [], []) {
    Error(message) -> InvalidArguments(message)
    Ok(#(answers, remaining)) ->
      case list.contains(remaining, "--policy"), answers {
        True, [] -> run_source_args(remaining, answers, classes)
        True, _ ->
          InvalidArguments(
            "eyg run --answer does not combine with --policy yet; drop one of the two",
          )
        False, _ -> run_source_args(remaining, answers, classes)
      }
  }
}

/// Pull every `--answer <name>=<source>` out of `words`, wherever it sits among
/// the tool's own flags; the words that are not answers stay, in order, for the
/// source-form match. A pair without `=`, an empty name or source, or a
/// repeated name is refused rather than guessed at.
fn take_answers(
  words: List(String),
  answers: List(#(String, String)),
  keep: List(String),
) -> Result(#(List(#(String, String)), List(String)), String) {
  case words {
    [] -> Ok(#(list.reverse(answers), list.reverse(keep)))
    ["--answer"] ->
      Error("usage: eyg run --answer <name>=<source> [<file> | -c <code> | -]")
    ["--answer", pair, ..rest] ->
      case string.split_once(pair, "=") {
        Error(Nil) ->
          Error("an answer is `name=source`; `" <> pair <> "` has no `=`")
        Ok(#(name, code)) ->
          case name, code {
            "", _ -> Error("an answer needs a name before its `=`")
            _, "" -> Error("the answer for `" <> name <> "` is empty")
            _, _ ->
              case list.any(answers, fn(answer) { answer.0 == name }) {
                True ->
                  Error(
                    "a second answer for `"
                    <> name
                    <> "`; one answer per extern",
                  )
                False -> take_answers(rest, [#(name, code), ..answers], keep)
              }
          }
      }
    [word, ..rest] -> take_answers(rest, answers, [word, ..keep])
  }
}

fn run_source_args(
  rest: List(String),
  answers: List(#(String, String)),
  classes: Option(source.Input),
) {
  case rest {
    ["--policy", file, "-c", code]
    | ["--policy", file, "--code", code]
    | ["--policy", file, "#" <> _ as code]
    | ["--policy", file, "@" <> _ as code] ->
      Run(source.Code(code), Some(source.File(file)), answers, classes)
    ["--policy", file, "-"] | ["--policy", file, "--stdin"] ->
      Run(source.Stdin, Some(source.File(file)), answers, classes)
    ["--policy", file, program] ->
      Run(source.File(program), Some(source.File(file)), answers, classes)
    ["--policy"] ->
      InvalidArguments(
        "usage: eyg run --policy <module.eyg> <file> | -c <code> | -",
      )
    ["-c", code] | ["--code", code] ->
      Run(source.Code(code), None, answers, classes)
    ["-"] | ["--stdin"] -> Run(source.Stdin, None, answers, classes)
    ["#" <> _ as code] | ["@" <> _ as code] ->
      Run(source.Code(code), None, answers, classes)
    [file] -> Run(source.File(file), None, answers, classes)
    [] -> InvalidArguments("usage: eyg run <file> | -c <code> | -")
    [_, ..] -> InvalidArguments("usage: eyg run <file> | -c <code> | -")
  }
}

fn eval_args(rest, classes) {
  case rest {
    ["--policy", file, "-c", code]
    | ["--policy", file, "--code", code]
    | ["--policy", file, "#" <> _ as code]
    | ["--policy", file, "@" <> _ as code] ->
      Eval(source.Code(code), Some(source.File(file)), classes)
    ["--policy", file, "-"] | ["--policy", file, "--stdin"] ->
      Eval(source.Stdin, Some(source.File(file)), classes)
    ["--policy", file, program] ->
      Eval(source.File(program), Some(source.File(file)), classes)
    ["--policy"] ->
      InvalidArguments(
        "usage: eyg eval --policy <module.eyg> <file> | -c <code> | -",
      )
    ["-c", code] | ["--code", code] -> Eval(source.Code(code), None, classes)
    ["-"] | ["--stdin"] -> Eval(source.Stdin, None, classes)
    ["#" <> _ as code] | ["@" <> _ as code] ->
      Eval(source.Code(code), None, classes)
    [file] -> Eval(source.File(file), None, classes)
    [] -> InvalidArguments("usage: eyg eval <file> | -c <code> | -")
    [_, ..] -> InvalidArguments("usage: eyg eval <file> | -c <code> | -")
  }
}

fn script_args(rest, classes) {
  case rest {
    ["--policy", _] | ["--policy"] ->
      InvalidArguments(
        "usage: eyg script --policy <module.eyg> <file> [args...]",
      )
    ["--policy", file, "-c", code, ..arguments]
    | ["--policy", file, "--code", code, ..arguments]
    | ["--policy", file, "#" <> _ as code, ..arguments]
    | ["--policy", file, "@" <> _ as code, ..arguments] ->
      Script(source.Code(code), arguments, Some(source.File(file)), classes)
    ["--policy", file, "-", ..arguments]
    | ["--policy", file, "--stdin", ..arguments] ->
      Script(source.Stdin, arguments, Some(source.File(file)), classes)
    ["--policy", file, program, ..arguments] ->
      Script(source.File(program), arguments, Some(source.File(file)), classes)
    ["-c", code, ..arguments] | ["--code", code, ..arguments] ->
      Script(source.Code(code), arguments, None, classes)
    ["-", ..arguments] | ["--stdin", ..arguments] ->
      Script(source.Stdin, arguments, None, classes)
    ["#" <> _ as code, ..arguments] | ["@" <> _ as code, ..arguments] ->
      Script(source.Code(code), arguments, None, classes)
    [file, ..arguments] -> Script(source.File(file), arguments, None, classes)
    [] -> InvalidArguments("usage: eyg script <file> [args...]")
  }
}

// `eyg bundle --entry <ref> --out <file>`: the entry is a source reference in
// the tool's usual forms - a file, `-` for stdin, or a `#<cid>` / `@<pkg>`
// content reference - and the output is where the bundle is written. One form,
// no flags in any other order: a packing command that guesses which word is
// which is a command that writes bundles to the wrong place.
const pack_usage =
  "usage: eyg bundle --entry <ref> --out <file.eygpkg> [--classes <table>]"

fn pack_args(rest, classes) {
  case rest {
    ["--entry", entry, "--out", out] -> pack_entry(entry, out, classes)
    _ -> InvalidArguments(pack_usage)
  }
}

fn pack_entry(
  entry: String,
  out: String,
  classes: Option(source.Input),
) -> Args {
  case entry {
    "" -> InvalidArguments(pack_usage)
    "-" | "--stdin" -> out_or_usage(out, Pack(source.Stdin, out:, classes:))
    "#" <> _ as code | "@" <> _ as code ->
      out_or_usage(out, Pack(source.Code(code), out:, classes:))
    path -> out_or_usage(out, Pack(source.File(path), out:, classes:))
  }
}

fn out_or_usage(out: String, packed: Args) -> Args {
  case out {
    "" -> InvalidArguments(pack_usage)
    _ -> packed
  }
}

// `eyg check --offline`: a check served entirely from what is on disk - the
// block store, the record registry and the file system. The hub is refused,
// so a reference that is not local is named, not fetched.
const check_usage = "usage: eyg check <file> | -c <code> | - [--offline]"

fn check_args(rest: List(String), classes: Option(source.Input)) -> Args {
  case take_check_flags(rest, False, []) {
    Error(message) -> InvalidArguments(message)
    Ok(#(offline, remaining)) ->
      case check_source(remaining) {
        Error(message) -> InvalidArguments(message)
        Ok(input) -> Check(input:, classes:, offline:)
      }
  }
}

fn take_check_flags(
  words: List(String),
  offline: Bool,
  keep: List(String),
) -> Result(#(Bool, List(String)), String) {
  case words {
    [] -> Ok(#(offline, list.reverse(keep)))
    ["--offline", ..rest] -> take_check_flags(rest, True, keep)
    // A word that is not the flag stays for the source-form match, which
    // refuses it with the usage line.
    [word, ..rest] -> take_check_flags(rest, offline, [word, ..keep])
  }
}

fn check_source(words: List(String)) -> Result(source.Input, String) {
  case words {
    ["-c", code] | ["--code", code] -> Ok(source.Code(code))
    ["-"] | ["--stdin"] -> Ok(source.Stdin)
    ["#" <> _ as code] | ["@" <> _ as code] -> Ok(source.Code(code))
    [file] -> Ok(source.File(file))
    [] | [_, ..] -> Error(check_usage)
  }
}

// `eyg compile`'s own flags: `--refs <file>` names the hermetic reference map,
// `--offline` forbids the network. The flags may sit anywhere among the source
// words; the source itself is exactly one of the usual forms, and anything left
// over is a usage error rather than a guess.
const compile_usage =
  "usage: eyg compile <file> | -c <code> | - [--refs <file>] [--offline] [--module] [--uncurried] [--answer <name>=<source>] [--extern <name>=<module>:<export>:<arity>]"

fn compile_args(rest: List(String), classes: Option(source.Input)) -> Args {
  let module = list.contains(rest, "--module")
  let uncurried = list.contains(rest, "--uncurried")
  let words =
    list.filter(rest, fn(word) { word != "--module" && word != "--uncurried" })
  case take_compile_flags(words, None, False, [], [], []) {
    Error(message) -> InvalidArguments(message)
    Ok(#(refs, offline, remaining, answers, externs)) ->
      case compile_source(remaining) {
        Error(message) -> InvalidArguments(message)
        Ok(input) ->
          Compile(
            input:,
            classes:,
            refs:,
            offline:,
            module:,
            uncurried:,
            answers:,
            externs:,
          )
      }
  }
}

fn take_compile_flags(
  words: List(String),
  refs: Option(String),
  offline: Bool,
  keep: List(String),
  answers: List(#(String, String)),
  externs: List(#(String, String, String, Int)),
) -> Result(
  #(
    Option(String),
    Bool,
    List(String),
    List(#(String, String)),
    List(#(String, String, String, Int)),
  ),
  String,
) {
  case words {
    [] ->
      Ok(#(
        refs,
        offline,
        list.reverse(keep),
        list.reverse(answers),
        list.reverse(externs),
      ))
    ["--refs"] -> Error(compile_usage <> "; --refs needs a file")
    ["--refs", file, ..rest] ->
      case refs {
        Some(_) -> Error(compile_usage <> "; one --refs file per compile")
        None ->
          take_compile_flags(rest, Some(file), offline, keep, answers, externs)
      }
    ["--offline", ..rest] ->
      take_compile_flags(rest, refs, True, keep, answers, externs)
    ["--answer"] -> Error(compile_usage <> "; --answer needs <name>=<source>")
    ["--answer", pair, ..rest] ->
      case string.split_once(pair, "=") {
        Error(Nil) ->
          Error("an answer is `name=source`; `" <> pair <> "` has no `=`")
        Ok(#(name, code)) ->
          case name, code {
            "", _ -> Error("an answer needs a name before its `=`")
            _, "" -> Error("the answer for `" <> name <> "` is empty")
            _, _ ->
              take_compile_flags(
                rest,
                refs,
                offline,
                keep,
                [#(name, code), ..answers],
                externs,
              )
          }
      }
    ["--extern"] ->
      Error(
        compile_usage <> "; --extern needs <name>=<module>:<export>:<arity>",
      )
    ["--extern", pair, ..rest] ->
      case parse_extern_answer(pair) {
        Error(message) -> Error(message)
        Ok(entry) ->
          take_compile_flags(rest, refs, offline, keep, answers, [
            #(entry.0, entry.1, entry.2, entry.3),
            ..externs
          ])
      }
    // A word that is neither a known flag nor a source form stays for the
    // source-form match, which refuses it with the usage line.
    [word, ..rest] ->
      take_compile_flags(rest, refs, offline, [word, ..keep], answers, externs)
  }
}

/// A `--extern` answer: `<name>=<module>:<export>:<arity>`. The arity is
/// bounded to 1..4, the `max_host_arity` ceiling the interpreter's
/// marshalling ladder enforces (`contract.max_host_arity`); a declaration
/// above it is accepted by the checker and truncated by the machine.
fn parse_extern_answer(
  pair: String,
) -> Result(#(String, String, String, Int), String) {
  case string.split_once(pair, "=") {
    Error(Nil) ->
      Error(
        "an extern answer is `name=module:export:arity`; `"
        <> pair
        <> "` has no `=`",
      )
    Ok(#(name, rest)) ->
      case name, string.split(rest, ":") {
        "", _ -> Error("an extern answer needs a name before its `=`")
        _, [module, export, arity_text] ->
          case module, export, int.parse(arity_text) {
            "", _, _ ->
              Error("an extern answer needs a module: `" <> pair <> "`")
            _, "", _ ->
              Error("an extern answer needs an export: `" <> pair <> "`")
            _, _, Error(_) ->
              Error("an extern answer needs an integer arity: `" <> pair <> "`")
            _, _, Ok(arity) ->
              case arity < 1 || arity > 4 {
                True ->
                  Error(
                    "!"
                    <> name
                    <> " declares arity "
                    <> int.to_string(arity)
                    <> "; a host function declares between 1 and 4 arguments",
                  )
                False -> Ok(#(name, module, export, arity))
              }
          }
        _, _ ->
          Error(
            "an extern answer is `name=module:export:arity`; `" <> pair <> "`",
          )
      }
  }
}

fn compile_source(words: List(String)) -> Result(source.Input, String) {
  case words {
    ["-c", code] | ["--code", code] -> Ok(source.Code(code))
    ["-"] | ["--stdin"] -> Ok(source.Stdin)
    ["#" <> _ as code] | ["@" <> _ as code] -> Ok(source.Code(code))
    [file] -> Ok(source.File(file))
    [] | [_, ..] -> Error(compile_usage)
  }
}

// `eyg add <file>` records the bundle under its file stem; `--as <name>` names
// it instead. The record write is what `eyg run @<name>` resolves through, so
// the name rules are the record's rules.
fn add_args(rest) {
  case rest {
    [file] -> Add(file:, name: None)
    [file, "--as", name] -> Add(file:, name: Some(name))
    ["--as", name, file] -> Add(file:, name: Some(name))
    _ -> InvalidArguments("usage: eyg add <file.eygpkg> [--as <name>]")
  }
}

// `eyg cultivar init|publish|show|resolve|procure`: the publisher ceremony
// of the record tier and the sourcing command. Flags may sit in any order
// after the subcommand and the name; `--release <token>=<cid>` repeats, the
// other flags do not.
const record_usage =
  "usage: eyg cultivar init <name> [--key <alias> ...] [--threshold <n>] [--next <keyid>] --release <token>=<cid> [--release <token>=<cid> ...] [--latest <token>] [--directory <origin>] [--token-env <VAR>] [--gateway <origin> ...] [--domain <domain>] [--witness <ots-file>]"
  <> " | eyg cultivar publish <name> [--key <alias> ...] [--threshold <n>] [--next <keyid>] [--rotate <alias>] [--release <token>=<cid> ...] [--latest <token>] [--directory <origin>] [--token-env <VAR>] [--gateway <origin> ...] [--domain <domain>] [--witness <ots-file>]"
  <> " | eyg cultivar show <name>"
  <> " | eyg cultivar procure <name>"
  <> " | eyg cultivar resolve <name> --directory <origin> (--fingerprint <fp> | --key <pubkey>) [--force]"

// `eyg cultivar resolve <name> --directory <origin> (--fingerprint <fp> |
// --key <pubkey>) [--force]`: the first-contact ceremony. The flags may sit
// in any order after the name; which key form the consumer chose is
// checked by the ceremony, not here.
const resolve_usage =
  "usage: eyg cultivar resolve <name> --directory <origin> (--fingerprint <fp> | --key <pubkey>) [--force]"

// `eyg cultivar procure <name>`: the user-facing sourcing command - resolve
// a name from the directory and land its module in the store.
const procure_usage =
  "usage: eyg cultivar procure <name> - resolve a name from the directory and land its module in the store"

type ResolveFlags {
  ResolveFlags(
    anchor: Option(String),
    fingerprint: Option(String),
    key: Option(String),
    force: Bool,
  )
}

fn resolve_flags(words: List(String)) -> Result(ResolveFlags, String) {
  resolve_flags_go(words, ResolveFlags(None, None, None, False))
}

fn resolve_flags_go(
  words: List(String),
  flags: ResolveFlags,
) -> Result(ResolveFlags, String) {
  case words {
    [] -> Ok(flags)
    ["--directory"] ->
      Error("--directory needs an origin: --directory <origin>")
    ["--directory", directory, ..rest] ->
      case flags.anchor {
        Some(_) -> Error("--directory given twice; the directory is one origin")
        None ->
          resolve_flags_go(rest, ResolveFlags(..flags, anchor: Some(directory)))
      }
    ["--fingerprint"] ->
      Error("--fingerprint needs a fingerprint: --fingerprint <fp>")
    ["--fingerprint", fp, ..rest] ->
      case flags.fingerprint {
        Some(_) -> Error("--fingerprint given twice")
        None ->
          resolve_flags_go(rest, ResolveFlags(..flags, fingerprint: Some(fp)))
      }
    ["--key"] -> Error("--key needs a key: --key <pubkey>")
    ["--key", key, ..rest] ->
      case flags.key {
        Some(_) -> Error("--key given twice")
        None -> resolve_flags_go(rest, ResolveFlags(..flags, key: Some(key)))
      }
    ["--force"] -> resolve_flags_go([], ResolveFlags(..flags, force: True))
    [other, ..] -> Error("unknown flag '" <> other <> "': " <> resolve_usage)
  }
}

type RecordFlags {
  RecordFlags(
    keys: List(String),
    threshold: Option(Int),
    next: Option(String),
    rotate: Option(String),
    anchor: Option(String),
    token_env: Option(String),
    releases: List(#(String, String)),
    latest: Option(String),
    gateways: List(String),
    domain: Option(String),
    witness: Option(String),
  )
}

fn gc_args(rest: List(String)) -> Args {
  case rest {
    [] -> Gc(sweep: False)
    ["--sweep"] -> Gc(sweep: True)
    _ -> InvalidArguments("usage: eyg gc [--sweep]")
  }
}

fn record_args(rest: List(String)) -> Args {
  case rest {
    ["show", name] -> RecordShow(name:)
    ["show", ..] -> InvalidArguments("usage: eyg cultivar show <name>")
    ["procure", name] -> CultivarProcure(name:)
    ["procure", ..] ->
      InvalidArguments("procure needs a name: " <> procure_usage)
    ["init", name, ..flags] ->
      case record_flags(flags) {
        Error(message) -> InvalidArguments(message)
        Ok(flags) ->
          RecordInit(
            name:,
            keys: flags.keys,
            threshold: flags.threshold,
            next: flags.next,
            rotate: flags.rotate,
            anchor: flags.anchor,
            token_env: flags.token_env,
            releases: flags.releases,
            latest: flags.latest,
            gateways: flags.gateways,
            domain: flags.domain,
            witness: flags.witness,
          )
      }
    ["publish", name, ..flags] ->
      case record_flags(flags) {
        Error(message) -> InvalidArguments(message)
        Ok(flags) ->
          RecordPublish(
            name:,
            keys: flags.keys,
            threshold: flags.threshold,
            next: flags.next,
            rotate: flags.rotate,
            anchor: flags.anchor,
            token_env: flags.token_env,
            releases: flags.releases,
            latest: flags.latest,
            gateways: flags.gateways,
            domain: flags.domain,
            witness: flags.witness,
          )
      }
    ["resolve", name, ..flags] ->
      case resolve_flags(flags) {
        Error(message) -> InvalidArguments(message)
        Ok(flags) ->
          PackageResolve(
            name: name,
            anchor: flags.anchor,
            fingerprint: flags.fingerprint,
            key: flags.key,
            force: flags.force,
          )
      }
    ["resolve"] -> InvalidArguments("resolve needs a name: " <> resolve_usage)
    ["init"] | ["publish"] ->
      InvalidArguments("the record ceremony needs a name: " <> record_usage)
    _ -> InvalidArguments(record_usage)
  }
}

fn record_flags(words: List(String)) -> Result(RecordFlags, String) {
  record_flags_go(
    words,
    RecordFlags([], None, None, None, None, None, [], None, [], None, None),
  )
}

fn record_flags_go(
  words: List(String),
  flags: RecordFlags,
) -> Result(RecordFlags, String) {
  case words {
    [] -> Ok(flags)
    ["--key"] -> Error("--key needs a signatory alias: --key <alias>")
    ["--key", alias, ..rest] ->
      record_flags_go(
        rest,
        RecordFlags(..flags, keys: list.append(flags.keys, [alias])),
      )
    ["--threshold"] -> Error("--threshold needs a number: --threshold <n>")
    ["--threshold", value, ..rest] ->
      case int.parse(value) {
        Error(_) -> Error("--threshold needs a number: --threshold <n>")
        Ok(n) ->
          case repeated("--threshold", flags.threshold) {
            Error(message) -> Error(message)
            Ok(Nil) ->
              record_flags_go(rest, RecordFlags(..flags, threshold: Some(n)))
          }
      }
    ["--next"] -> Error("--next needs a successor key id: --next <keyid>")
    ["--next", keyid, ..rest] ->
      case repeated("--next", flags.next) {
        Error(message) -> Error(message)
        Ok(Nil) ->
          record_flags_go(rest, RecordFlags(..flags, next: Some(keyid)))
      }
    ["--rotate"] -> Error("--rotate needs a signatory alias: --rotate <alias>")
    ["--rotate", alias, ..rest] ->
      case repeated("--rotate", flags.rotate) {
        Error(message) -> Error(message)
        Ok(Nil) ->
          record_flags_go(rest, RecordFlags(..flags, rotate: Some(alias)))
      }
    ["--directory"] ->
      Error("--directory needs an origin: --directory <origin>")
    ["--directory", directory, ..rest] ->
      case repeated("--directory", flags.anchor) {
        Error(message) -> Error(message)
        Ok(Nil) ->
          record_flags_go(rest, RecordFlags(..flags, anchor: Some(directory)))
      }
    ["--token-env"] ->
      Error("--token-env needs a variable name: --token-env <VAR>")
    ["--token-env", name, ..rest] ->
      case repeated("--token-env", flags.token_env) {
        Error(message) -> Error(message)
        Ok(Nil) ->
          record_flags_go(rest, RecordFlags(..flags, token_env: Some(name)))
      }
    ["--release"] ->
      Error("a release is `token=<cid>`: --release <token>=<cid>")
    ["--release", pair, ..rest] ->
      case string.split_once(pair, "=") {
        Error(Nil) ->
          Error("a release is `token=<cid>`; `" <> pair <> "` has no `=`")
        Ok(#(token, cid)) ->
          case token, cid {
            "", _ -> Error("a release needs a token before its `=`")
            _, "" -> Error("the release `" <> token <> "` has no CID")
            _, _ ->
              record_flags_go(
                rest,
                RecordFlags(
                  ..flags,
                  releases: list.append(flags.releases, [#(token, cid)]),
                ),
              )
          }
      }
    ["--latest"] -> Error("--latest needs a token: --latest <token>")
    ["--latest", token, ..rest] ->
      case repeated("--latest", flags.latest) {
        Error(message) -> Error(message)
        Ok(Nil) ->
          record_flags_go(rest, RecordFlags(..flags, latest: Some(token)))
      }
    // The carriage ladder (ns/2): repeatable, and validated at publish time
    // - every entry must be an https origin that answers a probe fetch.
    ["--gateway"] -> Error("--gateway needs an origin: --gateway <origin>")
    ["--gateway", url, ..rest] ->
      record_flags_go(
        rest,
        RecordFlags(..flags, gateways: list.append(flags.gateways, [url])),
      )
    // The domain field (ns/2): given once, validated at publish time - a
    // DNS hostname in shape (ns.domain_problem), normalised before signing.
    // The bidirectional proof's enforcement is gated on the M1.5 merge;
    // the field itself ships now (spec/ns_format.md, ns/2 `domain`).
    ["--domain"] -> Error("--domain needs a domain: --domain <domain>")
    ["--domain", domain, ..rest] ->
      case repeated("--domain", flags.domain) {
        Error(message) -> Error(message)
        Ok(Nil) ->
          record_flags_go(rest, RecordFlags(..flags, domain: Some(domain)))
      }
    // The head-witness sidecar (T18): a `.ots` proof file attached to the
    // record this ceremony signs. Given once; the file is read before
    // anything is signed (a bad edit does not land) and attached after the
    // record lands. No calendar submission happens here: the submission
    // wire format is unverified and the first real submission is
    // operator-gated (witness.gleam's module header).
    ["--witness"] -> Error("--witness needs a file: --witness <ots-file>")
    ["--witness", path, ..rest] ->
      case repeated("--witness", flags.witness) {
        Error(message) -> Error(message)
        Ok(Nil) ->
          record_flags_go(rest, RecordFlags(..flags, witness: Some(path)))
      }
    [other, ..] ->
      Error("`" <> other <> "` is not a record flag; " <> record_usage)
  }
}

fn repeated(flag: String, seen: Option(a)) -> Result(Nil, String) {
  case seen {
    Some(_) -> Error("a second " <> flag <> "; " <> flag <> " is given once")
    None -> Ok(Nil)
  }
}

const trust_usage =
  "usage: eyg trust <name> <pubkey> --from <origin> [--directory <dns-txt|well-known|git>] [--force] | eyg trust list | eyg trust --export <file> | eyg trust --import <file> [--force]"

type TrustFlags {
  TrustFlags(
    name: Option(String),
    public_key: Option(String),
    from: Option(String),
    force: Bool,
    anchor_kind: Option(String),
  )
}

fn trust_args(rest: List(String)) -> Args {
  case rest {
    [] -> InvalidArguments(trust_usage)
    ["list"] -> TrustList
    ["--export", file] -> TrustExport(file:)
    ["--export"] ->
      InvalidArguments("`--export` needs a file: `eyg trust --export <file>`")
    ["--import", file, ..flags] ->
      case trust_import_flags(flags) {
        Error(message) -> InvalidArguments(message)
        Ok(force) -> TrustImport(file:, force:)
      }
    ["--import"] ->
      InvalidArguments("`--import` needs a file: `eyg trust --import <file>`")
    _ -> trust_add(rest)
  }
}

pub const config_usage =
  "usage: eyg config get <key> | eyg config set <key> <value> | eyg config unset <key> | eyg config list"

fn config_args(rest: List(String)) -> Args {
  case rest {
    ["get", key] -> ConfigGet(key:)
    ["get"] ->
      InvalidArguments("`eyg config get` needs a key: " <> config_usage)
    ["set", key, value] -> ConfigSet(key:, value:)
    ["set", _] ->
      InvalidArguments(
        "`eyg config set` needs a key and a value: " <> config_usage,
      )
    ["set"] ->
      InvalidArguments(
        "`eyg config set` needs a key and a value: " <> config_usage,
      )
    ["unset", key] -> ConfigUnset(key:)
    ["unset"] ->
      InvalidArguments("`eyg config unset` needs a key: " <> config_usage)
    ["list"] -> ConfigList
    _ -> InvalidArguments(config_usage)
  }
}

fn trust_import_flags(words: List(String)) -> Result(Bool, String) {
  case words {
    [] -> Ok(False)
    ["--force"] -> Ok(True)
    [other, ..] ->
      Error("`" <> other <> "` is not a trust flag; " <> trust_usage)
  }
}

fn trust_add(words: List(String)) -> Args {
  trust_add_go(words, TrustFlags(None, None, None, False, None))
}

fn trust_add_go(words: List(String), flags: TrustFlags) -> Args {
  case words {
    [] ->
      case flags.name, flags.public_key, flags.from {
        Some(name), Some(public_key), Some(from) ->
          TrustAdd(
            name:,
            public_key:,
            from:,
            force: flags.force,
            anchor_kind: flags.anchor_kind,
          )
        _, _, _ ->
          InvalidArguments(
            "the trust ceremony needs a name, a public key, and --from <origin>: "
            <> trust_usage,
          )
      }
    ["--from"] -> InvalidArguments("--from needs a locator: --from <origin>")
    ["--from", locator, ..rest] ->
      case repeated("--from", flags.from) {
        Error(message) -> InvalidArguments(message)
        Ok(Nil) -> trust_add_go(rest, TrustFlags(..flags, from: Some(locator)))
      }
    ["--directory"] ->
      InvalidArguments(
        "--directory needs a kind: --directory <dns-txt|well-known|git>",
      )
    ["--directory", kind, ..rest] ->
      case repeated("--directory", flags.anchor_kind) {
        Error(message) -> InvalidArguments(message)
        Ok(Nil) ->
          trust_add_go(rest, TrustFlags(..flags, anchor_kind: Some(kind)))
      }
    ["--force", ..rest] -> trust_add_go(rest, TrustFlags(..flags, force: True))
    [word, ..rest] ->
      case flags.name {
        None -> trust_add_go(rest, TrustFlags(..flags, name: Some(word)))
        Some(_) ->
          case flags.public_key {
            None ->
              trust_add_go(rest, TrustFlags(..flags, public_key: Some(word)))
            Some(_) -> InvalidArguments("too many arguments: " <> trust_usage)
          }
      }
  }
}

// `eyg lock <src>` pins what the source's `@name` references resolve to;
// `--verify` diffs the pins against a fresh resolution instead; `--merge`
// takes three lockfile paths and is the git merge driver, not a source form.
// A `#<cid>` or `@<pkg>` source is refused: a lockfile needs a home beside a
// project source, and neither reference form has one.
const lock_usage =
  "usage: eyg lock <file> | -c <code> | - [--verify] | --merge <base> <ours> <theirs>"

const lock_merge_usage = "usage: eyg lock --merge <base> <ours> <theirs>"

const upgrade_usage =
  "usage: eyg upgrade <name> <src>   upgrade one pinned name\n"
  <> "       eyg upgrade <src>          upgrade every lockfile pin\n"
  <> "       eyg upgrade --iface <cid>  supply the interface identity a pin\n"
  <> "                                 does not carry (single-name form)"

fn upgrade_args(rest: List(String)) -> Args {
  case take_upgrade_flags(rest, None, []) {
    Error(message) -> InvalidArguments(message)
    Ok(#(iface, positional)) ->
      case positional {
        [] -> InvalidArguments(upgrade_usage)
        // A bare `@name` names a cultivar but no program: the upgrade proves
        // against the program, so the source is not optional.
        ["@" <> _] ->
          InvalidArguments(
            "@<name> names a cultivar but no program: the upgrade proves "
            <> "against the program - pass its source:\n"
            <> upgrade_usage,
          )
        ["-"] | ["--stdin"] -> Upgrade(input: source.Stdin, name: None, iface:)
        [word] -> Upgrade(input: source.File(word), name: None, iface:)
        [word, ..source_words] ->
          case upgrade_source(source_words) {
            Error(message) -> InvalidArguments(message)
            Ok(input) -> Upgrade(input:, name: Some(word), iface:)
          }
      }
  }
}

fn take_upgrade_flags(
  words: List(String),
  iface: Option(String),
  keep: List(String),
) -> Result(#(Option(String), List(String)), String) {
  case words {
    [] -> Ok(#(iface, list.reverse(keep)))
    ["--iface", cid, ..rest] -> take_upgrade_flags(rest, Some(cid), keep)
    ["--iface"] -> Error("--iface needs a CID: --iface <cid>")
    [word, ..rest] -> take_upgrade_flags(rest, iface, [word, ..keep])
  }
}

fn upgrade_source(words: List(String)) -> Result(source.Input, String) {
  case words {
    ["-c", code] | ["--code", code] -> Ok(source.Code(code))
    ["-"] | ["--stdin"] -> Ok(source.Stdin)
    [file] -> Ok(source.File(file))
    [] | [_, ..] -> Error(upgrade_usage)
  }
}

// `eyg rebuild <cid> [--out <file>]`: the independent rebuilder. The CID is
// the block the rebuild verifies; --out is where the attestation's bytes land.
const rebuild_usage = "usage: eyg rebuild <cid> [--out <file>]"

fn rebuild_args(rest: List(String)) -> Args {
  case rest {
    [cid] -> Rebuild(cid:, out: None)
    [cid, "--out", out] -> Rebuild(cid:, out: Some(out))
    _ -> InvalidArguments(rebuild_usage)
  }
}

// `eyg attest show|verify|add|sign`: the attestation ecosystem tooling.
// Each subcommand takes its own positional word and, for verify and sign,
// its own flags; an unknown subcommand or a malformed flag set is refused
// with the whole surface named.
const attest_usage =
  "usage: eyg attest show <cid> | eyg attest verify <cid> [--policy <file>]"
  <> " | eyg attest add <file> | eyg attest sign <statement> --key <pem> --out <record>"

fn attest_args(rest: List(String)) -> Args {
  case rest {
    ["show", cid] -> AttestShow(cid:)
    ["show", ..] -> InvalidArguments("usage: eyg attest show <cid>")
    ["verify", cid, ..flags] -> verify_args(cid, flags)
    ["verify"] ->
      InvalidArguments("attest verify needs a CID: " <> attest_usage)
    ["add", file] -> AttestAdd(file:)
    ["add", ..] -> InvalidArguments("usage: eyg attest add <file>")
    ["sign", statement, ..flags] -> sign_args(statement, flags)
    ["sign"] ->
      InvalidArguments("attest sign needs a statement file: " <> attest_usage)
    _ -> InvalidArguments(attest_usage)
  }
}

fn verify_args(cid: String, flags: List(String)) -> Args {
  case flags {
    [] -> AttestVerify(cid:, policy: None)
    ["--policy"] ->
      InvalidArguments("--policy needs a policy file: --policy <file>")
    ["--policy", policy] -> AttestVerify(cid:, policy: Some(policy))
    [other, ..] ->
      InvalidArguments(
        "`" <> other <> "` is not an attest verify flag; " <> attest_usage,
      )
  }
}

fn sign_args(statement: String, flags: List(String)) -> Args {
  case sign_flags(flags, None, None) {
    Error(message) -> InvalidArguments(message)
    Ok(#(Some(key), Some(out))) -> AttestSign(statement:, key:, out:)
    Ok(_) -> InvalidArguments(attest_usage)
  }
}

fn sign_flags(
  words: List(String),
  key: Option(String),
  out: Option(String),
) -> Result(#(Option(String), Option(String)), String) {
  case words {
    [] -> Ok(#(key, out))
    ["--key"] -> Error("--key needs a PEM private key file: --key <file>")
    ["--key", path, ..rest] ->
      case repeated("--key", key) {
        Error(message) -> Error(message)
        Ok(Nil) -> sign_flags(rest, Some(path), out)
      }
    ["--out"] -> Error("--out needs a record file: --out <file>")
    ["--out", path, ..rest] ->
      case repeated("--out", out) {
        Error(message) -> Error(message)
        Ok(Nil) -> sign_flags(rest, key, Some(path))
      }
    [other, ..] ->
      Error("`" <> other <> "` is not an attest sign flag; " <> attest_usage)
  }
}

// `eyg diff <cid> <cid> [--consumer <src>]`: the review tooling. The two
// positional words are CIDs - content addresses, not sources - and the
// consumer is the one optional source the reach trace reads.
const diff_usage =
  "usage: eyg diff <cid> <cid> [--consumer <file> | -c <code> | -]"

fn diff_args(rest: List(String)) -> Args {
  case take_diff_flags(rest, None, []) {
    Error(message) -> InvalidArguments(message)
    Ok(#(consumer, positional)) ->
      case positional {
        [before, after] -> Diff(before:, after:, consumer:)
        _ -> InvalidArguments(diff_usage)
      }
  }
}

fn take_diff_flags(
  words: List(String),
  consumer: Option(source.Input),
  keep: List(String),
) -> Result(#(Option(source.Input), List(String)), String) {
  case words {
    [] -> Ok(#(consumer, list.reverse(keep)))
    ["--consumer", "-c", code, ..rest]
    | ["--consumer", "--code", code, ..rest] ->
      diff_consumer(consumer, rest, Some(source.Code(code)), keep)
    ["--consumer", "-", ..rest] ->
      diff_consumer(consumer, rest, Some(source.Stdin), keep)
    ["--consumer", file, ..rest] ->
      diff_consumer(consumer, rest, Some(source.File(file)), keep)
    ["--consumer"] ->
      Error("--consumer needs a source: --consumer <file> | -c <code> | -")
    [word, ..rest] -> take_diff_flags(rest, consumer, [word, ..keep])
  }
}

fn diff_consumer(
  seen: Option(source.Input),
  rest: List(String),
  supplied: Option(source.Input),
  keep: List(String),
) -> Result(#(Option(source.Input), List(String)), String) {
  case seen {
    Some(_) -> Error("a second --consumer; one consumer per diff")
    None -> take_diff_flags(rest, supplied, keep)
  }
}

fn lock_args(rest: List(String)) -> Args {
  case rest {
    ["--merge", base, ours, theirs] -> LockMerge(base:, ours:, theirs:)
    ["--merge", ..] -> InvalidArguments(lock_merge_usage)
    _ ->
      case take_lock_flags(rest, False, []) {
        Error(message) -> InvalidArguments(message)
        Ok(#(verify, remaining)) ->
          case lock_source(remaining) {
            Error(message) -> InvalidArguments(message)
            Ok(input) -> Lock(input:, verify:)
          }
      }
  }
}

fn take_lock_flags(
  words: List(String),
  verify: Bool,
  keep: List(String),
) -> Result(#(Bool, List(String)), String) {
  case words {
    [] -> Ok(#(verify, list.reverse(keep)))
    ["--verify", ..rest] -> take_lock_flags(rest, True, keep)
    // A word that is not the flag stays for the source-form match, which
    // refuses it with the usage line.
    [word, ..rest] -> take_lock_flags(rest, verify, [word, ..keep])
  }
}

fn lock_source(words: List(String)) -> Result(source.Input, String) {
  case words {
    ["-c", code] | ["--code", code] -> Ok(source.Code(code))
    ["-"] | ["--stdin"] -> Ok(source.Stdin)
    ["#" <> _, ..] | ["@" <> _, ..] -> Error(lock_usage)
    [file] -> Ok(source.File(file))
    [] | [_, ..] -> Error(lock_usage)
  }
}
