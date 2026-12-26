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
  Check(input: source.Input, classes: Option(source.Input))
  Compile(input: source.Input, classes: Option(source.Input))
  Parse(input: source.Input, classes: Option(source.Input))
  Elaborate(input: source.Input, table: source.Input)
  Share(input: source.Input)
  Bundle(
    entry: source.Input,
    out: String,
    classes: Option(source.Input),
    with_source: Bool,
  )
  Add(file: String, name: Option(String))
  Fetch(cid: String)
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
  PacketProcure(name: String)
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
  HelpCommand(name: String)
  Version
  /// `eyg completions script [SHELL]`: print a shell completion script
  /// derived from the Command records.
  Completions(shell: Option(String))
  /// `eyg __complete <words...> <partial>`: the hidden completion
  /// fallback a generated script calls for candidates.
  Complete(words: List(String))
}

/// What the host declared before the program ran.
///
/// `--contract <file>` says which file declares the builtin set. `--ffi <module.mjs>`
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
      Error("--contract needs the contract file: --contract <builtins.json>")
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
/// Pull every `--macros` out of the words, anywhere on the
/// line, like `--classes`. It is a bare flag: no value, and a
/// duplicate is harmless. `True` when the flag was given.
fn take_macros(args: List(String)) -> #(List(String), Bool) {
  case args {
    [] -> #([], False)
    ["--macros", ..rest] ->
      case take_macros(rest) {
        #(kept, _) -> #(kept, True)
      }
    [first, ..rest] ->
      case take_macros(rest) {
        #(kept, macros) -> #([first, ..kept], macros)
      }
  }
}

pub fn parse(arguments: List(String)) -> #(Args, Format, Bool) {
  case arguments {
    ["--classes", "--help"] | ["--classes", "-h"] | ["help", "--classes"] -> #(
      HelpCommand(name: "--classes"),
      Text,
      False,
    )
    ["--macros", "--help"] | ["--macros", "-h"] | ["help", "--macros"] -> #(
      HelpCommand(name: "--macros"),
      Text,
      False,
    )
    _ ->
      case take_classes(arguments) {
        Ok(#(rest, classes)) ->
          case take_macros(rest) {
            #(rest, macros) ->
              case take_format(rest) {
                Ok(#(format, words)) -> #(
                  command(words, classes),
                  format,
                  macros,
                )
                Error(message) -> #(InvalidArguments(message), Text, macros)
              }
          }
        Error(message) -> #(InvalidArguments(message), Text, False)
      }
  }
}

/// The commands, so a flag straight after one is a flag on the tool.
const commands = [
  "shell", "tui", "run", "eval", "script", "check", "compile", "parse",
  "elaborate", "share", "bundle", "add", "fetch", "publish", "signatory",
  "overlay", "help", "version", "packet", "completions",
  "blame", "gc", "trust", "config",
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
    Check(input: _, classes: classes) -> classes
    Compile(input: _, classes: classes) -> classes
    Parse(input: _, classes: classes) -> classes
    Bundle(entry: _, out: _, classes: classes, with_source: _) -> classes
    _ -> option.None
  }
}

fn command(args: List(String), classes: Option(source.Input)) -> Args {
  case help_intercept(args) {
    Some(parsed) -> parsed
    None -> command_rest(args, classes)
  }
}

/// Per-command help is recognised before source-form matching, so
/// `eyg run --help` shows help instead of treating `--help` as a file.
fn help_intercept(args: List(String)) -> Option(Args) {
  case args {
    ["help"] -> Some(Help)
    ["help", "--help"] | ["help", "-h"] -> Some(HelpCommand("help"))
    ["help", name] -> Some(HelpCommand(name:))
    ["help", name, sub] -> Some(HelpCommand(name <> " " <> sub))
    [first, flag] ->
      case flag, list.contains(commands, first) {
        "--help", True | "-h", True -> Some(HelpCommand(first))
        _, _ -> None
      }
    [first, sub, flag] ->
      case flag, first {
        "--help", "packet"
        | "--help", "signatory"
        | "-h", "packet"
        | "-h", "signatory"
        -> Some(HelpCommand(first <> " " <> sub))
        _, _ -> None
      }
    _ -> None
  }
}

fn command_rest(args: List(String), classes: Option(source.Input)) -> Args {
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
    ["check", "-c", code] | ["check", "--code", code] ->
      Check(source.Code(code), classes: classes)
    ["check", "-"] | ["check", "--stdin"] ->
      Check(source.Stdin, classes: classes)
    ["check", "#" <> _ as code] | ["check", "@" <> _ as code] ->
      Check(source.Code(code), classes: classes)
    ["check", file] -> Check(source.File(file), classes: classes)
    ["compile", "-c", code] | ["compile", "--code", code] ->
      Compile(source.Code(code), classes: classes)
    ["compile", "-"] | ["compile", "--stdin"] ->
      Compile(source.Stdin, classes: classes)
    ["compile", "#" <> _ as code] | ["compile", "@" <> _ as code] ->
      Compile(source.Code(code), classes: classes)
    ["compile", file] -> Compile(source.File(file), classes: classes)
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
    ["bundle", ..rest] -> bundle_args(rest, classes)
    ["add", ..rest] -> add_args(rest)
    ["fetch", cid] -> Fetch(cid:)
    ["publish", package, file] -> Publish(package:, file:)
    ["completions", "script"] -> Completions(None)
    ["completions", "script", shell] -> Completions(Some(shell))
    ["completions"] -> InvalidArguments("usage: eyg completions script [SHELL]")
    ["__complete", ..words] -> Complete(words)
    ["packet", ..rest] -> record_args(rest)
    // The old name is a redirect, not a mystery: `package` is now `packet`,
    // and the fall-through to a script run would name a file that does not
    // exist.
    ["package", ..] ->
      InvalidArguments(
        "`eyg package` is now `eyg packet`: a packet is the package - "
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

/// `eyg bundle --entry <file> --out <file>`: the entry may be a file or `-`
/// for stdin; the flags may sit in either order. The class table, when any,
/// has already been pulled out by `take_classes`.
fn bundle_args(words: List(String), classes: Option(source.Input)) -> Args {
  case bundle_flags(words, None, None, False) {
    Ok(#(Some(entry), Some(out), with_source)) ->
      Bundle(entry, out, classes, with_source)
    _ -> InvalidArguments(bundle_usage)
  }
}

const bundle_usage =
  "usage: eyg bundle --entry <file> --out <file> [--classes <table>] [--with-source]"

fn bundle_flags(
  words: List(String),
  entry: Option(source.Input),
  out: Option(String),
  with_source: Bool,
) -> Result(#(Option(source.Input), Option(String), Bool), Nil) {
  case words {
    [] -> Ok(#(entry, out, with_source))
    ["--entry", "-", ..rest] ->
      bundle_flags(rest, Some(source.Stdin), out, with_source)
    ["--entry", file, ..rest] ->
      bundle_flags(rest, Some(source.File(file)), out, with_source)
    ["--out", path, ..rest] ->
      bundle_flags(rest, entry, Some(path), with_source)
    ["--with-source", ..rest] -> bundle_flags(rest, entry, out, True)
    _ -> Error(Nil)
  }
}

/// `eyg add <file> [--as <name>]`: without `--as` the name is the file's
/// stem, which `add.execute` derives, so the variant carries `None`.
fn add_args(words: List(String)) -> Args {
  case add_flags(words, None, None) {
    Ok(#(Some(file), name)) -> Add(file, name)
    _ -> InvalidArguments(add_usage)
  }
}

const add_usage = "usage: eyg add <file> [--as <name>]"

fn add_flags(
  words: List(String),
  file: Option(String),
  name: Option(String),
) -> Result(#(Option(String), Option(String)), Nil) {
  case words {
    [] -> Ok(#(file, name))
    ["--as", alias, ..rest] -> add_flags(rest, file, Some(alias))
    ["--as"] -> Error(Nil)
    [first, ..rest] ->
      case file {
        None -> add_flags(rest, Some(first), name)
        Some(_) -> Error(Nil)
      }
  }
}

pub const elaborate_usage =
  "usage: eyg elaborate <file> | - | -c <code> [--table <file> | --table -]"
  <> " (--classes is a synonym of --table)"

/// One command as it appears in help: its verbatim usage lines, a summary,
/// the prose page it links to, and concrete examples. The top-level
/// `help_text` is rendered from `help_commands`, and `gen-commands.mjs` parses
/// the same records from source, so terminal help and the website share
/// one definition (decision D1).
pub type Command {
  Command(
    name: String,
    summary: String,
    lines: List(String),
    doc: Option(String),
    examples: List(String),
    // First-screen prose for the generated guides/use/commands/<name>.md
    // page, used only when `generated` is true. Empty for commands whose
    // prose lives in a hand-written page.
    why: String,
    // Whether scripts/gen-commands.mjs generates a prose page for this
    // command. Pages with generated: false are hand-written or not yet
    // written; the generator never touches them.
    generated: Bool,
  )
}

pub const help_commands: List(Command) = [
  Command(
    name: "shell",
    summary: "start a shell",
    lines: [
      "  (no args)              start the shell",
      "  shell <file>           start a shell with the file as shell config",
      "  shell #<mod>, @<pkg>   start a shell with a module or package as shell config",
      "  shell -, --stdin       start a shell with stdin as shell config",
      "  shell -c, --code <code>start a shell with inline shell config",
    ],
    doc: None,
    examples: ["eyg shell -c 'missing_thing'"],
    why: "The bare `eyg` shell is where you explore EYG interactively: evaluate expressions, load a config, and keep working without writing a file first. This page exists because the shell has no other home in the guides.",
    generated: True,
  ),
  Command(
    name: "tui",
    summary: "start the tui",
    lines: [
      "  tui                    start the tui",
      "  tui <file>             start a tui with the file as shell config",
      "  tui #<mod>, @<pkg>     start a tui with a module or package as shell config",
      "  tui -, --stdin         start a tui with stdin as shell config",
      "  tui -c, --code <code>  start a tui with inline shell config",
    ],
    doc: None,
    examples: ["eyg tui -c 'missing_thing'"],
    why: "The TUI is the visual front door to the same shell: browse, edit and evaluate EYG in a terminal UI instead of at a prompt. This page exists because the TUI is otherwise only reachable by running it.",
    generated: True,
  ),
  Command(
    name: "script",
    summary: "run a script",
    lines: [
      "  script <file>          run the script from the provided file",
      "  script -, --stdin      run a script read from stdin",
      "  script -c, --code <code>",
      "  script #<mod>, @<pkg>  run a script from a module or package",
      "                         run a script from inline source",
      "  script --policy <m> <file> [args...]",
      "                         run a script with every effect decided by the policy",
      "                         module <m>",
      "  <file> [args...]       run a script with the remaining CLI args",
      "  #<cid> [args...]       run a script fetched by content id",
      "  @<pkg> [args...]       run a script from a published package",
    ],
    doc: Some("guides/learn/writing_scripts.md"),
    examples: ["eyg script -c '{ script: (_) -> { 0 } }'"],
    why: "",
    generated: False,
  ),
  Command(
    name: "eval",
    summary: "evaluate EYG source",
    lines: [
      "  eval <file>            evaluate and print an expression with no side effects",
      "  eval -, --stdin        evaluate EYG source read from stdin",
      "  eval -c, --code <code> evaluate inline EYG source with no side effects",
      "  eval --policy <m>      load the policy module <m>, then evaluate as above",
      "  eval #<mod>, @<pkg>    evaluate a module or package",
    ],
    doc: Some("guides/use/cli.md"),
    examples: ["eyg eval -c '1'"],
    why: "",
    generated: False,
  ),
  Command(
    name: "check",
    summary: "type check a script",
    lines: [
      "  check <file>           type check a script",
      "  check -, --stdin       type check EYG source read from stdin",
      "  check -c, --code <code>type check inline EYG source",
      "  check #<mod>, @<pkg>   type check a module or package",
    ],
    doc: Some("guides/use/cli.md"),
    examples: ["eyg check -c '1'"],
    why: "",
    generated: False,
  ),
  Command(
    name: "run",
    summary: "run EYG source",
    lines: [
      "  run <file>             run EYG source from file",
      "  run -, --stdin         run EYG source read from stdin",
      "  run -c, --code <code>  run inline EYG source",
      "  run --policy <m> <src>",
      "                         run EYG source with every effect decided by the policy",
      "                         module <m>; <src> is a file, -, --stdin, -c <code> or #<cid>",
      "  run --answer <name>=<source> <src>",
      "                         run EYG source with <source> as the host answer for the",
      "                         extern <name>; repeat --answer for each extern. Coverage",
      "                         and ascription refusals come before any module code",
      "                         runs; does not combine with --policy yet",
      "  run #<mod>, @<pkg>     run a module or package",
    ],
    doc: Some("guides/use/cli.md"),
    examples: ["eyg run -c 'perform StandardOut(\"hello\")'"],
    why: "",
    generated: False,
  ),
  Command(
    name: "compile",
    summary: "compile a script to JavaScript",
    lines: [
      "  compile <file>         compile a script to JavaScript",
      "  compile -, --stdin     compile EYG source read from stdin",
      "  compile -c, --code <code>",
      "                         compile inline EYG source to JavaScript",
      "  compile #<mod>, @<pkg> Compile a module or package to JavaScript",
    ],
    doc: Some("guides/use/compiling-to-javascript.md"),
    examples: ["eyg compile -c '1'"],
    why: "",
    generated: False,
  ),
  Command(
    name: "parse",
    summary: "parse EYG source and write JSON to stdout",
    lines: [
      "  parse <file>           parse EYG source from file and write JSON to stdout",
      "  parse -, --stdin       parse EYG source read from stdin and write JSON to stdout",
      "  parse -c, --code <code>parse inline EYG source and write JSON to stdout",
      "  parse #<mod>, @<pkg>   parse a module or package and write JSON to stdout",
    ],
    doc: Some("guides/use/cli.md"),
    examples: ["eyg parse -c '1'"],
    why: "",
    generated: False,
  ),
  Command(
    name: "elaborate",
    summary: "run the class-dictionary pass over a script",
    lines: [
      "  elaborate <file>       run the class-dictionary pass over a script",
      "  elaborate -, --stdin   elaborate EYG source read from stdin",
      "  elaborate -c, --code <code>",
      "                         elaborate inline EYG source",
      "  elaborate --table <file>",
      "                         the class table, as JSON (see the flag after any form;",
      "                         --table - reads the table from stdin)",
    ],
    doc: Some("guides/use/class_dictionaries.md"),
    examples: ["eyg elaborate -c '1'"],
    why: "",
    generated: False,
  ),
  Command(
    name: "--classes",
    summary: "opt in to the class-dictionary pass",
    lines: [
      "  --classes <file>",
      "                         opt in to the class-dictionary pass and the \\\"\\\"\\\" string",
      "                         blocks for run, eval, check, compile, parse and script;",
      "                         --classes - reads the table from stdin",
    ],
    doc: Some("guides/use/class_dictionaries.md"),
    examples: [],
    why: "",
    generated: False,
  ),
  Command(
    name: "share",
    summary: "share EYG source",
    lines: [
      "  share <file>           share EYG source from file",
      "  share -, --stdin       share EYG source read from stdin",
      "  share -c, --code <code>share inline EYG source",
    ],
    doc: Some("guides/use/packages.md"),
    examples: ["eyg share -c '1'"],
    why: "",
    generated: False,
  ),
  Command(
    name: "fetch",
    summary: "fetch a module by content id",
    lines: ["  fetch <cid>            fetch a module by content id"],
    doc: Some("guides/use/packages.md"),
    examples: ["eyg fetch <cid>"],
    why: "",
    generated: False,
  ),
  Command(
    name: "publish",
    summary: "publish a module",
    lines: [
      "  publish <pkg> <file>   publish a module under a package name",
      "  publish <pkg> <file>   publish a module under a packet name (the hub is a",
      "                        legacy name tier, never an authority)",
    ],
    doc: Some("guides/use/packages.md"),
    examples: ["eyg publish <pkg> <file>"],
    why: "",
    generated: False,
  ),
  Command(
    name: "bundle",
    summary: "bundle a module and its import closure into one file",
    lines: [
      "  bundle --entry <file> --out <file> [--classes <table>] [--with-source]",
      "                        bundle a module and its import closure into one",
      "                        file; with --classes the class-dictionary pass runs",
      "                        before hashing, so the bundle carries the resolved",
      "                        selection, not the hole; with --with-source the",
      "                        bundle carries eyg/source/1 and eyg/sourcemap/1",
      "                        attachments for the entry and its imports",
    ],
    doc: Some("guides/use/packages.md"),
    examples: ["eyg bundle --entry hello.eyg --out hello.eygpkg"],
    why: "",
    generated: False,
  ),
  Command(
    name: "add",
    summary: "land a bundle in the block store and record it under a name",
    lines: [
      "  add <file> [--as <name>]",
      "                        land a bundle in the block store and record it;",
      "                        without --as the name is the file's stem",
    ],
    doc: Some("guides/use/packages.md"),
    examples: ["eyg add hello.eygpkg --as hello"],
    why: "",
    generated: False,
  ),
  Command(
    name: "packet",
    summary: "the packet (package) commands",
    lines: [
      "  packet <action>      the packet (package) commands: init, publish,",
      "                        show, resolve, procure",
      "  packet init <name>   sign the genesis record for <name> and place it at",
      "                        --directory <origin>; --release <token>=<cid> names a",
      "                        release (repeat for more), --key <alias> the signatory,",
      "                        --latest <token> what the record points at, --token-env",
      "                        <VAR> the directory's bearer token variable (default",
      "                        EYG_ANCHOR_TOKEN); without --directory the signed bytes",
      "                        and the placement instructions are printed",
      "  packet publish <name>",
      "                        extend the record: seq bumps, releases append, the",
      "                        chain is re-verified first, and the new record is",
      "                        placed at --directory as above",
      "  packet show <name>   render the local record chain, re-verifying every",
      "                        link and every signature against the local store",
      "  packet procure <name>",
      "                        resolve a name from the directory and land its module",
      "                        in the block store, verified; a later `eyg eval @<name>`",
      "                        resolves offline from the store",
      "  packet resolve <name>",
      "                        first contact with a name's record: --directory",
      "                        <origin> plus --fingerprint <fp> (the key fingerprint",
      "                        was told out of band) or --key <pubkey>; the pin lands,",
      "                        and a later resolve moves it only with --force",
    ],
    doc: Some("guides/use/packages.md"),
    examples: [],
    why: "",
    generated: False,
  ),
  Command(
    name: "signatory",
    summary: "signatory commands",
    lines: [
      "  signatory initial <n>  create a signatory principal called <n>",
      "  signatory list         list local signatory metadata and current hub status",
      "  signatory show <name>  show signatory metadata and complete hub event history",
    ],
    doc: Some("guides/use/managing_signatories.md"),
    examples: [],
    why: "",
    generated: False,
  ),
  Command(
    name: "overlay",
    summary: "start an overlay session",
    lines: [
      "  overlay <file>         start an overlay session with config file",
      "  overlay -, --stdin     start an overlay session with config from stdin",
      "  overlay -c, --code <code>",
      "                         start an overlay session with inline config",
    ],
    doc: None,
    examples: ["eyg overlay -c 'missing_thing'"],
    why: "An overlay session runs an EYG agent with a config file, stdin, or inline code, so the same overlay definition can be tried by hand before it is wired into a host. This page exists because overlay is experimental and its entry forms are easy to confuse with the shell's.",
    generated: True,
  ),
  Command(
    name: "help",
    summary: "help,",
    lines: ["  help, --help, -h       show this message"],
    doc: None,
    examples: [],
    why: "Help is the map of the command line: every command, flag and input form, from the same definition that renders `eyg --help`. This page exists so the help command itself is documented, not just the commands it lists.",
    generated: True,
  ),
  Command(
    name: "version",
    summary: "version,",
    lines: ["  version, --version, -V show the eyg version"],
    doc: None,
    examples: [],
    why: "The version command answers one question: which build of the CLI is running. This page exists because `eyg dev` (an untagged build) looks like a bug until the rule is written down.",
    generated: True,
  ),
  Command(
    name: "completions",
    summary: "print a shell completion script",
    lines: [
      "  completions script [SHELL]",
      "                         print a completion script for bash (default),",
      "                         zsh, fish or pwsh; the script calls the hidden",
      "                         `eyg __complete` for candidates",
    ],
    doc: None,
    examples: ["eyg completions script bash"],
    why: "",
    generated: False,
  ),
]

pub const help_subcommands: List(Command) = [
  Command(
    name: "packet init",
    summary: "sign the genesis record for a packet",
    lines: [
      "  packet init <name>   sign the genesis record for <name> and place it at",
      "                        --directory <origin>; --release <token>=<cid> names a",
      "                        release (repeat for more), --key <alias> the signatory,",
      "                        --latest <token> what the record points at, --token-env",
      "                        <VAR> the directory's bearer token variable (default",
      "                        EYG_ANCHOR_TOKEN); without --directory the signed bytes",
      "                        and the placement instructions are printed",
    ],
    doc: Some("guides/use/packages.md"),
    examples: ["eyg packet init demo"],
    why: "A packet is a named, signed record chain for a package. `init` signs the genesis record, so a name has an owner and a first release before anything is published. This page exists because the genesis record is the trust anchor every later command re-verifies.",
    generated: True,
  ),
  Command(
    name: "packet publish",
    summary: "extend a packet record",
    lines: [
      "  packet publish <name>",
      "                        extend the record: seq bumps, releases append, the",
      "                        chain is re-verified first, and the new record is",
      "                        placed at --directory as above",
    ],
    doc: Some("guides/use/packages.md"),
    examples: ["eyg packet publish demo"],
    why: "Publishing extends a packet record chain: the sequence bumps, releases append, and the chain is re-verified first. This page exists because publish is not a copy — it is an extension of a signed history.",
    generated: True,
  ),
  Command(
    name: "packet show",
    summary: "render a local packet record chain",
    lines: [
      "  packet show <name>   render the local record chain, re-verifying every",
      "                        link and every signature against the local store",
    ],
    doc: Some("guides/use/packages.md"),
    examples: ["eyg packet show demo"],
    why: "`show` renders the local record chain and re-verifies every link and signature against the local store. This page exists because a record you cannot inspect is a record you cannot trust.",
    generated: True,
  ),
  Command(
    name: "packet procure",
    summary: "resolve a name and land its module in the store",
    lines: [
      "  packet procure <name>",
      "                        resolve a name from the directory and land its module",
      "                        in the block store, verified; a later `eyg eval @<name>`",
      "                        resolves offline from the store",
    ],
    doc: Some("guides/use/packages.md"),
    examples: ["eyg packet procure demo"],
    why: "`procure` resolves a name from the directory and lands its verified module in the block store, so later `eyg eval @<name>` runs offline. This page exists because procurement is the boundary between the network and the local store.",
    generated: True,
  ),
  Command(
    name: "packet resolve",
    summary: "first contact with a packet record",
    lines: [
      "  packet resolve <name>",
      "                        first contact with a name's record: --directory",
      "                        <origin> plus --fingerprint <fp> (the key fingerprint",
      "                        was told out of band) or --key <pubkey>; the pin lands,",
      "                        and a later resolve moves it only with --force",
    ],
    doc: Some("guides/use/packages.md"),
    examples: ["eyg packet resolve demo"],
    why: "`resolve` is first contact with a name: pin its fingerprint or key out of band, and later resolves move the pin only with `--force`. This page exists because the first contact is the one that sets the trust anchor.",
    generated: True,
  ),
  Command(
    name: "blame",
    summary: "attribute a name's supersession chain",
    lines: [
      "  blame <name>           attribute a name's supersession chain: every record",
      "                        that superseded the last, each naming its signer -",
      "                        authorship metadata is a hint, not a signature; blocks",
      "                        carry no authorship",
    ],
    doc: None,
    examples: ["eyg blame demo"],
    why: "`blame` answers who superseded a packet record and when, from the chain itself. This page exists because authorship metadata is a hint, not a signature, and the chain is the only evidence.",
    generated: True,
  ),
  Command(
    name: "gc",
    summary: "collect the block store",
    lines: [
      "  gc [--sweep]           collect the block store: mark from the lockfile, the",
      "                        record registry, the release CIDs name-records pin and",
      "                        kept attestations; dry-run (report only) unless --sweep",
    ],
    doc: None,
    examples: ["eyg gc", "eyg gc --sweep"],
    why: "`gc` reclaims block-store space without losing anything a lockfile, record, or attestation still reaches. This page exists because the dry-run default is the safety contract.",
    generated: True,
  ),
  Command(
    name: "trust",
    summary: "pin the key a name's records must be signed by",
    lines: [
      "  trust <name> <pubkey>  pin the key a name's records must be signed by -",
      "                        the known_hosts of the record tier: <pubkey> is PEM",
      "                        or the hex of the raw ed25519 public key bytes,
      "                        --from <origin> is the directory the key was seen at",
      "                        and the one re-resolved through, --directory <kind>",
      "                        records the directory kind (dns-txt, well-known, git)",
      "                        the locator belongs to; a name with no pin never",
      "                        resolves, and an existing pin refuses unless --force",
      "                        overwrites it",
      "  trust list             list the trusted keys",
      "  trust --export <file>  write the whole pin set as one JSON document",
      "  trust --import <file>  land a pin set; a name already pinned refuses the",
      "                        import whole unless --force overwrites it",
    ],
    doc: Some("guides/use/managing_signatories.md"),
    examples: ["eyg trust list"],
    why: "`trust` is the known_hosts of the record tier: a name with no pin never resolves, so pinning is the moment trust is actually granted. This page exists because that refusal is the security contract.",
    generated: True,
  ),
  Command(
    name: "config",
    summary: "read and write saved config values",
    lines: [
      "  config get <key>       print a saved config value (origin, origins)",
      "  config set <key> <v>  save a value in ~/.config/eyg/config.toml (or",
      "                        $EYG_CONFIG); trust values are never persisted",
      "  config unset <key>     remove a saved config value",
      "  config list            list every saved config value",
    ],
    doc: None,
    examples: ["eyg config list"],
    why: "`config` persists the origin and origins that `config.load` reads above the built-in defaults, so a mirror choice survives between runs. This page exists because trust values are never persisted and the file must stay readable.",
    generated: True,
  ),
  Command(
    name: "signatory initial",
    summary: "create a signatory principal",
    lines: ["  signatory initial <n>  create a signatory principal called <n>"],
    doc: Some("guides/use/managing_signatories.md"),
    examples: ["eyg signatory initial demo"],
    why: "A signatory is the identity that signs package releases; the hub authorises a release by its principal. `initial` creates that principal locally. This page exists because creating an identity is the step every other signatory command assumes has happened.",
    generated: True,
  ),
  Command(
    name: "signatory list",
    summary: "list local signatory metadata",
    lines: [
      "  signatory list         list local signatory metadata and current hub status",
    ],
    doc: Some("guides/use/managing_signatories.md"),
    examples: ["eyg signatory list"],
    why: "`list` shows local signatory metadata and current hub status — who you are, locally, and what the hub says. This page exists because signatory state is otherwise invisible until a release is refused.",
    generated: True,
  ),
  Command(
    name: "signatory show",
    summary: "show signatory metadata and hub history",
    lines: [
      "  signatory show <name>  show signatory metadata and complete hub event history",
    ],
    doc: Some("guides/use/managing_signatories.md"),
    examples: ["eyg signatory show demo"],
    why: "`show` prints one signatory's metadata and complete hub event history. This page exists because release authorisation is decided from that history, and a refusal is only diagnosable from it.",
    generated: True,
  ),
]

pub const help_header =
  "eyg — run EYG programs and interact with the EYG hub\nusage: eyg [--format text|json] [<command> [<args>]]"

pub const help_tail_lines: List(String) = [
  "diagnostics:",
  "  A command that fails writes its report to standard error and exits non-zero;",
  "  standard output keeps only what the command produced. --format chooses the",
  "  encoding of that report, the stream does not change with it.",
  "  --format text          default: error:, hint:, then the file, line and caret",
  "  --format json          the same diagnostics as a JSON array",
  "  --format goes first or straight after the command; a script's own arguments",
  "  are passed to the script",
  "environment:",
  "  EYG_ORIGIN             override the hub origin (default: https://eyg.run)",
]

pub fn help_text() -> String {
  let lines =
    list.append(
      list.append(
        [help_header, "commands:"],
        list.flat_map(help_commands, fn(command) { command.lines }),
      ),
      help_tail_lines,
    )
  string.join(lines, "\n") <> "\n"
}

/// Render one command's help: usage lines, examples, and the prose page.
/// Subcommands (`packet init`, `signatory list`, …) resolve too.
pub fn help_for(name: String) -> Option(String) {
  case list.find(help_commands, fn(command) { command.name == name }) {
    Ok(command) -> Some(render_command(command))
    Error(_) ->
      case list.find(help_subcommands, fn(command) { command.name == name }) {
        Ok(command) -> Some(render_command(command))
        Error(_) -> None
      }
  }
}

fn render_command(command: Command) -> String {
  let head = "eyg " <> command.name <> " — " <> command.summary
  let body = string.join(command.lines, "\n")
  let with_examples = case command.examples {
    [] -> body
    examples ->
      body
      <> "\nexamples:\n"
      <> string.join(list.map(examples, fn(example) { "  " <> example }), "\n")
  }
  case command.doc {
    Some(doc) -> head <> "\n" <> with_examples <> "\ndocs: " <> doc
    None -> head <> "\n" <> with_examples
  }
}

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

const record_usage =
  "usage: eyg packet init <name> [--key <alias> ...] [--threshold <n>] [--next <keyid>] --release <token>=<cid> [--release <token>=<cid> ...] [--latest <token>] [--directory <origin>] [--token-env <VAR>] [--gateway <origin> ...] [--domain <domain>] [--witness <ots-file>]"
  <> " | eyg packet publish <name> [--key <alias> ...] [--threshold <n>] [--next <keyid>] [--rotate <alias>] [--release <token>=<cid> ...] [--latest <token>] [--directory <origin>] [--token-env <VAR>] [--gateway <origin> ...] [--domain <domain>] [--witness <ots-file>]"
  <> " | eyg packet show <name>"
  <> " | eyg packet procure <name>"
  <> " | eyg packet resolve <name> --directory <origin> (--fingerprint <fp> | --key <pubkey>) [--force]"

// `eyg packet resolve <name> --directory <origin> (--fingerprint <fp> |
// --key <pubkey>) [--force]`: the first-contact ceremony. The flags may sit
// in any order after the name; which key form the consumer chose is
// checked by the ceremony, not here.
const resolve_usage =
  "usage: eyg packet resolve <name> --directory <origin> (--fingerprint <fp> | --key <pubkey>) [--force]"

// `eyg packet procure <name>`: the user-facing sourcing command - resolve
// a name from the directory and land its module in the store.
const procure_usage =
  "usage: eyg packet procure <name> - resolve a name from the directory and land its module in the store"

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

fn record_args(rest: List(String)) -> Args {
  case rest {
    ["show", name] -> RecordShow(name:)
    ["show", ..] -> InvalidArguments("usage: eyg packet show <name>")
    ["procure", name] -> PacketProcure(name:)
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
