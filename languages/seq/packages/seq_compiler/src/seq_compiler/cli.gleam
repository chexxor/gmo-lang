import eyg/ir/dag_json
import gleam/int
import gleam/io
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import seq/ast
import seq/diagnostics as seq_diagnostics
import seq/pipeline

const version = "0.1.0"

/// Host services the CLI needs, supplied per target: the Erlang entry
/// point uses `seq_compiler_ffi`, the JavaScript entry point uses
/// `ffi.mjs`. Keeping this behind a record is what makes the compiler
/// buildable on both targets.
pub type Host {
  Host(
    argv: fn() -> List(String),
    read_file: fn(String) -> Result(String, String),
    write_file: fn(String, String) -> Result(Nil, String),
    read_stdin: fn() -> String,
    halt: fn(Int) -> Nil,
    /// Evaluate compiled sources to a printed value. The Erlang
    /// entry point defers (evaluation needs the JavaScript build);
    /// the JavaScript entry point drives `eyg_interpreter`.
    evaluate: fn(List(#(String, String)), Options) -> Nil,
    /// Emit each source as self-contained JavaScript (the `js`
    /// command). The Erlang entry point defers (`eyg_compiler` is
    /// JavaScript-target only); the JavaScript entry point renders
    /// the lowered EYG-IR with `eyg/compiler.to_js`.
    emit_js: fn(List(#(String, String)), Options) -> Nil,
    /// Make the requested runtime the one that actually runs this
    /// process, re-executing under it when `--runtime` names a
    /// different engine. Returns an error string to report with
    /// exit code 2. Called before any input is read, so a re-exec
    /// still sees stdin and the original flags.
    ensure_runtime: fn(Options) -> Result(Nil, String),
  )
}

pub type Command {
  Compile
  Check
  Parse
  Elaborate
  Run
  Js
}

pub type Options {
  Options(
    command: Command,
    format_json: Bool,
    code: Option(String),
    inputs: List(String),
    out: Option(String),
    /// `--bindings <file>`: also write the generated bindings module
    /// (one exported object per codata/data type) here, plus the
    /// TypeScript declaration file for `__seq_host` alongside it
    /// (`js/bindings.js` -> `js/bindings.d.ts`).
    bindings: Option(String),
    /// `--runtime <node|bun|quickjs>`: which JS engine runs this
    /// process. None means the engine that invoked the artifact.
    runtime: Option(String),
    /// `--trusted`: run stdin/`-c` input directly instead of in the
    /// sandbox. Default False: untrusted input is sandboxed.
    trusted: Bool,
  )
}

type ArgError {
  Usage(String)
  Help
  Version
}

/// Standalone entry point, separate from the main `eyg` CLI. The
/// target-specific `main` modules build a `Host` and call this.
///
///     seq [command] [flags] <file.seq>...
///
/// Commands: compile (default), check, parse, elaborate, run, eval, js.
/// Flags: `-c <code>`, `-` (stdin), `--format text|json`, `--out
/// <file>`, `--help`, `--version`. Exit codes: 0 ok, 1 read/compile
/// error, 2 usage error.
pub fn main(host: Host) -> Nil {
  case parse_args(host.argv()) {
    Error(Usage(message)) -> {
      io.println_error(message)
      host.halt(2)
    }
    Error(Help) -> {
      io.println(help_text())
      host.halt(0)
    }
    Error(Version) -> {
      io.println("seq " <> version)
      host.halt(0)
    }
    Ok(options) ->
      case host.ensure_runtime(options) {
        Ok(Nil) -> run_command(host, options)
        Error(message) -> {
          io.println_error(message)
          host.halt(2)
        }
      }
  }
}

fn help_text() -> String {
  "seq "
  <> version
  <> " — sequent-calculus surface language to EYG-IR\n"
  <> "usage: gleam run -m seq_compiler/main -- [command] [flags] <file.seq>...\n"
  <> "\n"
  <> "commands:\n"
  <> "  compile     compile to EYG-IR (DAG-JSON) on stdout or --out\n"
  <> "  check       compile without printing IR; exit 1 on any error\n"
  <> "  parse       dump the parsed surface AST\n"
  <> "  elaborate   dump the elaborated core (post check + macros)\n"
  <> "  run|eval    evaluate to a printed value (JavaScript build only)\n"
  <> "  js          emit self-contained JavaScript (JavaScript build only)\n"
  <> "\n"
  <> "flags:\n"
  <> "  -c <code>         compile code instead of a file\n"
  <> "  -                 read the program from stdin\n"
  <> "  --runtime <name>   JS engine for run/eval: node, bun, or quickjs\n"
  <> "                    default: the engine that invoked the artifact;\n"
  <> "                    bin/seq.mjs picks the first found on PATH,\n"
  <> "                    in the order bun, then node, then quickjs\n"
  <> "  --trusted          run stdin/-c input directly; without it\n"
  <> "                    stdin/-c input runs sandboxed (QuickJS, no FS)\n"
  <> "  --format text|json\n"
  <> "                    diagnostics format (default text)\n"
  <> "  --out <file>      write compile output here (single input only)\n"
  <> "  -h, --help        show this help\n"
  <> "  -V, --version     print the version\n"
  <> "\n"
  <> "exit codes: 0 ok, 1 read/compile error, 2 usage error\n"
}

fn parse_args(args: List(String)) -> Result(Options, ArgError) {
  do_parse_args(
    Options(
      command: Compile,
      format_json: False,
      code: None,
      inputs: [],
      out: None,
      bindings: None,
      runtime: None,
      trusted: False,
    ),
    args,
    True,
  )
}

fn do_parse_args(
  acc: Options,
  args: List(String),
  flags_open: Bool,
) -> Result(Options, ArgError) {
  case args {
    [] -> Ok(acc)
    ["--", ..rest] -> do_parse_args(acc, rest, False)
    [flag, ..rest] if flags_open ->
      case flag {
        "-h" | "--help" -> Error(Help)
        "-V" | "--version" -> Error(Version)
        "-c" ->
          case rest {
            [code, ..more] ->
              do_parse_args(Options(..acc, code: Some(code)), more, flags_open)
            [] -> Error(Usage("usage: -c takes a code argument"))
          }
        "--format" ->
          case rest {
            ["text", ..more] ->
              do_parse_args(
                Options(..acc, format_json: False),
                more,
                flags_open,
              )
            ["json", ..more] ->
              do_parse_args(Options(..acc, format_json: True), more, flags_open)
            [other, ..] ->
              Error(Usage("usage: --format takes text or json, got: " <> other))
            [] -> Error(Usage("usage: --format takes text or json"))
          }
        "--out" ->
          case rest {
            [file, ..more] ->
              do_parse_args(Options(..acc, out: Some(file)), more, flags_open)
            [] -> Error(Usage("usage: --out takes a file argument"))
          }
        "--bindings" ->
          case rest {
            [file, ..more] ->
              do_parse_args(
                Options(..acc, bindings: Some(file)),
                more,
                flags_open,
              )
            [] -> Error(Usage("usage: --bindings takes a file argument"))
          }
        "--runtime" ->
          case rest {
            [name, ..more] ->
              case name {
                "node" | "bun" | "quickjs" ->
                  do_parse_args(
                    Options(..acc, runtime: Some(name)),
                    more,
                    flags_open,
                  )
                other ->
                  Error(Usage(
                    "usage: --runtime takes node, bun, or quickjs, got: "
                    <> other,
                  ))
              }
            [] -> Error(Usage("usage: --runtime takes a runtime name"))
          }
        "--trusted" ->
          do_parse_args(Options(..acc, trusted: True), rest, flags_open)
        _ ->
          case flag {
            "compile"
            | "check"
            | "parse"
            | "elaborate"
            | "run"
            | "eval"
            | "js" ->
              case flags_open && acc.inputs == [] && acc.code == None {
                True ->
                  do_parse_args(
                    Options(..acc, command: command_of(flag)),
                    rest,
                    flags_open,
                  )
                False ->
                  Error(Usage(
                    "usage: " <> flag <> " must come before any input",
                  ))
              }
            _ ->
              do_parse_args(
                Options(..acc, inputs: [flag, ..acc.inputs]),
                rest,
                flags_open,
              )
          }
      }
    [input, ..rest] ->
      do_parse_args(
        Options(..acc, inputs: [input, ..acc.inputs]),
        rest,
        flags_open,
      )
  }
}

fn command_of(word: String) -> Command {
  case word {
    "check" -> Check
    "parse" -> Parse
    "elaborate" -> Elaborate
    "run" | "eval" -> Run
    "js" -> Js
    _ -> Compile
  }
}

/// Resolve the option's inputs to (display name, source) pairs, reading
/// files and stdin as needed. Exit 1 on a read failure.
fn load_sources(host: Host, options: Options) -> List(#(String, String)) {
  case options.code {
    Some(code) -> [#("<code>", code)]
    None ->
      list.map(options.inputs, fn(input) {
        case input {
          "-" -> #("<stdin>", host.read_stdin())
          path ->
            case host.read_file(path) {
              Ok(source) -> #(path, source)
              Error(reason) -> {
                io.println_error("cannot read " <> path <> ": " <> reason)
                // halt exits; placeholder only satisfies the tuple type.
                let _ = host.halt(1)
                #("", "")
              }
            }
        }
      })
  }
}

fn run_command(host: Host, options: Options) -> Nil {
  let single_input = list.length(options.inputs) == 1 || options.code != None
  case options.command {
    Compile | Check | Parse | Elaborate | Js ->
      case options.out {
        Some(_) if !single_input ->
          usage(host, "usage: --out requires exactly one input file")
        _ -> Nil
      }
    Run -> Nil
  }
  let sources = load_sources(host, options)
  case sources {
    [] -> usage(host, "usage: give a <file.seq>, -c <code>, or - (stdin)")
    _ ->
      case options.command {
        Compile -> do_compile(host, sources, options)
        Check -> do_check(host, sources, options)
        Parse ->
          do_stage(
            host,
            sources,
            fn(s) { pipeline.parse_stage(s) },
            dump_program,
          )
        Elaborate ->
          do_stage(
            host,
            sources,
            fn(s) { pipeline.elaborate_stage(s) },
            dump_expr,
          )
        Run -> host.evaluate(sources, options)
        Js -> host.emit_js(sources, options)
      }
  }
}

fn usage(host: Host, message: String) -> Nil {
  io.println_error(message)
  host.halt(2)
}

/// Compile each source to DAG-JSON. With --out, write the single
/// result to the file instead of stdout.
fn do_compile(
  host: Host,
  sources: List(#(String, String)),
  options: Options,
) -> Nil {
  let results =
    list.map(sources, fn(pair) {
      let #(name, source) = pair
      case pipeline.compile(source) {
        Ok(node) -> Ok(#(name, json.to_string(dag_json.to_data_model(node))))
        Error(error) -> {
          report_error(host, name, source, error, options)
          // halt exits; the Error(_) below is unreachable and only
          // satisfies the Result return type of this map.
          let _ = host.halt(1)
          Error(Nil)
        }
      }
    })
  case options.out {
    Some(file) ->
      case results {
        [Ok(#(_, output))] ->
          case host.write_file(file, output) {
            Ok(_) -> Nil
            Error(reason) -> {
              io.println_error("cannot write " <> file <> ": " <> reason)
              host.halt(1)
            }
          }
        _ -> usage(host, "usage: --out requires exactly one input file")
      }
    None ->
      list.each(results, fn(result) {
        case result {
          Ok(#(_, output)) -> io.println(output)
          Error(_) -> Nil
        }
      })
  }
}

/// Compile without printing IR; silent on success.
fn do_check(
  host: Host,
  sources: List(#(String, String)),
  options: Options,
) -> Nil {
  list.each(sources, fn(pair) {
    let #(name, source) = pair
    case pipeline.compile(source) {
      Ok(_) -> Nil
      Error(error) -> {
        report_error(host, name, source, error, options)
        host.halt(1)
      }
    }
  })
}

/// Dump one pipeline stage's output as a structural string.
fn do_stage(
  host: Host,
  sources: List(#(String, String)),
  stage: fn(String) -> Result(a, pipeline.CompileError),
  render: fn(a) -> String,
) -> Nil {
  list.each(sources, fn(pair) {
    let #(name, source) = pair
    case stage(source) {
      Ok(value) -> io.println(render(value))
      Error(error) -> {
        report_error(
          host,
          name,
          source,
          error,
          Options(
            command: Compile,
            format_json: False,
            code: None,
            inputs: [],
            out: None,
            runtime: None,
            bindings: None,
            trusted: False,
          ),
        )
        host.halt(1)
      }
    }
  })
}

/// js deferral for the Erlang entry point: compile first so users still
/// get real diagnostics, then say so plainly. `eyg_compiler` is
/// JavaScript-target only.
pub fn defer_js(host: Host, sources: List(#(String, String))) -> Nil {
  list.each(sources, fn(pair) {
    let #(name, source) = pair
    case pipeline.compile(source) {
      Ok(_) -> Nil
      Error(error) -> {
        report_error(
          host,
          name,
          source,
          error,
          Options(
            command: Js,
            format_json: False,
            code: None,
            inputs: [],
            out: None,
            bindings: None,
            runtime: None,
            trusted: False,
          ),
        )
        host.halt(1)
      }
    }
  })
  io.println_error(
    "seq js needs the JavaScript build: "
    <> "gleam run --target javascript -m seq_compiler/js_main -- js <file.seq>",
  )
  host.halt(1)
}

/// run/eval deferral for targets without `eyg_interpreter` (the
/// Erlang entry point): compile first so users still get real
/// diagnostics, then say so plainly.
pub fn defer_evaluation(
  host: Host,
  sources: List(#(String, String)),
  options: Options,
) -> Nil {
  list.each(sources, fn(pair) {
    let #(name, source) = pair
    case pipeline.compile(source) {
      Ok(_) -> Nil
      Error(error) -> {
        report_error(host, name, source, error, options)
        host.halt(1)
      }
    }
  })
  io.println_error(
    "seq run/eval needs the JavaScript build: "
    <> "gleam run --target javascript -m seq_compiler/js_main -- run <file.seq>",
  )
  host.halt(1)
}

/// Report a compile error, with a source excerpt when the message
/// carries a byte span (`... at N..M`, as parse errors do).
fn report_error(
  _host: Host,
  name: String,
  source: String,
  error: pipeline.CompileError,
  options: Options,
) -> Nil {
  io.println_error(seq_diagnostics.report(
    name,
    source,
    error,
    options.format_json,
  ))
}

/// Structural rendering of a surface AST (stage dumps only; spans are
/// omitted, since the shape is what a user is debugging).
fn dump_program(program: ast.Program) -> String {
  let decls =
    program.decls
    |> list.map(dump_decl)
    |> string.join("\n")
  "Program(decls: [" <> decls <> "], main: " <> dump_expr(program.main) <> ")"
}

fn dump_decl(decl: ast.Decl) -> String {
  case decl {
    ast.DataDecl(name:, params:, ctors:) ->
      "DataDecl("
      <> name
      <> "<"
      <> string.join(params, ",")
      <> "> {"
      <> string.join(list.map(ctors, dump_ctor), ", ")
      <> "})"
    ast.CodataDecl(name:, params:, methods:) ->
      "CodataDecl("
      <> name
      <> "<"
      <> string.join(params, ",")
      <> "> {"
      <> string.join(list.map(methods, dump_method), ", ")
      <> "})"
    ast.ForeignDecl(name:, ..) -> "ForeignDecl(" <> name <> ")"
    ast.ExternDecl(name:, methods:, ..) ->
      "ExternDecl("
      <> name
      <> " {"
      <> string.join(list.map(methods, dump_method), ", ")
      <> "})"
    ast.HostDecl(name:, methods:, ..) ->
      "HostDecl("
      <> name
      <> " {"
      <> string.join(list.map(methods, dump_method), ", ")
      <> "})"
    ast.InstanceDecl(class:, type_args:, methods:, ..) ->
      "InstanceDecl("
      <> class
      <> "<"
      <> string.join(list.map(type_args, dump_ty), ",")
      <> "> {"
      <> string.join(
        list.map(methods, fn(pair) { pair.0 <> " = " <> dump_expr(pair.1) }),
        ", ",
      )
      <> "})"
    ast.MacroDecl(name:, params:, body:) ->
      "MacroDecl("
      <> name
      <> "("
      <> string.join(params, ",")
      <> ") = "
      <> dump_expr(body)
      <> ")"
  }
}

fn dump_ctor(ctor: ast.Ctor) -> String {
  case ctor {
    ast.Ctor(label:, arg:) -> label <> "(" <> dump_ty(arg) <> ")"
  }
}

fn dump_method(method: ast.Method) -> String {
  let args =
    method.args
    |> list.map(fn(pair) { pair.0 <> ": " <> dump_ty(pair.1) })
    |> string.join(", ")
  method.name <> "(" <> args <> "): " <> dump_ty(method.ret)
}

fn dump_ty(ty: ast.Ty) -> String {
  case ty {
    ast.TInt -> "Int"
    ast.TStr -> "Str"
    ast.TBool -> "Bool"
    ast.TUnit -> "Unit"
    ast.TVar(name:) -> name
    ast.TFun(from:, to:) -> dump_ty(from) <> " -> " <> dump_ty(to)
    ast.TRec(fields:) ->
      "{ "
      <> string.join(
        list.map(fields, fn(pair) { pair.0 <> ": " <> dump_ty(pair.1) }),
        ", ",
      )
      <> " }"
    ast.TList(elem:) -> "[" <> dump_ty(elem) <> "]"
    ast.TData(name:) -> name
    ast.TCodata(name:) -> name
    ast.TForeign(name:) -> name
  }
}

fn dump_expr(expr: ast.Expr) -> String {
  case expr {
    ast.IntLit(value:, ..) -> int.to_string(value)
    ast.StrLit(value:, ..) -> "\"" <> value <> "\""
    ast.BoolLit(value:, ..) ->
      case value {
        True -> "true"
        False -> "false"
      }
    ast.UnitLit(..) -> "unit"
    ast.Var(name:, ..) -> name
    ast.Fn(params:, ret:, body:, ..) ->
      "("
      <> string.join(
        list.map(params, fn(pair) { pair.0 <> ": " <> dump_ty(pair.1) }),
        ", ",
      )
      <> ")"
      <> case ret {
        Some(r) -> ": " <> dump_ty(r)
        None -> ""
      }
      <> " -> { "
      <> dump_expr(body)
      <> " }"
    ast.Apply(func:, args:, ..) ->
      dump_expr(func)
      <> "("
      <> string.join(list.map(args, dump_expr), ", ")
      <> ")"
    ast.Let(name:, linear:, ty:, value:, body:, ..) ->
      "let "
      <> case linear {
        True -> "linear "
        False -> ""
      }
      <> name
      <> case ty {
        Some(t) -> ": " <> dump_ty(t)
        None -> ""
      }
      <> " = "
      <> dump_expr(value)
      <> "\n"
      <> dump_expr(body)
    ast.If(cond:, then:, else_:, ..) ->
      "if "
      <> dump_expr(cond)
      <> " then "
      <> dump_expr(then)
      <> " else "
      <> dump_expr(else_)
    ast.Case(scrut:, arms:, else_:, ..) ->
      "match ("
      <> dump_expr(scrut)
      <> ") { "
      <> string.join(
        list.map(arms, fn(arm) {
          dump_arm(arm) <> " -> { " <> dump_expr(arm.body) <> " }"
        }),
        "\n",
      )
      <> case else_ {
        Some(e) -> "\n| (_) -> { " <> dump_expr(e) <> " }"
        None -> ""
      }
      <> " }"
    ast.RecordLit(fields:, ..) ->
      "{ "
      <> string.join(
        list.map(fields, fn(pair) { pair.0 <> ": " <> dump_expr(pair.1) }),
        ", ",
      )
      <> " }"
    ast.RecordUpdate(fields:, base:, ..) ->
      "{ "
      <> string.join(
        list.map(fields, fn(pair) { pair.0 <> ": " <> dump_expr(pair.1) }),
        ", ",
      )
      <> ", .."
      <> dump_expr(base)
      <> " }"
    ast.ListLit(elements:, ..) ->
      "["
      <> string.join(
        list.map(elements, fn(elem) {
          case elem {
            ast.Elem(expr:) -> dump_expr(expr)
            ast.Spread(expr:) -> ".." <> dump_expr(expr)
          }
        }),
        ", ",
      )
      <> "]"
    ast.Select(expr:, field:, ..) -> dump_expr(expr) <> "." <> field
    ast.CodataLit(name:, methods:, ..) ->
      name
      <> " { "
      <> string.join(
        list.map(methods, fn(pair) { pair.0 <> " = " <> dump_expr(pair.1) }),
        ", ",
      )
      <> " }"
    ast.CtorLit(label:, arg:, ..) ->
      case arg {
        Some(value) -> label <> "(" <> dump_expr(value) <> ")"
        None -> label
      }
    ast.WithCap(name:, ty:, handler:, body:, ..) ->
      "with "
      <> name
      <> ": "
      <> dump_ty(ty)
      <> " = "
      <> dump_expr(handler)
      <> " do "
      <> dump_expr(body)
    ast.Builtin(name:, args:, ..) ->
      "!" <> name <> "(" <> string.join(list.map(args, dump_expr), ", ") <> ")"
    ast.ContentRef(cid:, ..) -> "#" <> cid
  }
}

fn dump_arm(arm: ast.Arm) -> String {
  pattern_text(arm.pattern)
}

fn pattern_text(pattern: ast.Pattern) -> String {
  case pattern {
    ast.PCtor(label:, sub:, ..) ->
      case sub {
        None -> label
        Some(sub) -> label <> "(" <> pattern_text(sub) <> ")"
      }
    ast.PVar(name:, ..) -> name
    ast.PWild(..) -> "_"
  }
}
