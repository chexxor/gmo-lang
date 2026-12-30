import eyg/interpreter/expression
import eyg/interpreter/simple_debug
import flux/pipeline
import gleeunit

pub fn main() {
  gleeunit.main()
}

/// Compile a flux source and run it through `eyg_interpreter`,
/// returning the printed value exactly as the EYG CLI prints it.
/// This is the round-trip proof: flux output is ordinary IR, not
/// flux-only bytecode.
fn run(source: String) -> String {
  case pipeline.compile(source) {
    Ok(node) ->
      case expression.execute(node, []) {
        Ok(value) -> simple_debug.inspect(value)
        Error(#(reason, _, _, _)) ->
          panic as { "runtime error: " <> simple_debug.describe(reason) }
      }
    Error(_e) -> panic as "compile error"
  }
}

pub fn arithmetic_round_trip_test() {
  assert run("!int_add(40, 2)") == "42"
}

pub fn record_round_trip_test() {
  assert run("{w: 3, h: 4}.h") == "4"
}

pub fn record_update_round_trip_test() {
  assert run("{w: 1, ..{w: 2, h: 9}}.w") == "1"
}

pub fn match_round_trip_test() {
  assert run("match Some(41) { Some(x) -> { !int_add(x, 1) } | None -> { 0 } }")
    == "42"
}

pub fn match_first_matching_case_wins_test() {
  // Cases keep source order: the first matching case wins, even
  // when a later case would also match.
  assert run("match Some(41) { Some(x) -> { x } | Some(y) -> { 0 } }") == "41"
  assert run("match Some(41) { None -> { 0 } | Some(x) -> { x } }") == "41"
}

pub fn handle_resume_test() {
  // Handler maps the performed value 41 -> 42 and resumes; the
  // body then adds 1: 43.
  assert run(
      "eff Echo { def ask(x: Int): Int } handle (let v = perform Echo.ask(41); !int_add(v, 1)) with { Echo.ask(x, k) -> { k(!int_add(x, 1)) } }",
    )
    == "43"
}

pub fn handle_never_resumes_test() {
  // Handler returns its own value without resuming.
  assert run(
      "eff Echo { def ask(x: Int): Int } handle perform Echo.ask(41) with { Echo.ask(x, k) -> { !int_add(x, 100) } }",
    )
    == "141"
}

pub fn handle_multi_arg_packs_record_test() {
  // Two perform args arrive packed as {_0, _1}; the handler sums them.
  assert run(
      "eff Pair { def both(a: Int, b: Int): Int } handle perform Pair.both(20, 22) with { Pair.both(args, k) -> { !int_add(args._0, args._1) } }",
    )
    == "42"
}

pub fn if_round_trip_test() {
  assert run("if true then 1 else 2") == "1"
}

pub fn arrow_function_round_trip_test() {
  assert run("let f = (x, y) -> { !int_add(x, y) }; f(40, 2)") == "42"
}

pub fn let_def_round_trip_test() {
  assert run("let inc = (x: Int): Int -> { !int_add(x, 1) }; inc(41)") == "42"
}

pub fn let_def_without_return_type_round_trip_test() {
  assert run("let inc = (x: Int) -> { !int_add(x, 1) }; inc(41)") == "42"
}

pub fn infix_operator_round_trip_test() {
  assert run("let infix 5 plus = int_add 40 plus 2") == "42"
}

pub fn infix_precedence_round_trip_test() {
  // `plus` binds looser than `times`, so 2 plus 3 times 4 = 14.
  assert run(
      "let infix 5 plus = int_add let infix 6 times = int_multiply 2 plus 3 times 4",
    )
    == "14"
}

pub fn zero_arg_let_def_round_trip_test() {
  assert run("let answer = (_): Int -> { 42 }; answer") == "42"
}
