import eyg/cli/internal/config
import eyg/cli/internal/file_config
import gleam/dict
import gleam/option.{None, Some}
import gleam/string
import loam/sandbox
import ogre/origin

pub fn parses_flat_quoted_pairs_test() {
  let assert Ok(values) =
    file_config.parse(
      "config.toml",
      "# comment\norigin = \"https://hub.test\"\norigins = 'https://mirror.test'\n",
    )
  assert file_config.lookup(values, "origin") == Some("https://hub.test")
  assert file_config.lookup(values, "origins") == Some("https://mirror.test")
}

pub fn hash_in_quoted_value_is_preserved_test() {
  let assert Ok(values) =
    file_config.parse("config.toml", "origin = \"https://hub.test#frag\"\n")
  assert file_config.lookup(values, "origin") == Some("https://hub.test#frag")
}

pub fn bare_value_stops_at_comment_test() {
  let assert Ok(values) =
    file_config.parse("config.toml", "origin = https://hub.test # the hub\n")
  assert file_config.lookup(values, "origin") == Some("https://hub.test")
}

pub fn duplicate_key_is_an_error_test() {
  let assert Error(reason) =
    file_config.parse("config.toml", "origin = \"a\"\norigin = \"b\"\n")
  assert string.contains(reason, "duplicate key `origin`")
}

pub fn section_is_an_error_test() {
  let assert Error(reason) =
    file_config.parse("config.toml", "[hub]\norigin = \"a\"\n")
  assert string.contains(reason, "sections are not supported")
}

pub fn unterminated_quote_is_an_error_test() {
  let assert Error(reason) =
    file_config.parse("config.toml", "origin = \"https://hub.test\n")
  assert string.contains(reason, "unterminated quoted value")
}

pub fn serialize_round_trips_through_parse_test() {
  let values =
    dict.from_list([
      #("origins", "https://mirror.test"),
      #("origin", "https://hub.test"),
    ])
  let assert Ok(parsed) =
    file_config.parse("config.toml", file_config.serialize(values))
  assert parsed == values
}

pub fn set_refuses_trust_keys_test() {
  let assert Error(reason) = file_config.set(dict.new(), "fingerprint", "abc")
  assert string.contains(reason, "refusing to save `fingerprint`")
  let assert Error(reason) = file_config.set(dict.new(), "token", "secret")
  assert string.contains(reason, "refusing to save `token`")
}

pub fn set_and_unset_safe_keys_test() {
  let assert Ok(values) =
    file_config.set(dict.new(), "origin", "https://hub.test")
  assert file_config.lookup(values, "origin") == Some("https://hub.test")
  assert file_config.lookup(file_config.unset(values, "origin"), "origin")
    == None
}

pub fn config_load_uses_file_when_env_is_unset_test() {
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_env("HOME", "/home/test")
    |> sandbox.with_file(
      "/home/test/.config/eyg/config.toml",
      "origin = \"https://file.test\"\n",
    )
  let assert #(sandbox.Returned(Ok(config)), _) =
    sandbox.run(config.load(), sandbox)
  assert config.client.origin == origin.https("file.test")
}

pub fn env_wins_over_config_file_test() {
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_env("HOME", "/home/test")
    |> sandbox.with_env("EYG_ORIGIN", "https://env.test")
    |> sandbox.with_file(
      "/home/test/.config/eyg/config.toml",
      "origin = \"https://file.test\"\n",
    )
  let assert #(sandbox.Returned(Ok(config)), _) =
    sandbox.run(config.load(), sandbox)
  assert config.client.origin == origin.https("env.test")
}

pub fn eyg_config_env_selects_the_file_test() {
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_env("HOME", "/home/test")
    |> sandbox.with_env("EYG_CONFIG", "/custom/eyg.toml")
    |> sandbox.with_file(
      "/custom/eyg.toml",
      "origin = \"https://custom.test\"\n",
    )
  let assert #(sandbox.Returned(Ok(config)), _) =
    sandbox.run(config.load(), sandbox)
  assert config.client.origin == origin.https("custom.test")
}

pub fn missing_config_file_keeps_the_default_test() {
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_env("HOME", "/home/test")
  let assert #(sandbox.Returned(Ok(config)), _) =
    sandbox.run(config.load(), sandbox)
  assert config.client.origin == origin.https("eyg.run")
}

pub fn malformed_config_file_is_an_error_test() {
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_env("HOME", "/home/test")
    |> sandbox.with_file(
      "/home/test/.config/eyg/config.toml",
      "origin = \"https://hub.test\n",
    )
  let assert #(sandbox.Returned(Error(reason)), _) =
    sandbox.run(config.load(), sandbox)
  assert string.contains(reason, "unterminated quoted value")
}

pub fn origins_from_file_split_on_semicolons_test() {
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_env("HOME", "/home/test")
    |> sandbox.with_file(
      "/home/test/.config/eyg/config.toml",
      "origins = \"https://one.test;https://two.test\"\n",
    )
  let assert #(sandbox.Returned(Ok(config)), _) =
    sandbox.run(config.load(), sandbox)
  assert config.client.mirrors
    == [origin.https("one.test"), origin.https("two.test")]
}

pub fn invalid_origin_in_file_is_an_error_test() {
  let sandbox =
    sandbox.sandbox()
    |> sandbox.with_env("HOME", "/home/test")
    |> sandbox.with_file(
      "/home/test/.config/eyg/config.toml",
      "origin = \"not an origin\"\n",
    )
  let assert #(sandbox.Returned(Error(reason)), _) =
    sandbox.run(config.load(), sandbox)
  assert string.contains(reason, "is not an origin")
}
