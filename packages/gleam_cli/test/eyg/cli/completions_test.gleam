import eyg/cli/args
import eyg/cli/completions
import eyg/cli/report
import gleam/option.{None, Some}
import gleam/string

pub fn completions_script_defaults_to_bash_test() {
  let assert Ok(script) = completions.execute(None)
  assert string.contains(script, "complete -F _eyg_complete eyg")
  assert string.contains(script, "eyg __complete")
}

pub fn completions_script_for_each_shell_test() {
  let assert Ok(zsh) = completions.execute(Some("zsh"))
  assert string.starts_with(zsh, "#compdef eyg")
  assert string.contains(zsh, "compadd")
  let assert Ok(fish) = completions.execute(Some("fish"))
  assert string.contains(fish, "complete -c eyg")
  let assert Ok(pwsh) = completions.execute(Some("pwsh"))
  assert string.contains(pwsh, "Register-ArgumentCompleter")
}

pub fn shell_inferred_from_env_test() {
  let assert Ok(script) = completions.execute_for_env(None, Some("/bin/zsh"))
  assert string.starts_with(script, "#compdef eyg")
  let assert Ok(fish) =
    completions.execute_for_env(None, Some("/usr/local/bin/fish"))
  assert string.contains(fish, "complete -c eyg")
  let assert Ok(pwsh) =
    completions.execute_for_env(None, Some("powershell.exe"))
  assert string.contains(pwsh, "Register-ArgumentCompleter")
  // Unset or unrecognised $SHELL falls back to the bash default.
  let assert Ok(bash) = completions.execute_for_env(None, None)
  assert string.contains(bash, "complete -F _eyg_complete eyg")
  let assert Ok(bash) = completions.execute_for_env(None, Some("/bin/sh"))
  assert string.contains(bash, "complete -F _eyg_complete eyg")
  // A named shell always wins over $SHELL.
  let assert Ok(zsh) =
    completions.execute_for_env(Some("zsh"), Some("/bin/bash"))
  assert string.starts_with(zsh, "#compdef eyg")
}

pub fn completions_script_unknown_shell_is_refused_test() {
  let assert Error(message) = completions.execute(Some("elvish"))
  assert string.contains(message, "unknown shell 'elvish'")
}

pub fn completions_parse_test() {
  assert args.parse(["completions", "script"])
    == #(args.Completions(None), report.Text, False)
  assert args.parse(["completions", "script", "zsh"])
    == #(args.Completions(Some("zsh")), report.Text, False)
  assert args.parse(["__complete", "run", "--"])
    == #(args.Complete(["run", "--"]), report.Text, False)
}

pub fn candidates_complete_top_level_commands_test() {
  assert completions.candidates(["ev"]) == ["eval"]
  assert completions.candidates([""]) |> list_contains("run")
  assert completions.candidates([""]) |> list_contains("completions")
}

pub fn candidates_complete_subcommands_test() {
  assert completions.candidates(["packet", "i"]) == ["init"]
  assert completions.candidates(["signatory", "l"]) == ["list"]
}

pub fn candidates_complete_flags_only_on_dash_test() {
  assert completions.candidates(["run", "--p"]) == ["--policy"]
  assert completions.candidates(["run", ""]) == []
  assert completions.candidates(["run", "-"])
    == ["--stdin", "--code", "--policy", "-c", "--answer"]
}

fn list_contains(list: List(String), wanted: String) -> Bool {
  string.contains(string.join(list, " "), wanted)
}
