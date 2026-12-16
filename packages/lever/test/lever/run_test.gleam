import gleeunit/should
import lever/run

/// LR-L2 tests: the evaluation failure names the failing construct, in the
/// vocabulary the CLI's reports use (`simple_debug.describe`). Before LR-L2
/// every failure read "evaluation failed" and the corpus sweep could not tell
/// one failure from another. The programs are hermetic string constants
/// mirroring the corpus (the trunk convention).
pub fn undefined_variable_names_the_construct_test() {
  let assert Error(run.EvalFailure(message)) = run.evaluate("foo")
  message |> should.equal("variable undefined: foo")
}

pub fn missing_field_names_the_field_test() {
  let program = "let record = {name: \"a\"}\nlet value = record.naem\nvalue"
  let assert Error(run.EvalFailure(message)) = run.evaluate(program)
  message |> should.equal("record {name: \"a\"} has no field: naem")
}

pub fn vacant_names_the_todo_test() {
  let program =
    "let unfinished = (x) -> { todo }\nlet value = unfinished(1)\nvalue"
  let assert Error(run.EvalFailure(message)) = run.evaluate(program)
  message |> should.equal("tried to run a todo")
}
