import eyg/cli/internal/config
import gleam/string
import loam/os
import loam/sandbox
import ogre/origin

pub fn default_config_test() {
  let sandbox = sandbox.sandbox() |> sandbox.with_env("HOME", "/home/test")
  let assert #(sandbox.Returned(Ok(config)), _) =
    sandbox.run(config.load(), sandbox)
  assert config.client.origin == origin.https("eyg.run")
  assert config.dirs
    == os.Directories(
      "/home/test/.config",
      "/home/test/.cache",
      "/home/test/.local/share",
    )
}

pub fn configured_origin_is_loaded_from_env_test() {
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_env("HOME", "/home/test")
    |> sandbox.with_env("EYG_ORIGIN", "https://eyg.test")
  let assert #(sandbox.Returned(Ok(config)), _) =
    sandbox.run(config.load(), sandbox)
  assert config.client.origin == origin.https("eyg.test")
  assert config.client.mirrors == []
}

// The origin list: EYG_ORIGINS is user-supplied and user-ordered, and an
// entry that is not an origin is a failure, not a silent drop.

pub fn configured_mirrors_are_loaded_from_env_test() {
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_env("HOME", "/home/test")
    |> sandbox.with_env("EYG_ORIGIN", "https://eyg.test")
    |> sandbox.with_env(
      "EYG_ORIGINS",
      "https://mirror.one.test;https://mirror.two.test",
    )
  let assert #(sandbox.Returned(Ok(config)), _) =
    sandbox.run(config.load(), sandbox)
  assert config.client.origin == origin.https("eyg.test")
  assert config.client.mirrors
    == [origin.https("mirror.one.test"), origin.https("mirror.two.test")]
}

pub fn an_origin_that_is_not_an_origin_is_a_failure_test() {
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_env("HOME", "/home/test")
    |> sandbox.with_env("EYG_ORIGIN", "not a url")
  let assert #(sandbox.Returned(result), _) =
    sandbox.run(config.load(), sandbox)
  case result {
    Error(reason) -> {
      assert string.contains(reason, "not an origin")
    }
    Ok(_) -> panic as "a typo in EYG_ORIGIN must not silently mean the default"
  }
}

pub fn a_mirror_that_is_not_an_origin_is_a_failure_test() {
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_env("HOME", "/home/test")
    |> sandbox.with_env("EYG_ORIGINS", "https://good.test;bad entry")
  let assert #(sandbox.Returned(result), _) =
    sandbox.run(config.load(), sandbox)
  case result {
    Error(reason) -> {
      assert string.contains(reason, "bad entry")
    }
    Ok(_) -> panic as "a typo in EYG_ORIGINS must not be dropped silently"
  }
}

pub fn an_empty_origin_list_is_no_mirrors_test() {
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_env("HOME", "/home/test")
    |> sandbox.with_env("EYG_ORIGINS", "")
  let assert #(sandbox.Returned(Ok(config)), _) =
    sandbox.run(config.load(), sandbox)
  assert config.client.mirrors == []
}
