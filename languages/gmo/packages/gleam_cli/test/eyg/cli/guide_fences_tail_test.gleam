//// The guide-fence tail: every remaining guide whose ```eyg fences were not yet
//// accounted for by a suite.
////
//// The other fence suites cover their guides: fs_edit_guide_test (the fs and
//// edit guides), guide_fences_test (class_dictionaries and syntax), the
//// published_fixture tests (json, writing_tests_with_aok, locate_me), and
//// guides/use/errors.md is generated from the error corpus, whose pins are
//// snapshot-tested by the two error_corpus_test files - the page regenerates
//// byte-identical from them. This suite takes the rest, fence by fence.
////
//// Every ```eyg fence in the guides below is accounted for: it either RUNS
//// (the fence is a complete program, executed through the sandbox exactly
//// as the CLI would execute it) or it is RECORDED with the reason it cannot
//// run. A fence the table does not know fails the suite, and so does an
//// entry no fence matches - the guide cannot drift, in either direction.
////
//// The recorded fences are classification, not laziness:
////
////   - a `let`-only chain is not a program: the CLI answers "program must
////     end with valid expression", so the explanatory snippets are recorded;
////   - the fences naming the `DNSimple`, `Vimeo` and `GitHub` effects are
////     eyg.run web-workspace fences: those effects are not among the CLI's
////     computer effects, so no CLI sandbox can perform them;
////   - the hole illustrations of understanding_the_formal_proof.md name a
////     class, not a binding; the page itself states that elaboration is a
////     separate pass and that the installed CLI has no `elaborate` command.
////
//// The fences that run get real environments: `@standard` resolves through
//// the offline hub fixture, and the service guides' `Fetch` targets are
//// answered by canned fixtures routed on host and path. The CWD fence runs
//// from a source directory that is not the CWD, so a source-relative
//// resolution would miss the file and the program would abort.

import eyg/cli/check
import eyg/cli/eval
import eyg/cli/helpers
import eyg/cli/hub_fixture
import eyg/cli/report
import eyg/cli/run
import eyg/cli/script
import gleam/bit_array
import gleam/http/request.{type Request}
import gleam/http/response
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import loam/sandbox
import loam/system
import midas/effect
import simplifile
import touch_grass/source

// ---------------------------------------------------------------------------
// The shapes.
// ---------------------------------------------------------------------------

/// A canned network answer, routed on host + path.
type Answer {
  Answer(host: String, path: String, status: Int, body: String)
}

/// What the sandbox looks like while a fence runs.
type Setup {
  Setup(
    /// The directory the CWD effect names.
    cwd: String,
    /// Where the fence's source file is mounted; its directory is the source
    /// directory the relative imports resolve from.
    source_path: String,
    /// Files mounted beside the source (fixtures the fence reads).
    files: List(#(String, String)),
    /// Environment variables the fence's Env effect reads.
    env: List(#(String, String)),
    /// Canned Fetch answers for the non-hub hosts.
    answers: List(Answer),
    /// Serve the offline hub fixture, so `@standard` resolves.
    hub: Bool,
  )
}

/// What a running fence must do: the first stdout line it produces
/// (`None`: it must produce no output at all). Every running fence is a
/// complete program, so it must also exit 0.
type Expect {
  Expect(stdout: Option(String))
}

/// Which CLI command runs the fence - the four a guide fence can be.
type Runner {
  RunnerRun
  RunnerEval
  RunnerScript
  RunnerCheck
}

type Entry {
  Entry(first_line: String, runner: Runner, expect: Expect)
  Recorded(first_line: String, why: String)
}

type Guide {
  Guide(path: String, entries: List(Entry), setup: Setup)
}

fn plain_setup() -> Setup {
  Setup(
    cwd: "/work",
    source_path: "/work/example.eyg",
    files: [],
    env: [],
    answers: [],
    hub: False,
  )
}

// ---------------------------------------------------------------------------
// The entry point.
// ---------------------------------------------------------------------------

pub fn guide_fence_tail_test() {
  let failures =
    list.flatten([
      check_guide(builtins_reference()),
      check_guide(file_resolution()),
      check_guide(writing_scripts()),
      check_guide(workspace_modules()),
      check_guide(http_fetch()),
      check_guide(netlify()),
      check_guide(ollama()),
      check_guide(tavily()),
      check_guide(formal_proof()),
      check_guide(dnsimple()),
      check_guide(vimeo()),
      check_guide(github()),
      check_guide(type_system()),
      check_guide(sharing_macros()),
    ])
  // Each failure names its guide, so the first one is actionable.
  assert failures == []
}

// ---------------------------------------------------------------------------
// The tables. One entry per fence, in document order; the first line pins the
// fence, the expectation pins what must happen.
// ---------------------------------------------------------------------------

fn sharing_macros() -> Guide {
  Guide(
    path: "../../../../guides/use/sharing_macros.md",
    setup: plain_setup(),
    entries: [
      Recorded(
        "// field_get.eyg",
        "a module, not a program: it bundles with eyg bundle and lands with eyg add, the two steps between the fences; the stranger path is verified by hand in /tmp/stranger, not by the sandbox",
      ),
      Recorded(
        "// consumer.eyg",
        "the CID it imports is the one step 2 prints, so the fence only runs after bundle + add have landed the block; verified by hand (36) in /tmp/stranger",
      ),
      Recorded(
        "// upstream_reading.eyg — what upstream EYG sees: no expansion phase",
        "upstream reading: no expansion phase, fails with `function expected got: {effects: [], transformer: fn(a) { ... }}` — verified by hand with dist/eyg; under the gmo sandbox the same fence expands to 21",
      ),
      Recorded(
        "// shadowed.eyg — same name, plain function below the transformer",
        "reads differently per binary: upstream takes the later binding (42), gmo expands the call before checking so the transformer wins (21) — verified by hand with both dist/eyg and dist/gmo",
      ),
    ],
  )
}

fn file_resolution() -> Guide {
  Guide(
    path: "../../../../guides/use/file_resolution.md",
    // The CWD fence runs from /elsewhere, not /work: the file it reads is
    // mounted under the CWD, so a source-directory resolution would miss it
    // and the program would abort. Exit 0 proves the CWD was used.
    setup: Setup(
      cwd: "/work",
      source_path: "/elsewhere/prog.eyg",
      files: [#("/work/config.json", "fixture config\n")],
      env: [],
      answers: [],
      hub: False,
    ),
    entries: [
      Recorded(
        "// app/entry.eyg",
        "an explanatory snippet: a let-only chain is not a program (the CLI answers \"program must end with valid expression\"). The behaviour the snippet shows - relative imports resolve from the source directory, whatever the CWD - is what fs_edit_guide_test runs: its fences live at /guides/example.eyg and import ../eyg_packages/... while the CWD effect names /work",
      ),
      Entry(
        "let cwd = match perform CWD({}) {",
        RunnerRun,
        Expect(stdout: None),
      ),
      Recorded(
        "let source = perform Source({})",
        "the page's own future direction: the Source effect does not exist; this fence is aspirational prose, not a program",
      ),
    ],
  )
}

fn builtins_reference() -> Guide {
  Guide(
    path: "../../../../guides/use/builtins_reference.md",
    setup: plain_setup(),
    entries: [
      Recorded(
        "let _ = !list_fold(items, {}, (item, _) -> {",
        "an idioms snippet: a let-only chain is not a program (the CLI answers \"program must end with valid expression\"), and `items` is bound by the prose around it - the page shows the fold-as-each idiom, and the signature table above is what pins `list_fold`",
      ),
      Recorded(
        "let {head, tail} = !string_split(text, \"\\n\")",
        "an idioms snippet: a let-only chain is not a program (the CLI answers \"program must end with valid expression\"), and `text` is bound by the prose around it - the page shows the split-into-lines idiom",
      ),
    ],
  )
}

fn writing_scripts() -> Guide {
  Guide(
    path: "../../../../guides/learn/writing_scripts.md",
    setup: plain_setup(),
    entries: [
      Entry(
        "#!/usr/bin/env eyg",
        RunnerScript,
        Expect(stdout: Some("Hello, World!")),
      ),
      Recorded(
        "// entry.eyg",
        "the import path is a placeholder ('./path/to/tests.eyg' does not exist): the fence shows the shape of a script record and a shell config, and script_test pins that shape",
      ),
    ],
  )
}

fn workspace_modules() -> Guide {
  Guide(
    path: "../../../../guides/use/workspace_modules.md",
    setup: plain_setup(),
    entries: [
      Recorded(
        "let relative = import \"./index.eyg.json\"",
        "a let-only fragment: not a program (the CLI answers \"program must end with valid expression\")",
      ),
    ],
  )
}

fn http_fetch() -> Guide {
  Guide(
    path: "../../../../guides/use/http_fetch.md",
    setup: Setup(
      cwd: "/work",
      source_path: "/work/example.eyg",
      files: [],
      env: [],
      answers: [
        Answer("bbc.co.uk", "/", 200, "<html>fixture page</html>"),
        Answer("example.com", "/comment", 200, "{\"ok\":true}"),
      ],
      hub: True,
    ),
    entries: [
      // Both fences end in a `let` with no final expression: they show the
      // shape of a fetch call, they are not complete programs. Fence 1's
      // function body ends in a `let` too, so it does not even parse.
      Recorded(
        "let http = @standard.http",
        "the fence ends in a `let` with no final expression, so it is not a complete program (the CLI answers \"program must end with valid expression\")",
      ),
      Recorded(
        "let http = @standard.http",
        "the fence ends in a `let` with no final expression, and its post_to_example function body ends in a `let` too, so it does not even parse",
      ),
    ],
  )
}

fn netlify() -> Guide {
  Guide(
    path: "../../../../guides/use/netlify.md",
    setup: Setup(
      cwd: "/work",
      source_path: "/work/example.eyg",
      files: [],
      env: [#("NETLIFY_AUTH_TOKEN", "fixture-token")],
      answers: [
        Answer(
          "api.netlify.com",
          "/api/v1/sites",
          200,
          "[{\"id\":\"fixture\"}]",
        ),
      ],
      hub: False,
    ),
    entries: [
      // The fence prints "status 200" once the canned answer lands.
      Entry(
        "let token = match perform Env(\"NETLIFY_AUTH_TOKEN\") {",
        RunnerRun,
        Expect(stdout: Some("status 200")),
      ),
    ],
  )
}

fn ollama() -> Guide {
  Guide(
    path: "../../../../guides/use/ollama.md",
    setup: Setup(
      cwd: "/work",
      source_path: "/work/example.eyg",
      files: [],
      env: [],
      answers: [
        Answer("localhost", "/api/version", 200, "{\"version\":\"fixture\"}"),
        Answer("localhost", "/api/tags", 200, "{\"models\":[]}"),
      ],
      hub: False,
    ),
    entries: [
      Entry("let request = {", RunnerRun, Expect(stdout: Some("status 200"))),
      // The second fence performs the Fetch and ends: its value is the
      // response, not its output, so it prints nothing.
      Entry("let request = {", RunnerRun, Expect(stdout: None)),
    ],
  )
}

fn tavily() -> Guide {
  Guide(
    path: "../../../../guides/use/tavily.md",
    setup: Setup(
      cwd: "/work",
      source_path: "/work/example.eyg",
      files: [],
      env: [#("TAVILY_API_KEY", "fixture-key")],
      answers: [Answer("api.tavily.com", "/search", 200, "{\"results\":[]}")],
      hub: False,
    ),
    entries: [
      Entry(
        "let key = match perform Env(\"TAVILY_API_KEY\") {",
        RunnerRun,
        Expect(stdout: Some("status 200")),
      ),
    ],
  )
}

fn formal_proof() -> Guide {
  Guide(
    path: "../../../../guides/internals/understanding_the_formal_proof.md",
    setup: plain_setup(),
    entries: [
      // The one complete program of the three: the monoid instance applied
      // through the dictionary record. eval prints the value: 7.
      Entry(
        "// the class monoid(a) is the record type {empty: a, append: (a, a) -> a}",
        RunnerEval,
        Expect(stdout: Some("7")),
      ),
      Recorded(
        "let monoid_int = {empty: 0, append: (a, b) -> { a }}",
        "a hole illustration: the call site names the class `monoid`, not a binding; the page states that elaboration is a separate pass and that the installed CLI has no `elaborate` command",
      ),
      Recorded(
        "let monoid_int = {empty: 0, append: (a, b) -> { a }}",
        "the same hole illustration at a second head: the class name is not a binding, so the fence is not a runnable program",
      ),
    ],
  )
}

fn dnsimple() -> Guide {
  Guide(
    path: "../../../../guides/use/dnsimple.md",
    setup: plain_setup(),
    entries: [
      Recorded(
        "let list_accounts = (_) -> {",
        "the DNSimple effect belongs to the eyg.run web-workspace runtime; it is not among the CLI's computer effects, so no CLI sandbox can perform it",
      ),
      Recorded(
        "let list_domains = (account_id) -> {",
        "the DNSimple effect belongs to the eyg.run web-workspace runtime; it is not among the CLI's computer effects, so no CLI sandbox can perform it",
      ),
    ],
  )
}

fn vimeo() -> Guide {
  Guide(path: "../../../../guides/use/vimeo.md", setup: plain_setup(), entries: [
    Recorded(
      "let get_user_videos = (_) -> {",
      "the Vimeo effect belongs to the eyg.run web-workspace runtime; it is not among the CLI's computer effects, so no CLI sandbox can perform it",
    ),
    Recorded(
      "let get_video_details = (video_id) -> {",
      "the Vimeo effect belongs to the eyg.run web-workspace runtime; it is not among the CLI's computer effects, so no CLI sandbox can perform it",
    ),
  ])
}

fn github() -> Guide {
  Guide(
    path: "../../../../guides/use/github.md",
    setup: plain_setup(),
    entries: [
      Recorded(
        "let list_repositories = (_) -> {",
        "the GitHub effect belongs to the eyg.run web-workspace runtime; it is not among the CLI's computer effects, so no CLI sandbox can perform it",
      ),
      Recorded(
        "let get_repository = ({owner, repo}) -> {",
        "the GitHub effect belongs to the eyg.run web-workspace runtime; it is not among the CLI's computer effects, so no CLI sandbox can perform it",
      ),
    ],
  )
}

fn type_system() -> Guide {
  Guide(
    path: "../../../../guides/internals/type_system.md",
    setup: plain_setup(),
    entries: [
      // The guide's one ```eyg fence, the extern-ascription example. The page's
      // claim is about inference: the declaration enters as a declared hole of
      // the ascribed type. `check` is the command that says so - it accepts the
      // ascription and prints the inferred type of the final expression. Running
      // it is a different story: the filled extern performs no observable effect,
      // so `run` answers produced-nothing; the link-time answer checking is
      // pinned by command_guide_test's RunLinked cases for extern.md.
      Entry(
        "extern http : (Unit) -> String",
        RunnerCheck,
        Expect(stdout: Some("String")),
      ),
    ],
  )
}

// ---------------------------------------------------------------------------
// Matching and running.
// ---------------------------------------------------------------------------

/// Check one guide: every ```eyg block must match exactly one table entry,
/// every entry must be consumed, and an empty guide with an empty table is a
/// broken parser, not a pass.
fn check_guide(guide: Guide) -> List(String) {
  case simplifile.read(guide.path) {
    Error(_) -> ["cannot read " <> guide.path]
    Ok(text) -> {
      let fences = eyg_fences(text)
      let fence_count = list.length(fences)
      let entry_count = list.length(guide.entries)
      case fence_count, entry_count {
        0, 0 -> [
          "no eyg fences and no entries for "
          <> guide.path
          <> ": the parser is broken",
        ]
        _, _ ->
          case fence_count == entry_count {
            False -> [
              guide.path
              <> " carries "
              <> int.to_string(fence_count)
              <> " fences, the table has "
              <> int.to_string(entry_count),
            ]
            True ->
              list.filter_map(
                list.index_map(fences, fn(fence, index) { #(index, fence) }),
                fn(pair) {
                  case check_fence(guide, pair.0, pair.1) {
                    None -> Error(Nil)
                    Some(failure) -> Ok(failure)
                  }
                },
              )
          }
      }
    }
  }
}

fn check_fence(guide: Guide, index: Int, fence: String) -> Option(String) {
  case entry_at(guide.entries, index) {
    None ->
      Some("the table has no entry at fence index " <> int.to_string(index))
    Some(entry) ->
      case first_line(fence) == entry_first_line(entry) {
        False ->
          Some(
            guide.path
            <> ": fence "
            <> int.to_string(index)
            <> " drifted from the table\n  table first line:  "
            <> entry_first_line(entry)
            <> "\n  guide first line:    "
            <> first_line(fence),
          )
        True ->
          case entry {
            Recorded(_, _) -> None
            Entry(_, runner, expect) -> run_fence(guide, fence, runner, expect)
          }
      }
  }
}

fn entry_first_line(entry: Entry) -> String {
  case entry {
    Entry(first_line: line, ..) -> line
    Recorded(first_line: line, ..) -> line
  }
}

fn entry_at(entries: List(Entry), index: Int) -> Option(Entry) {
  case entries, index {
    [], _ -> None
    [entry, ..], 0 -> Some(entry)
    [_, ..rest], n -> entry_at(rest, n - 1)
  }
}

fn run_fence(
  guide: Guide,
  fence: String,
  runner: Runner,
  expect: Expect,
) -> Option(String) {
  let command = case runner {
    RunnerRun ->
      run.execute(
        source.File(guide.setup.source_path),
        helpers.config,
        report.Text,
      )
    RunnerEval ->
      eval.execute(
        source.File(guide.setup.source_path),
        helpers.config,
        report.Text,
      )
    RunnerScript ->
      script.execute(
        source.File(guide.setup.source_path),
        [],
        helpers.config,
        report.Text,
      )
    RunnerCheck ->
      check.execute(
        source.File(guide.setup.source_path),
        helpers.config,
        report.Text,
      )
  }
  run_entry(guide, fence, command, expect)
}

/// The shared tail of the runners: mount the fence, run it in the sandbox,
/// and check the exit and the recorded stdout.
fn run_entry(
  guide: Guide,
  fence: String,
  command: system.Effect(Result(Int, String)),
  expect: Expect,
) -> Option(String) {
  let setup = guide.setup
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_cwd(setup.cwd)
    |> sandbox.with_files(setup.files)
    |> sandbox.with_files([#(setup.source_path, fence)])
    |> with_env_pairs(setup.env)
    |> sandbox.with_network(network_for(setup), [])
  let assert #(sandbox.Returned(outcome), sandbox) =
    command |> sandbox.run(sandbox)
  let #(exit, _stdout, stderr) = case outcome {
    Ok(status) -> #(status, sandbox.stdout, sandbox.stderr)
    Error(reason) -> {
      let write =
        report.write(report.words(reason), report.Text, fn(_) {
          system.Done(Nil)
        })
      let assert #(sandbox.Returned(Nil), sandbox) =
        write |> sandbox.run(sandbox)
      #(1, sandbox.stdout, sandbox.stderr)
    }
  }
  let failures = expect_failures(sandbox, exit, stderr, expect)
  case failures {
    [] -> None
    _ ->
      Some(
        guide.path
        <> ": "
        <> first_line(fence)
        <> "\n  "
        <> string.join(failures, "\n  "),
      )
  }
}

/// Every running fence is a complete program: it must exit 0 and match its
/// recorded stdout.
fn expect_failures(
  sandbox: sandbox.Sandbox(List(String)),
  exit: Int,
  stderr: List(String),
  expect: Expect,
) -> List(String) {
  let exit_failure = case exit {
    0 -> []
    _ -> [
      "the example exited "
      <> int.to_string(exit)
      <> ", expected 0\n  stderr: "
      <> string.join(stderr, "\n"),
    ]
  }
  let stdout_failure = case expect.stdout {
    Some(line) ->
      case first_line_of(output_lines(sandbox.stdout)) {
        Ok(actual) ->
          case actual == line {
            True -> []
            False -> [
              "stdout drifted\n  expected: "
              <> line
              <> "\n  actual:   "
              <> actual,
            ]
          }
        Error(Nil) -> ["the example printed nothing"]
      }
    None ->
      case sandbox.stdout {
        [] -> []
        non_empty -> [
          "stdout should be empty, carried: " <> string.join(non_empty, "\n"),
        ]
      }
  }
  list.append(exit_failure, stdout_failure)
}

fn with_env_pairs(
  sandbox: sandbox.Sandbox(a),
  pairs: List(#(String, String)),
) -> sandbox.Sandbox(a) {
  case pairs {
    [] -> sandbox
    [pair, ..rest] ->
      with_env_pairs(sandbox.with_env(sandbox, pair.0, pair.1), rest)
  }
}

/// One network function for every fence: canned answers first, routed on
/// host + path; then the hub fixture's routes when the guide names
/// `@standard`; anything else is a 404.
fn network_for(
  setup: Setup,
) -> fn(Request(BitArray), List(String)) ->
  #(Result(response.Response(BitArray), effect.FetchError), List(String)) {
  let fixture = case setup.hub {
    True -> Some(hub_fixture.standard())
    False -> None
  }
  fn(request, log) {
    case answer_for(setup.answers, request) {
      Some(answer) -> #(
        Ok(
          response.new(answer.status)
          |> response.set_body(bit_array.from_string(answer.body)),
        ),
        [request.host <> request.path, ..log],
      )
      None ->
        case fixture {
          Some(fixture) -> hub_fixture.network(fixture, request, log)
          // No fixture for this host: a hard network error, so a fence whose
          // Fetch target drifted out of the table fails loudly instead of
          // being answered by a silent 404.
          None -> #(
            Error(effect.NetworkError("no fixture for " <> request.host)),
            [request.host <> request.path, ..log],
          )
        }
    }
  }
}

fn answer_for(
  answers: List(Answer),
  request: Request(BitArray),
) -> Option(Answer) {
  case answers {
    [] -> None
    [answer, ..rest] ->
      case answer.host == request.host && answer.path == request.path {
        True -> Some(answer)
        False -> answer_for(rest, request)
      }
  }
}

// ---------------------------------------------------------------------------
// The stdout lines a fence produced.
// ---------------------------------------------------------------------------

/// The sandbox stores each write as one chunk, newest first; joining the
/// chunks with a newline is the line list both the program's own
/// `StandardOut` writes and the CLI's reports produce.
fn output_lines(chunks: List(String)) -> List(String) {
  let text = list.reverse(chunks) |> string.join("\n")
  let lines = string.split(text, "\n")
  case string.ends_with(text, "\n") {
    True -> list.take(lines, list.length(lines) - 1)
    False -> lines
  }
}

fn first_line_of(lines: List(String)) -> Result(String, Nil) {
  case lines {
    [] -> Error(Nil)
    [line, ..] -> Ok(line)
  }
}

// ---------------------------------------------------------------------------
// Guide parsing.
// ---------------------------------------------------------------------------

/// Every ```eyg block's content, in document order.
fn eyg_fences(guide: String) -> List(String) {
  do_fences(string.split(guide, "\n"), [])
}

fn do_fences(lines: List(String), acc: List(String)) -> List(String) {
  case lines {
    [] -> list.reverse(acc)
    [line, ..rest] ->
      case string.trim(line) {
        "```eyg" -> {
          let #(block, rest) = until_fence(rest, [])
          do_fences(rest, [block, ..acc])
        }
        _ -> do_fences(rest, acc)
      }
  }
}

fn until_fence(
  lines: List(String),
  acc: List(String),
) -> #(String, List(String)) {
  case lines {
    [] -> #(string.join(list.reverse(acc), "\n"), [])
    [line, ..rest] ->
      case string.trim(line) {
        "```" -> #(string.join(list.reverse(acc), "\n"), rest)
        _ -> until_fence(rest, [line, ..acc])
      }
  }
}

fn first_line(text: String) -> String {
  case list.first(string.split(text, "\n")) {
    Ok(line) -> string.trim(line)
    Error(Nil) -> ""
  }
}
