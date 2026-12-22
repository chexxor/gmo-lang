import eyg/cli/config_cmd
import gleam/string
import loam/sandbox
import loam/sandbox/fs

fn home_sandbox() {
  sandbox.sandbox() |> sandbox.with_env("HOME", "/home/test")
}

pub fn set_then_get_round_trips_through_the_file_test() {
  let #(outcome, landed) =
    sandbox.run(
      config_cmd.execute(config_cmd.Set(
        key: "origin",
        value: "https://hub.test",
      )),
      home_sandbox(),
    )
  assert outcome == sandbox.Returned(Ok(0))
  let assert Ok("origin = \"https://hub.test\"\n") =
    fs.read(landed.file_system, "/home/test/.config/eyg/config.toml")
  let #(outcome, landed) =
    sandbox.run(config_cmd.execute(config_cmd.Get(key: "origin")), landed)
  assert outcome == sandbox.Returned(Ok(0))
  assert landed.stdout == ["https://hub.test"]
}

pub fn set_refuses_trust_keys_test() {
  let #(outcome, _) =
    sandbox.run(
      config_cmd.execute(config_cmd.Set(key: "fingerprint", value: "abc")),
      home_sandbox(),
    )
  case outcome {
    sandbox.Returned(Error(reason)) -> {
      assert string.contains(reason, "refusing to save `fingerprint`")
    }
    _ -> panic as "a trust value must never be persisted by `eyg config set`"
  }
}

pub fn set_rejects_a_value_that_is_not_an_origin_test() {
  let #(outcome, _) =
    sandbox.run(
      config_cmd.execute(config_cmd.Set(key: "origin", value: "not an origin")),
      home_sandbox(),
    )
  case outcome {
    sandbox.Returned(Error(reason)) -> {
      assert string.contains(reason, "is not an origin")
    }
    _ -> panic as "an invalid origin must not be saved"
  }
}

pub fn get_of_an_unset_key_names_the_save_command_test() {
  let #(outcome, _) =
    sandbox.run(
      config_cmd.execute(config_cmd.Get(key: "origins")),
      home_sandbox(),
    )
  case outcome {
    sandbox.Returned(Error(reason)) -> {
      assert string.contains(reason, "eyg config set origins <value>")
    }
    _ -> panic as "an unset key should name the command that saves it"
  }
}

pub fn unset_removes_the_saved_value_test() {
  let #(_, landed) =
    sandbox.run(
      config_cmd.execute(config_cmd.Set(
        key: "origins",
        value: "https://one.test",
      )),
      home_sandbox(),
    )
  let #(outcome, landed) =
    sandbox.run(config_cmd.execute(config_cmd.Unset(key: "origins")), landed)
  assert outcome == sandbox.Returned(Ok(0))
  let assert Ok(contents) =
    fs.read(landed.file_system, "/home/test/.config/eyg/config.toml")
  assert contents == ""
}

pub fn list_prints_sorted_pairs_test() {
  let #(_, landed) =
    sandbox.run(
      config_cmd.execute(config_cmd.Set(
        key: "origins",
        value: "https://one.test",
      )),
      home_sandbox(),
    )
  let #(_, landed) =
    sandbox.run(
      config_cmd.execute(config_cmd.Set(
        key: "origin",
        value: "https://hub.test",
      )),
      landed,
    )
  let #(outcome, landed) =
    sandbox.run(config_cmd.execute(config_cmd.List), landed)
  assert outcome == sandbox.Returned(Ok(0))
  assert landed.stdout
    == ["origin = \"https://hub.test\"\norigins = \"https://one.test\""]
}
