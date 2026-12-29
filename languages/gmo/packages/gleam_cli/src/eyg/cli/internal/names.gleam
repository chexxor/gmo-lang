//// The surface name rule: a name the `@` grammar can spell.
////
//// The lexer (languages/gmo/packages/gleam_parser/src/eyg/parser/lexer.gleam) lexes a
//// name as `[a-z_][a-z0-9_]*`: a digit or an uppercase letter cannot start
//// one, and a hyphen, dot or slash cannot appear anywhere in it. The record
//// tier's own rules (loam/ns.gleam `name_problem`) are path safety only, so
//// a name like `my-pkg` signs and places, yet no program can ever reference
//// it (UAT findings F12/F30). These ceremonies refuse at the source what the
//// language cannot spell, so the refusal lands on the publisher's machine
//// rather than a consumer's.
////
//// The guide says a name "starts with a lowercase letter"; the lexer also
//// accepts a leading underscore (`@_pkg` parses). This check follows the
//// lexer - the ground truth for what a program can write.

import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string

/// `None` when `name` is one a program can reference, `Some(reason)` when it
/// is not - the reason says why, and what the rule is.
pub fn surface_problem(name: String) -> Option(String) {
  case name {
    "" -> Some("a packet name cannot be empty")
    _ ->
      case string.to_graphemes(name) {
        [first, ..rest] ->
          case is_lower(first) || first == "_", list.all(rest, spellable_char) {
            True, True -> None
            _, _ -> Some(not_spellable(name))
          }
        [] -> None
        // unreachable: the empty case is above
      }
  }
}

fn spellable_char(char: String) -> Bool {
  is_lower(char) || is_digit(char) || char == "_"
}

fn is_lower(char: String) -> Bool {
  case char {
    "a"
    | "b"
    | "c"
    | "d"
    | "e"
    | "f"
    | "g"
    | "h"
    | "i"
    | "j"
    | "k"
    | "l"
    | "m"
    | "n"
    | "o"
    | "p"
    | "q"
    | "r"
    | "s"
    | "t"
    | "u"
    | "v"
    | "w"
    | "x"
    | "y"
    | "z" -> True
    _ -> False
  }
}

fn is_digit(char: String) -> Bool {
  case char {
    "0" | "1" | "2" | "3" | "4" | "5" | "6" | "7" | "8" | "9" -> True
    _ -> False
  }
}

fn not_spellable(name: String) -> String {
  "the name `"
  <> name
  <> "` is not a name the language can spell: a packet name starts with a lowercase letter or underscore and continues with lowercase letters, digits or underscores - so `@"
  <> name
  <> "` could never be written"
}
