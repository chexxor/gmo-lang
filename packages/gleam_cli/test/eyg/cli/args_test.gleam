import eyg/cli/args
import eyg/cli/report
import gleam/option.{None, Some}
import gleam/string
import touch_grass/source

// CLI arguments answer two questions: what to run, and how the diagnostic
// channel should encode a failure. The assertions here name the command; the
// flag tests at the bottom pin `--format`.
fn command(arguments: List(String)) -> args.Args {
  let #(parsed, _format) = args.parse(arguments)
  parsed
}

pub fn run_test() {
  let file = "example.eyg.json"
  assert args.Run(source.File(file), None, [], None) == command(["run", file])
}

pub fn run_code_test() {
  let code = "!print(\"hello\")"
  assert args.Run(source.Code(code), None, [], None)
    == command(["run", "-c", code])
}

pub fn run_code_long_flag_test() {
  let code = "!print(\"hello\")"
  assert args.Run(source.Code(code), None, [], None)
    == command(["run", "--code", code])
}

pub fn run_stdin_test() {
  assert args.Run(source.Stdin, None, [], None) == command(["run", "-"])
}

pub fn run_stdin_long_flag_test() {
  assert args.Run(source.Stdin, None, [], None) == command(["run", "--stdin"])
}

pub fn run_with_policy_test() {
  assert args.Run(
      source.File("a.eyg"),
      Some(source.File("policy.eyg")),
      [],
      None,
    )
    == command(["run", "--policy", "policy.eyg", "a.eyg"])
}

pub fn run_policy_code_test() {
  let code = "!print(\"hello\")"
  assert args.Run(source.Code(code), Some(source.File("policy.eyg")), [], None)
    == command(["run", "--policy", "policy.eyg", "-c", code])
}

pub fn policy_without_program_is_usage_test() {
  let assert args.InvalidArguments(message) = command(["run", "--policy"])
  assert string.starts_with(message, "usage: eyg run --policy")
}

pub fn eval_code_test() {
  let code = "!int_add(1, 1)"
  assert args.Eval(source.Code(code), None, None)
    == command(["eval", "-c", code])
}

pub fn eval_stdin_test() {
  assert args.Eval(source.Stdin, None, None) == command(["eval", "-"])
}

pub fn eval_stdin_long_flag_test() {
  assert args.Eval(source.Stdin, None, None) == command(["eval", "--stdin"])
}

pub fn eval_with_policy_test() {
  let code = "!int_add(1, 1)"
  assert args.Eval(source.Code(code), Some(source.File("policy.eyg")), None)
    == command(["eval", "--policy", "policy.eyg", "-c", code])
}

pub fn run_policy_is_documented_test() {
  assert string.contains(args.help_text, "run --policy <m> <src>")
  assert string.contains(args.help_text, "eval --policy <m>")
  assert string.contains(args.help_text, "script --policy <m> <file> [args...]")
}

pub fn check_stdin_test() {
  assert args.Check(source.Stdin, classes: None, offline: False)
    == command(["check", "-"])
}

pub fn check_stdin_long_flag_test() {
  assert args.Check(source.Stdin, classes: None, offline: False)
    == command(["check", "--stdin"])
}

pub fn check_offline_flag_test() {
  assert args.Check(source.File("main.eyg"), classes: None, offline: True)
    == command(["check", "--offline", "main.eyg"])
}

pub fn check_offline_is_documented_test() {
  assert string.contains(args.help_text, "check --offline")
}

pub fn compile_offline_flag_is_documented_test() {
  assert string.contains(args.help_text, "compile --offline")
}

pub fn compile_refs_is_documented_test() {
  assert string.contains(args.help_text, "compile --refs <file>")
}

pub fn compile_code_test() {
  let code = "!int_add(1, 1)"
  assert args.Compile(
      source.Code(code),
      classes: None,
      refs: None,
      offline: False,
      module: False,
      uncurried: False,
      answers: [],
      externs: [],
    )
    == command(["compile", "-c", code])
}

pub fn compile_stdin_test() {
  assert args.Compile(
      source.Stdin,
      classes: None,
      refs: None,
      offline: False,
      module: False,
      uncurried: False,
      answers: [],
      externs: [],
    )
    == command(["compile", "-"])
}

pub fn compile_stdin_long_flag_test() {
  assert args.Compile(
      source.Stdin,
      classes: None,
      refs: None,
      offline: False,
      module: False,
      uncurried: False,
      answers: [],
      externs: [],
    )
    == command(["compile", "--stdin"])
}

pub fn compile_refs_test() {
  assert args.Compile(
      source.File("main.eyg"),
      classes: None,
      refs: Some("refs.json"),
      offline: False,
      module: False,
      uncurried: False,
      answers: [],
      externs: [],
    )
    == command(["compile", "--refs", "refs.json", "main.eyg"])
}

pub fn compile_offline_test() {
  assert args.Compile(
      source.File("main.eyg"),
      classes: None,
      refs: None,
      offline: True,
      module: False,
      uncurried: False,
      answers: [],
      externs: [],
    )
    == command(["compile", "--offline", "main.eyg"])
}

pub fn compile_refs_and_offline_test() {
  assert args.Compile(
      source.File("main.eyg"),
      classes: None,
      refs: Some("refs.json"),
      offline: True,
      module: False,
      uncurried: False,
      answers: [],
      externs: [],
    )
    == command(["compile", "main.eyg", "--refs", "refs.json", "--offline"])
}

pub fn compile_refs_without_file_test() {
  case command(["compile", "--refs"]) {
    args.InvalidArguments(_) -> Nil
    _ -> panic as "expected a refusal for a --refs without a file"
  }
}

pub fn compile_module_code_test() {
  let code = "!int_add(1, 1)"
  assert args.Compile(
      source.Code(code),
      classes: None,
      refs: None,
      offline: False,
      module: True,
      uncurried: False,
      answers: [],
      externs: [],
    )
    == command(["compile", "--module", "-c", code])
}

pub fn compile_module_after_code_test() {
  let code = "!int_add(1, 1)"
  assert args.Compile(
      source.Code(code),
      classes: None,
      refs: None,
      offline: False,
      module: True,
      uncurried: False,
      answers: [],
      externs: [],
    )
    == command(["compile", "-c", code, "--module"])
}

pub fn compile_module_file_test() {
  assert args.Compile(
      source.File("main.eyg"),
      classes: None,
      refs: None,
      offline: False,
      module: True,
      uncurried: False,
      answers: [],
      externs: [],
    )
    == command(["compile", "--module", "main.eyg"])
}

pub fn compile_module_uncurried_test() {
  assert args.Compile(
      source.File("main.eyg"),
      classes: None,
      refs: None,
      offline: False,
      module: True,
      uncurried: True,
      answers: [],
      externs: [],
    )
    == command(["compile", "main.eyg", "--uncurried", "--module"])
}

pub fn script_from_cid_test() {
  let cid = "#baguqeerat6kjk2gjedpjcv4tuh5qiozijzgbhenep5cjfbe7vgc2ehjcqlma"
  assert args.Script(source.Code(cid), [], None, None) == command([cid])
}

pub fn script_from_cid_with_args_test() {
  let cid = "#baguqeerat6kjk2gjedpjcv4tuh5qiozijzgbhenep5cjfbe7vgc2ehjcqlma"
  assert args.Script(source.Code(cid), ["a", "b"], None, None)
    == command([cid, "a", "b"])
}

pub fn script_from_package_test() {
  assert args.Script(source.Code("@standard"), [], None, None)
    == command(["@standard"])
}

pub fn script_with_policy_test() {
  assert args.Script(
      source.File("a.eyg"),
      ["x"],
      Some(source.File("policy.eyg")),
      None,
    )
    == command(["script", "--policy", "policy.eyg", "a.eyg", "x"])
}

pub fn signatory_inspection_commands_test() {
  assert command(["signatory", "list"]) == args.SignatoryList
  assert command(["signatory", "show", "personal"])
    == args.SignatoryShow("personal")
  assert string.contains(args.help_text, "signatory list")
  assert string.contains(args.help_text, "signatory show <name>")
}

pub fn malformed_signatory_commands_are_not_scripts_test() {
  let assert args.InvalidArguments(message) = command(["signatory", "show"])
  assert string.starts_with(message, "usage: eyg signatory initial <name>")
  assert command(["script", "signatory", "list"])
    == args.Script(source.File("signatory"), ["list"], None, None)
}

pub fn script_with_policy_none_for_plain_script_test() {
  assert args.Script(source.File("a.eyg"), [], None, None) == command(["a.eyg"])
}

pub fn overlay_without_file_shows_usage_test() {
  let assert args.InvalidArguments(message) = command(["overlay"])
  assert message
    == "usage: eyg overlay <file> | eyg overlay -c <code> | eyg overlay -"
  let assert args.InvalidArguments(_) = command(["overlay", "--help"])
}

/// Text is the default, so nothing about the existing commands changes.
pub fn format_defaults_to_text_test() {
  assert args.parse(["check", "-c", "1"])
    == #(
      args.Check(source.Code("1"), classes: None, offline: False),
      report.Text,
    )
}

pub fn format_json_after_the_command_test() {
  assert args.parse(["check", "--format", "json", "-c", "1"])
    == #(
      args.Check(source.Code("1"), classes: None, offline: False),
      report.Json,
    )
}

pub fn format_json_before_the_command_test() {
  assert args.parse(["--format", "json", "eval", "-c", "1"])
    == #(args.Eval(source.Code("1"), None, None), report.Json)
}

pub fn format_text_is_the_default_spelled_out_test() {
  assert args.parse(["eval", "--format", "text", "-c", "1"])
    == #(args.Eval(source.Code("1"), None, None), report.Text)
}

/// A format the tool does not have is refused, and the usage message that
/// reports it is written in the encoding a reader expects.
pub fn unknown_format_is_refused_test() {
  let assert args.InvalidArguments(message) =
    command(["check", "--format", "yaml", "-c", "1"])
  assert message == "unknown format 'yaml', expected text or json"
  assert args.parse(["check", "--format", "yaml", "-c", "1"]).1 == report.Text
}

/// Past the command position a `--format` token is one of the program's own
/// arguments. It is refused rather than handed to a program that never asked
/// for it, because a flag that silently changes hands is the failure mode this
/// whole change is about.
pub fn format_past_the_command_is_refused_test() {
  let assert args.InvalidArguments(message) =
    command(["script", "prog.eyg", "--format", "json"])
  assert string.contains(message, "straight after the command")
  let assert args.InvalidArguments(_) =
    command(["prog.eyg", "--format", "json"])
  let assert args.InvalidArguments(_) =
    command(["script", "-c", "1", "--format", "json"])
  let assert args.InvalidArguments(_) = command(["--format"])
  // The refusal does not silence the encoding question for the report itself.
  assert args.parse(["prog.eyg", "--format", "json"]).1 == report.Text
}

/// The rule is only about `--format`: a script's other arguments still reach
/// the script.
pub fn a_script_keeps_its_other_arguments_test() {
  assert command(["script", "prog.eyg", "--name", "x"])
    == args.Script(source.File("prog.eyg"), ["--name", "x"], None, None)
}

/// A duplicated `--format` is refused, not consumed: the first one taken and
/// a second one further along would otherwise hand the flag - and the words
/// around it - to a program that never asked for it.
pub fn a_duplicated_format_is_refused_test() {
  let assert args.InvalidArguments(message) =
    command(["--format", "json", "--format", "text", "check", "-c", "1"])
  assert string.contains(message, "straight after the command")
  let assert args.InvalidArguments(_) =
    command(["check", "--format", "json", "--format", "text", "-c", "1"])
  // The refusal does not silence the encoding question for the report itself.
  assert args.parse(["--format", "json", "--format", "text", "check", "-c", "1"]).1
    == report.Text
}

pub fn help_documents_the_format_flag_test() {
  assert string.contains(args.help_text, "--format json")
  assert string.contains(args.help_text, "--format text")
  assert string.contains(args.help_text, "standard error")
}

pub fn run_with_one_answer_test() {
  assert args.Run(
      source.File("example.eyg"),
      None,
      [#("clock", "\"noon\"")],
      None,
    )
    == command(["run", "--answer", "clock=\"noon\"", "example.eyg"])
}

pub fn run_with_repeated_answers_test() {
  let answers = [#("clock", "\"noon\""), #("http", "\"hello\"")]
  assert args.Run(source.File("example.eyg"), None, answers, None)
    == command([
      "run",
      "--answer",
      "clock=\"noon\"",
      "--answer",
      "http=\"hello\"",
      "example.eyg",
    ])
}

pub fn run_answer_after_the_source_test() {
  assert args.Run(
      source.File("example.eyg"),
      None,
      [#("clock", "\"noon\"")],
      None,
    )
    == command(["run", "example.eyg", "--answer", "clock=\"noon\""])
}

pub fn run_answer_without_an_equals_test() {
  let assert args.InvalidArguments(message) =
    command(["run", "--answer", "clock", "example.eyg"])
  assert string.contains(message, "no `=`")
}

pub fn run_answer_with_an_empty_source_test() {
  let assert args.InvalidArguments(message) =
    command(["run", "--answer", "clock=", "example.eyg"])
  assert string.contains(message, "empty")
}

pub fn run_duplicate_answer_test() {
  let assert args.InvalidArguments(message) =
    command([
      "run",
      "--answer",
      "clock=1",
      "--answer",
      "clock=2",
      "example.eyg",
    ])
  assert string.contains(message, "a second answer")
}

pub fn run_answer_with_policy_test() {
  let assert args.InvalidArguments(message) =
    command([
      "run",
      "--answer",
      "clock=1",
      "--policy",
      "policy.eyg",
      "example.eyg",
    ])
  assert string.contains(message, "does not combine")
}

pub fn help_documents_the_answer_flag_test() {
  assert string.contains(args.help_text, "--answer <name>=<source>")
}

pub fn elaborate_takes_a_program_and_a_class_table_test() {
  assert command(["elaborate", "main.eyg"])
    == args.Elaborate(source.File("main.eyg"), source.Code("[]"))
  assert command(["elaborate", "main.eyg", "--table", "classes.json"])
    == args.Elaborate(source.File("main.eyg"), source.File("classes.json"))
  assert command(["elaborate", "--table", "classes.json", "main.eyg"])
    == args.Elaborate(source.File("main.eyg"), source.File("classes.json"))
  assert command(["elaborate", "-c", "1", "--table", "classes.json"])
    == args.Elaborate(source.Code("1"), source.File("classes.json"))
  assert command(["elaborate", "--table", "classes.json", "-c", "1"])
    == args.Elaborate(source.Code("1"), source.File("classes.json"))
}

pub fn elaborate_can_read_either_input_from_stdin_test() {
  assert command(["elaborate", "-"])
    == args.Elaborate(source.Stdin, source.Code("[]"))
  assert command(["elaborate", "--stdin", "--table", "classes.json"])
    == args.Elaborate(source.Stdin, source.File("classes.json"))
  assert command(["elaborate", "main.eyg", "--table", "-"])
    == args.Elaborate(source.File("main.eyg"), source.Stdin)
  assert command(["elaborate", "--table", "-", "-c", "1"])
    == args.Elaborate(source.Code("1"), source.Stdin)
}

/// A malformed `elaborate` invocation must not fall through to running a script
/// called `elaborate`.
pub fn malformed_elaborate_commands_are_not_scripts_test() {
  let assert args.InvalidArguments(message) = command(["elaborate"])
  assert string.starts_with(message, "usage: eyg elaborate")
  let assert args.InvalidArguments(_) = command(["elaborate", "--table"])
  let assert args.InvalidArguments(_) = command(["elaborate", "--help"])
  let assert args.InvalidArguments(_) = command(["elaborate", "-x", "y"])
  assert string.contains(args.help_text, "elaborate <file>")
}

/// `--classes` is the flag that turns the class pass on for the commands that
/// read a program, and it may sit on either side of the program; for `elaborate`
/// it is a synonym of `--table`.
pub fn classes_flag_is_taken_before_the_command_test() {
  assert command(["run", "--classes", "classes.json", "main.eyg"])
    == args.Run(
      source.File("main.eyg"),
      None,
      [],
      Some(source.File("classes.json")),
    )
  assert command(["--classes", "-", "check", "-c", "1"])
    == args.Check(source.Code("1"), Some(source.Stdin), False)
  assert command(["elaborate", "--classes", "classes.json", "main.eyg"])
    == args.Elaborate(source.File("main.eyg"), source.File("classes.json"))
}

pub fn classes_without_a_table_is_usage_test() {
  let assert args.InvalidArguments(message) = command(["run", "--classes"])
  assert string.starts_with(message, "--classes needs a class table")
}

/// The declaration flags are pulled out of argv before the command is read, so they
/// may sit on either side of the program. They are not part of the command's own
/// argument list.
pub fn declared_flags_are_taken_before_the_command_test() {
  let assert Ok(#(rest, declared)) =
    args.take_declared(["run", "main.eyg", "--ffi", "./host.mjs"])
  assert rest == ["run", "main.eyg"]
  assert declared
    == args.Declared(contract: None, ffi: ["./host.mjs"], certificates: [])

  let assert Ok(#(rest, declared)) =
    args.take_declared([
      "--ffi",
      "./a.mjs",
      "eval",
      "-c",
      "1",
      "--ffi",
      "./b.mjs",
    ])
  assert rest == ["eval", "-c", "1"]
  assert declared.ffi == ["./a.mjs", "./b.mjs"]

  let assert Ok(#(_rest, declared)) =
    args.take_declared([
      "--certificate",
      "./host.eygffi.json",
      "check",
      "-c",
      "1",
    ])
  assert declared.certificates == ["./host.eygffi.json"]
  assert declared.contract == None

  let assert Ok(#(rest, declared)) =
    args.take_declared(["check", "-c", "1", "--contract", "./builtins.json"])
  assert rest == ["check", "-c", "1"]
  assert declared.contract == Some("./builtins.json")
}

pub fn undeclared_means_no_boundary_test() {
  let assert Ok(#(rest, declared)) = args.take_declared(["run", "main.eyg"])
  assert rest == ["run", "main.eyg"]
  assert declared == args.undeclared
}

/// A flag that names a file has to have one; silently ignoring a bare `--ffi` would
/// make a typo look like a successful run.
pub fn declaration_flags_need_their_argument_test() {
  let assert Error(reason) = args.take_declared(["run", "main.eyg", "--ffi"])
  assert string.contains(reason, "--ffi needs a module")
  let assert Error(reason) = args.take_declared(["--contract"])
  assert string.contains(reason, "--contract needs a contract file or CID")
  let assert Error(reason) = args.take_declared(["--certificate"])
  assert string.contains(reason, "--certificate needs the certificate file")
}

pub fn pack_file_test() {
  assert args.Pack(source.File("main.eyg"), out: "hello.eygpkg", classes: None)
    == command(["bundle", "--entry", "main.eyg", "--out", "hello.eygpkg"])
}

pub fn pack_stdin_test() {
  assert args.Pack(source.Stdin, out: "hello.eygpkg", classes: None)
    == command(["bundle", "--entry", "-", "--out", "hello.eygpkg"])
}

pub fn pack_content_reference_test() {
  let code = "#baguqeera"
  assert args.Pack(source.Code(code), out: "hello.eygpkg", classes: None)
    == command(["bundle", "--entry", code, "--out", "hello.eygpkg"])
}

/// `--classes` is pulled out before the command is read, so it may sit on either
/// side of `pack`, and the table it names rides on the `Pack` command.
pub fn pack_with_classes_threads_the_table_test() {
  assert args.Pack(
      source.File("main.eyg"),
      out: "hello.eygpkg",
      classes: Some(source.File("monoid.json")),
    )
    == command([
      "--classes",
      "monoid.json",
      "bundle",
      "--entry",
      "main.eyg",
      "--out",
      "hello.eygpkg",
    ])
}

pub fn pack_without_an_output_is_usage_test() {
  let assert args.InvalidArguments(message) =
    command(["bundle", "--entry", "main.eyg"])
  assert string.contains(message, "usage: eyg bundle")
}

pub fn bundle_is_documented_test() {
  assert string.contains(args.help_text, "bundle --entry <ref> --out <file>")
  assert string.contains(args.help_text, "cultivar resolve <name>")
  assert string.contains(args.help_text, "cultivar (package)")
}

pub fn add_file_test() {
  assert args.Add(file: "hello.eygpkg", name: None)
    == command(["add", "hello.eygpkg"])
}

pub fn add_with_a_name_test() {
  assert args.Add(file: "hello.eygpkg", name: Some("greeting"))
    == command(["add", "hello.eygpkg", "--as", "greeting"])
  assert args.Add(file: "hello.eygpkg", name: Some("greeting"))
    == command(["add", "--as", "greeting", "hello.eygpkg"])
}

pub fn add_without_a_file_is_usage_test() {
  let assert args.InvalidArguments(message) = command(["add"])
  assert string.contains(message, "usage: eyg add")
}

pub fn add_is_documented_test() {
  assert string.contains(args.help_text, "add <file>")
}

pub fn lock_file_test() {
  assert args.Lock(input: source.File("main.eyg"), verify: False)
    == command(["lock", "main.eyg"])
}

pub fn lock_code_test() {
  let code = "@hello"
  assert args.Lock(input: source.Code(code), verify: False)
    == command(["lock", "-c", code])
}

pub fn lock_stdin_test() {
  assert args.Lock(input: source.Stdin, verify: False) == command(["lock", "-"])
}

pub fn lock_verify_test() {
  // The flag sits anywhere among the source words.
  assert args.Lock(input: source.File("main.eyg"), verify: True)
    == command(["lock", "--verify", "main.eyg"])
  assert args.Lock(input: source.File("main.eyg"), verify: True)
    == command(["lock", "main.eyg", "--verify"])
}

pub fn lock_merge_test() {
  assert args.LockMerge(base: "a", ours: "b", theirs: "c")
    == command(["lock", "--merge", "a", "b", "c"])
}

pub fn lock_merge_needs_three_lockfiles_test() {
  let assert args.InvalidArguments(message) = command(["lock", "--merge", "a"])
  assert string.contains(message, "usage: eyg lock --merge")
  let assert args.InvalidArguments(message) =
    command(["lock", "--merge", "a", "b", "c", "d"])
  assert string.contains(message, "usage: eyg lock --merge")
}

pub fn lock_refuses_reference_sources_test() {
  // A lockfile needs a home beside a project source; neither reference form
  // has one, so both are refused with the usage line.
  let assert args.InvalidArguments(message) = command(["lock", "#abc123"])
  assert string.contains(message, "usage: eyg lock")
  let assert args.InvalidArguments(message) = command(["lock", "@hello"])
  assert string.contains(message, "usage: eyg lock")
}

pub fn lock_without_a_source_is_usage_test() {
  let assert args.InvalidArguments(message) = command(["lock"])
  assert string.contains(message, "usage: eyg lock")
}

pub fn lock_is_documented_test() {
  assert string.contains(args.help_text, "lock <file>")
  assert string.contains(args.help_text, "lock --verify <src>")
  assert string.contains(args.help_text, "lock --merge <base> <ours> <theirs>")
}

// ---------------------------------------------------------------------------
// cultivar resolve
// ---------------------------------------------------------------------------

pub fn cultivar_resolve_parses_test() {
  assert args.PackageResolve(
      name: "hello",
      anchor: Some("https://directory.test"),
      fingerprint: Some("abcd"),
      key: None,
      force: False,
    )
    == command([
      "cultivar",
      "resolve",
      "hello",
      "--directory",
      "https://directory.test",
      "--fingerprint",
      "abcd",
    ])
}

pub fn cultivar_resolve_key_form_parses_test() {
  assert args.PackageResolve(
      name: "hello",
      anchor: None,
      fingerprint: None,
      key: Some("deadbeef"),
      force: False,
    )
    == command(["cultivar", "resolve", "hello", "--key", "deadbeef"])
}

pub fn cultivar_resolve_force_parses_test() {
  let assert args.PackageResolve(force: True, ..) =
    command(["cultivar", "resolve", "hello", "--force"])
}

pub fn cultivar_resolve_without_a_name_is_usage_test() {
  let assert args.InvalidArguments(message) = command(["cultivar", "resolve"])
  assert string.contains(message, "resolve needs a name")
}

pub fn cultivar_resolve_refuses_a_repeated_flag_test() {
  let assert args.InvalidArguments(message) =
    command([
      "cultivar",
      "resolve",
      "hello",
      "--directory",
      "a",
      "--directory",
      "b",
    ])
  assert string.contains(message, "given twice")
}

pub fn cultivar_resolve_refuses_the_old_flag_test() {
  let assert args.InvalidArguments(message) =
    command(["cultivar", "resolve", "hello", "--anchor", "a"])
  assert string.contains(message, "unknown flag '--anchor'")
}

pub fn cultivar_resolve_refuses_an_unknown_flag_test() {
  let assert args.InvalidArguments(message) =
    command(["cultivar", "resolve", "hello", "--nope"])
  assert string.contains(message, "unknown flag '--nope'")
}

pub fn cultivar_resolve_needs_a_value_test() {
  let assert args.InvalidArguments(message) =
    command(["cultivar", "resolve", "hello", "--fingerprint"])
  assert string.contains(message, "--fingerprint needs a fingerprint")
}

pub fn cultivar_procure_parses_test() {
  assert args.CultivarProcure(name: "hello")
    == command(["cultivar", "procure", "hello"])
}

pub fn cultivar_procure_without_a_name_is_usage_test() {
  let assert args.InvalidArguments(message) = command(["cultivar", "procure"])
  assert string.contains(message, "procure needs a name")
}

pub fn the_old_package_name_is_a_redirect_test() {
  let assert args.InvalidArguments(message) = command(["package", "init", "x"])
  assert string.contains(message, "is now `eyg cultivar`")
}
