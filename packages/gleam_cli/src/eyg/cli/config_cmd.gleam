//// `eyg config`: read and write the local config file, git-config-style.
////
//// Persisted keys are only the safe ones (`origin`, `origins`).
//// Trust and security values are refused by `file_config.set` - the
//// error names the refusal and the command-line form to use instead.
//// Values are validated as origins before saving, so a typo is caught
//// at `set` time rather than on the next command's load.

import eyg/cli/internal/file_config
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import loam/system
import ogre/origin

pub const usage =
  "usage: eyg config get <key> | eyg config set <key> <value> | eyg config unset <key> | eyg config list"

pub type Request {
  Get(key: String)
  Set(key: String, value: String)
  Unset(key: String)
  List
}

pub fn execute(request: Request) -> system.Effect(Result(Int, String)) {
  case request {
    Get(key) -> get(key)
    Set(key, value) -> set(key, value)
    Unset(key) -> unset(key)
    List -> list_all()
  }
}

fn get(key: String) -> system.Effect(Result(Int, String)) {
  use values <- system.then(file_config.load())
  use values <- system.try(values)
  case file_config.lookup(values, key) {
    Some(value) -> system.stdout(value) |> system.map(fn(_) { Ok(0) })
    None ->
      system.Done(Error(
        "`"
        <> key
        <> "` is not set in the config file; save one with `eyg config set "
        <> key
        <> " <value>` (persistable keys: "
        <> string.join(file_config.safe_keys(), ", ")
        <> ")",
      ))
  }
}

fn set(key: String, value: String) -> system.Effect(Result(Int, String)) {
  use validated <- system.try(validate(key, value))
  use values <- system.then(file_config.load())
  use values <- system.try(values)
  use updated <- system.try(file_config.set(values, key, validated))
  use saved <- system.then(file_config.save(updated))
  use Nil <- system.try(saved)
  system.Done(Ok(0))
}

fn unset(key: String) -> system.Effect(Result(Int, String)) {
  use values <- system.then(file_config.load())
  use values <- system.try(values)
  case file_config.is_safe_key(key) {
    False -> system.Done(Error(file_config.refuse_key(key)))
    True -> {
      use saved <- system.then(file_config.save(file_config.unset(values, key)))
      use Nil <- system.try(saved)
      system.Done(Ok(0))
    }
  }
}

fn list_all() -> system.Effect(Result(Int, String)) {
  use values <- system.then(file_config.load())
  use values <- system.try(values)
  case dict.to_list(values) {
    [] -> system.Done(Ok(0))
    pairs ->
      pairs
      |> list.sort(fn(a, b) { string.compare(a.0, b.0) })
      |> list.map(fn(pair) { pair.0 <> " = \"" <> pair.1 <> "\"" })
      |> string.join("\n")
      |> system.stdout
      |> system.map(fn(_) { Ok(0) })
  }
}

/// Validate before saving: safe key, and origins must parse as origins
/// (`origins` is a semicolon-separated list, like `EYG_ORIGINS`).
fn validate(key: String, value: String) -> Result(String, String) {
  case file_config.is_safe_key(key) {
    False -> Error(file_config.refuse_key(key))
    True ->
      case key {
        "origins" ->
          case
            list.try_map(string.split(value, ";"), fn(entry) {
              case origin.from_string(entry) {
                Ok(_) -> Ok(entry)
                Error(_) ->
                  Error("origins entry '" <> entry <> "' is not an origin")
              }
            })
          {
            Ok(_) -> Ok(value)
            Error(reason) -> Error(reason)
          }
        _ ->
          case origin.from_string(value) {
            Ok(_) -> Ok(value)
            Error(_) ->
              Error(
                "`eyg config set "
                <> key
                <> "`: '"
                <> value
                <> "' is not an origin",
              )
          }
      }
  }
}
