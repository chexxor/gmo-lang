//// The local config file: a flat TOML subset, read by `config.load` under
//// the environment and above the built-in defaults.
////
//// There is no TOML parser in this tree and adding a dependency is an
//// operator decision, so this module parses exactly the shape the CLI
//// writes: one `key = "value"` per line, `#` comments, blank lines.
//// Anything else - sections, tables, duplicate keys, unterminated
//// quotes - is a named error, never a silent skip. A missing file is
//// not an error: it is the empty config, and the defaults apply.
////
//// Only safe keys may be persisted: `origin` and `origins`. Trust
//// decisions (`fingerprint`, `key`, `directory`, `force`, tokens) are
//// refused here on purpose - saving them would pin a stranger without
//// the first-contact ceremony.

import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import loam/os
import loam/system

pub type Values =
  Dict(String, String)

pub const origin_key: String = "origin"

pub const origins_key: String = "origins"

pub fn safe_keys() -> List(String) {
  [origin_key, origins_key]
}

pub fn is_safe_key(key: String) -> Bool {
  case key {
    "origin" | "origins" -> True
    _ -> False
  }
}

/// Why a key may not be persisted, naming the trust decision it would
/// bypass. Used by `eyg config set` and by the parser's own gate.
pub fn refuse_key(key: String) -> String {
  "refusing to save `"
  <> key
  <> "` in the config file: "
  <> "trust and security values (fingerprint, key, directory, force, token) "
  <> "are given on the command line, never persisted, so a stranger is never "
  <> "pinned by a file the user forgot they wrote. Persistable keys: "
  <> string.join(safe_keys(), ", ")
}

/// Parse the TOML subset. `source` names the file in errors.
pub fn parse(source: String, text: String) -> Result(Values, String) {
  text
  |> string.split("\n")
  |> list.index_map(fn(line, index) { #(index + 1, line) })
  |> list.try_fold(dict.new(), fn(values, pair) {
    parse_line(source, values, pair.0, pair.1)
  })
}

fn parse_line(
  source: String,
  values: Values,
  line_no: Int,
  raw: String,
) -> Result(Values, String) {
  let line = raw |> strip_comment |> string.trim
  case line {
    "" -> Ok(values)
    "[" <> _ ->
      Error(
        source
        <> ":"
        <> int_to_string(line_no)
        <> ": sections are not supported in the config file; use flat "
        <> "`key = \"value\"` lines",
      )
    _ ->
      case split_key_value(line) {
        None ->
          Error(
            source
            <> ":"
            <> int_to_string(line_no)
            <> ": expected `key = \"value\"`, got `"
            <> line
            <> "`",
          )
        Some(#(key, raw_value)) ->
          case valid_key(key) {
            False ->
              Error(
                source
                <> ":"
                <> int_to_string(line_no)
                <> ": invalid key `"
                <> key
                <> "`; keys are lowercase letters, digits and `_`",
              )
            True ->
              case dict.has_key(values, key) {
                True ->
                  Error(
                    source
                    <> ":"
                    <> int_to_string(line_no)
                    <> ": duplicate key `"
                    <> key
                    <> "`",
                  )
                False ->
                  case parse_value(source, line_no, raw_value) {
                    Error(reason) -> Error(reason)
                    Ok(value) -> Ok(dict.insert(values, key, value))
                  }
              }
          }
      }
  }
}

fn int_to_string(n: Int) -> String {
  int.to_string(n)
}

fn split_key_value(line: String) -> Option(#(String, String)) {
  case string.split_once(line, "=") {
    Ok(#(key, value)) -> Some(#(string.trim(key), string.trim(value)))
    Error(_) -> None
  }
}

fn valid_key(key: String) -> Bool {
  key != ""
  && string.to_graphemes(key)
  |> list.all(fn(grapheme) {
    grapheme == "_"
    || string.contains("abcdefghijklmnopqrstuvwxyz0123456789", grapheme)
  })
}

fn parse_value(
  source: String,
  line_no: Int,
  raw: String,
) -> Result(String, String) {
  case raw {
    "\"" <> rest ->
      case string.ends_with(rest, "\"") && rest != "" {
        True -> Ok(unescape(string.slice(rest, 0, string.length(rest) - 1)))
        False ->
          Error(
            source
            <> ":"
            <> int_to_string(line_no)
            <> ": unterminated quoted value",
          )
      }
    "'" <> rest ->
      case string.ends_with(rest, "'") && rest != "" {
        True -> Ok(string.slice(rest, 0, string.length(rest) - 1))
        False ->
          Error(
            source
            <> ":"
            <> int_to_string(line_no)
            <> ": unterminated single-quoted value",
          )
      }
    "" ->
      Error(
        source <> ":" <> int_to_string(line_no) <> ": missing value after `=`",
      )
    bare ->
      case string.contains(bare, " ") {
        True ->
          Error(
            source
            <> ":"
            <> int_to_string(line_no)
            <> ": unquoted values may not contain spaces; quote the value",
          )
        False -> Ok(bare)
      }
  }
}

fn unescape(text: String) -> String {
  // Only the escapes this module writes: \" and \\.
  text
  |> string.replace("\\\"", "\"")
  |> string.replace("\\\\", "\\")
}

fn escape(text: String) -> String {
  text
  |> string.replace("\\", "\\\\")
  |> string.replace("\"", "\\\"")
}

fn strip_comment(line: String) -> String {
  // Comments start at a `#` outside quotes. The subset has no `#` in
  // bare values that matters, and quoted values are handled by scanning
  // quote state so a `#` inside quotes survives.
  let graphemes = string.to_graphemes(line)
  let #(kept, _, _, _) =
    list.fold(graphemes, #([], False, False, False), fn(acc, grapheme) {
      let #(kept, in_double, in_single, in_comment) = acc
      case in_comment, in_double, in_single {
        True, _, _ -> #(kept, False, False, True)
        _, True, _ -> #([grapheme, ..kept], grapheme != "\"", False, False)
        _, _, True -> #([grapheme, ..kept], False, grapheme != "'", False)
        _, _, _ ->
          case grapheme {
            "#" -> #(kept, False, False, True)
            "\"" -> #([grapheme, ..kept], True, False, False)
            "'" -> #([grapheme, ..kept], False, True, False)
            _ -> #([grapheme, ..kept], False, False, False)
          }
      }
    })
  string.concat(list.reverse(kept))
}

/// Render values as the file on disk, keys sorted, one per line.
pub fn serialize(values: Values) -> String {
  dict.to_list(values)
  |> list.sort(fn(a, b) { string.compare(a.0, b.0) })
  |> list.map(fn(pair) { pair.0 <> " = \"" <> escape(pair.1) <> "\"" })
  |> string.join("\n")
  |> fn(text) {
    case text {
      "" -> ""
      _ -> text <> "\n"
    }
  }
}

/// Insert or replace a persistable key, refusing unsafe keys.
pub fn set(
  values: Values,
  key: String,
  value: String,
) -> Result(Values, String) {
  case is_safe_key(key) {
    True -> Ok(dict.insert(values, key, value))
    False -> Error(refuse_key(key))
  }
}

pub fn unset(values: Values, key: String) -> Values {
  dict.delete(values, key)
}

pub fn lookup(values: Values, key: String) -> Option(String) {
  dict.get(values, key) |> option.from_result
}

/// Where the config file lives: `$EYG_CONFIG` when set (and non-empty),
/// else `<config_dir>/eyg/config.toml`.
pub fn path() -> system.Effect(Result(String, String)) {
  use dirs <- system.then(os.directories())
  use dirs <- system.try(
    dirs
    |> result.map_error(fn(_) { "the platform directories could not be read" }),
  )
  use configured <- system.then(system.env("EYG_CONFIG"))
  case configured {
    Some(text) if text != "" -> system.Done(Ok(text))
    _ -> system.Done(Ok(dirs.config_dir <> "/eyg/config.toml"))
  }
}

/// Load the file's values. Missing file: empty values. Present but
/// malformed: an error naming the path and line - never a fallback.
pub fn load() -> system.Effect(Result(Values, String)) {
  use path <- system.then(path())
  use path <- system.try(path)
  use text <- system.then(system.read_file(path))
  case text {
    Ok(contents) -> parse(path, contents) |> system.Done
    Error(reason) ->
      case string.contains(reason, "no such file") {
        True -> system.Done(Ok(dict.new()))
        False -> system.Done(Error(reason))
      }
  }
}

/// Write values back, creating the parent directory first. The caller
/// has already validated every key through `set`/`unset`.
pub fn save(values: Values) -> system.Effect(Result(Nil, String)) {
  use path <- system.then(path())
  use path <- system.try(path)
  use created <- system.then(system.create_directory(parent_dir(path)))
  use Nil <- system.try(created)
  use written <- system.then(system.write_file(path, serialize(values)))
  case written {
    Ok(Nil) -> system.Done(Ok(Nil))
    Error(reason) -> system.Done(Error(reason))
  }
}

fn parent_dir(path: String) -> String {
  // Everything before the last `/`; a bare file name has no parent.
  case string.split(path, "/") |> list.reverse {
    [_, ..rest] ->
      case rest {
        [] -> "."
        _ -> string.join(list.reverse(rest), "/")
      }
    [] -> "."
  }
}
