//// A custom AST front-end with author-time surface macro
//// expansion.
////
//// Pipeline: source text -> tokens -> custom AST -> macro
//// expansion (on the AST, before lowering) -> EYG-IR. The
//// shipped form is therefore plain IR, indistinguishable
//// from what the existing parser produces.
////
//// Surface subset (deliberately small):
////   let name = expr        (chains, trailing expression optional)
////   integer, "string", variable, UppercaseTag
////   (x) -> body            (single-argument lambda)
////   f(x)                   (application by juxtaposition)
////   {k: v, ...}            (record literal; {} is Empty)
//// Macro calls are ordinary applications whose head is a
//// registered macro name: `field_get("age")`.

import ast.{type Expr}
import eyg/ir/tree as ir
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string

// ---------------------------------------------------------------- lexer

type Token {
  IntTok(Int)
  StrTok(String)
  Name(String)
  Upper(String)
  LetTok
  Eq
  Arrow
  LParen
  RParen
  LBrace
  RBrace
  Colon
  Comma
  Newline
  EndOfInput
}

fn lex(source: String) -> Result(List(Token), String) {
  lex_loop(string.to_graphemes(source), [])
}

fn lex_loop(
  chars: List(String),
  acc: List(Token),
) -> Result(List(Token), String) {
  case chars {
    [] -> Ok(list.reverse([EndOfInput, ..acc]))
    [" ", ..rest] | ["\t", ..rest] | ["\r", ..rest] -> lex_loop(rest, acc)
    ["\n", ..rest] -> lex_loop(rest, [Newline, ..acc])
    ["/", "/", ..rest] -> lex_loop(skip_comment(rest), acc)
    ["(", ..rest] -> lex_loop(rest, [LParen, ..acc])
    [")", ..rest] -> lex_loop(rest, [RParen, ..acc])
    ["{", ..rest] -> lex_loop(rest, [LBrace, ..acc])
    ["}", ..rest] -> lex_loop(rest, [RBrace, ..acc])
    [":", ..rest] -> lex_loop(rest, [Colon, ..acc])
    [",", ..rest] -> lex_loop(rest, [Comma, ..acc])
    ["=", ..rest] -> lex_loop(rest, [Eq, ..acc])
    ["-", ">", ..rest] -> lex_loop(rest, [Arrow, ..acc])
    ["\"", ..rest] -> {
      use #(text, rest2) <- result.try(take_string(rest, ""))
      lex_loop(rest2, [StrTok(text), ..acc])
    }
    _ -> lex_word(chars, acc)
  }
}

fn lex_word(
  chars: List(String),
  acc: List(Token),
) -> Result(List(Token), String) {
  case chars {
    [c, ..] ->
      case is_digit(c) {
        True -> {
          let #(digits, rest2) = take_digits(chars, "")
          case int.parse(digits) {
            Ok(n) -> lex_loop(rest2, [IntTok(n), ..acc])
            Error(_) -> Error("invalid integer literal")
          }
        }
        False ->
          case is_ident_start(c) {
            True -> {
              let #(word, rest2) = take_ident(chars, "")
              case word {
                "let" -> lex_loop(rest2, [LetTok, ..acc])
                _ ->
                  case is_upper(first_char(word)) {
                    True -> lex_loop(rest2, [Upper(word), ..acc])
                    False -> lex_loop(rest2, [Name(word), ..acc])
                  }
              }
            }
            False -> Error("unexpected character")
          }
      }
    [] -> Ok(list.reverse([EndOfInput, ..acc]))
  }
}

fn first_char(word: String) -> String {
  case string.to_graphemes(word) {
    [c, ..] -> c
    [] -> ""
  }
}

fn int_digit(c: String) -> Option(Int) {
  case c {
    "0" -> Some(0)
    "1" -> Some(1)
    "2" -> Some(2)
    "3" -> Some(3)
    "4" -> Some(4)
    "5" -> Some(5)
    "6" -> Some(6)
    "7" -> Some(7)
    "8" -> Some(8)
    "9" -> Some(9)
    _ -> None
  }
}

fn is_digit(c: String) -> Bool {
  case int_digit(c) {
    Some(_) -> True
    None -> False
  }
}

fn is_ident_start(c: String) -> Bool {
  c == "_" || is_lower(c) || is_upper(c)
}

fn is_lower(c: String) -> Bool {
  case c {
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

fn is_upper(c: String) -> Bool {
  case c {
    "A"
    | "B"
    | "C"
    | "D"
    | "E"
    | "F"
    | "G"
    | "H"
    | "I"
    | "J"
    | "K"
    | "L"
    | "M"
    | "N"
    | "O"
    | "P"
    | "Q"
    | "R"
    | "S"
    | "T"
    | "U"
    | "V"
    | "W"
    | "X"
    | "Y"
    | "Z" -> True
    _ -> False
  }
}

fn skip_comment(chars: List(String)) -> List(String) {
  case chars {
    [] -> []
    ["\n", ..] -> chars
    [_, ..rest] -> skip_comment(rest)
  }
}

fn take_digits(chars: List(String), acc: String) -> #(String, List(String)) {
  case chars {
    [c, ..rest] ->
      case is_digit(c) {
        True -> take_digits(rest, string.append(acc, c))
        False -> #(acc, chars)
      }
    [] -> #(acc, chars)
  }
}

fn take_ident(chars: List(String), acc: String) -> #(String, List(String)) {
  case chars {
    [c, ..rest] ->
      case is_ident_start(c) || is_digit(c) {
        True -> take_ident(rest, string.append(acc, c))
        False -> #(acc, chars)
      }
    [] -> #(acc, chars)
  }
}

fn take_string(
  chars: List(String),
  acc: String,
) -> Result(#(String, List(String)), String) {
  case chars {
    [] -> Error("unterminated string literal")
    ["\"", ..rest] -> Ok(#(acc, rest))
    ["\\", "n", ..rest] -> take_string(rest, string.append(acc, "\n"))
    ["\\", "t", ..rest] -> take_string(rest, string.append(acc, "\t"))
    ["\\", "\\", ..rest] -> take_string(rest, string.append(acc, "\\"))
    ["\\", "\"", ..rest] -> take_string(rest, string.append(acc, "\""))
    ["\\", ..] -> Error("unknown escape in string literal")
    [c, ..rest] -> take_string(rest, string.append(acc, c))
  }
}

// ---------------------------------------------------------------- parser

pub fn parse(source: String) -> Result(Expr, String) {
  use tokens <- result.try(lex(source))
  parse_program(tokens)
}

fn parse_program(tokens: List(Token)) -> Result(Expr, String) {
  use #(lets, rest) <- result.try(collect_lets(skip_newlines(tokens), []))
  case rest {
    [EndOfInput] -> Ok(fold_lets(lets, ast.Vacant))
    _ -> {
      use #(body, tail) <- result.try(parse_expr(rest))
      case skip_newlines(tail) {
        [EndOfInput] -> Ok(fold_lets(lets, body))
        _ -> Error("unexpected trailing tokens")
      }
    }
  }
}

fn skip_newlines(tokens: List(Token)) -> List(Token) {
  case tokens {
    [Newline, ..rest] -> skip_newlines(rest)
    _ -> tokens
  }
}

fn collect_lets(
  tokens: List(Token),
  acc: List(#(String, Expr)),
) -> Result(#(List(#(String, Expr)), List(Token)), String) {
  case tokens {
    [LetTok, Name(name), Eq, ..rest] -> {
      use #(value, tail) <- result.try(parse_expr(rest))
      collect_lets(skip_newlines(tail), list.append(acc, [#(name, value)]))
    }
    _ -> Ok(#(acc, tokens))
  }
}

fn fold_lets(lets: List(#(String, Expr)), tail: Expr) -> Expr {
  list.fold(list.reverse(lets), tail, fn(acc, pair) {
    let #(name, value) = pair
    ast.Let(name, value, acc)
  })
}

fn parse_expr(tokens: List(Token)) -> Result(#(Expr, List(Token)), String) {
  use #(first, rest) <- result.try(parse_atom(tokens))
  parse_app(first, rest)
}

fn parse_app(
  expr: Expr,
  tokens: List(Token),
) -> Result(#(Expr, List(Token)), String) {
  case starts_atom(tokens) {
    True -> {
      use #(arg, tail) <- result.try(parse_atom(tokens))
      parse_app(ast.App(expr, arg), tail)
    }
    False -> Ok(#(expr, tokens))
  }
}

fn starts_atom(tokens: List(Token)) -> Bool {
  case tokens {
    [IntTok(_), ..]
    | [StrTok(_), ..]
    | [Name(_), ..]
    | [Upper(_), ..]
    | [LParen, ..]
    | [LBrace, ..] -> True
    _ -> False
  }
}

fn parse_atom(tokens: List(Token)) -> Result(#(Expr, List(Token)), String) {
  case tokens {
    [IntTok(n), ..rest] -> Ok(#(ast.Int(n), rest))
    [StrTok(s), ..rest] -> Ok(#(ast.Str(s), rest))
    [Name(x), ..rest] -> Ok(#(ast.Var(x), rest))
    [Upper(t), ..rest] -> Ok(#(ast.Tag(t), rest))
    [LParen, ..rest] -> parse_paren(rest)
    [LBrace, ..rest] -> parse_record(rest)
    _ -> Error("expected expression")
  }
}

fn parse_paren(tokens: List(Token)) -> Result(#(Expr, List(Token)), String) {
  case tokens {
    [Name(x), RParen, Arrow, ..rest] -> {
      use #(body, tail) <- result.try(parse_expr(rest))
      Ok(#(ast.Lam(x, body), tail))
    }
    _ -> {
      use #(inner, tail) <- result.try(parse_expr(tokens))
      case tail {
        [RParen, ..rest] -> Ok(#(inner, rest))
        _ -> Error("expected )")
      }
    }
  }
}

fn parse_record(tokens: List(Token)) -> Result(#(Expr, List(Token)), String) {
  case tokens {
    [RBrace, ..rest] -> Ok(#(ast.Empty, rest))
    _ -> parse_fields(tokens, [])
  }
}

fn parse_fields(
  tokens: List(Token),
  acc: List(#(String, Expr)),
) -> Result(#(Expr, List(Token)), String) {
  case tokens {
    [Name(label), Colon, ..rest] -> {
      use #(value, tail) <- result.try(parse_expr(rest))
      case tail {
        [Comma, ..rest2] ->
          parse_fields(rest2, list.append(acc, [#(label, value)]))
        [RBrace, ..rest2] ->
          Ok(#(ast.Record(list.append(acc, [#(label, value)])), rest2))
        _ -> Error("expected , or } in record literal")
      }
    }
    _ -> Error("expected field name in record literal")
  }
}

// ---------------------------------------------------------------- macros

/// A surface macro: a function from one argument AST node to a
/// replacement AST node. Macros see syntax, not types, and
/// introduce no binders in this spike (see the hygiene section
/// of the proposal for the scope-set design).
pub type Macro =
  fn(Expr) -> Result(Expr, String)

/// `field_get("age")` expands to `Select("age")`, i.e. the
/// application of the `Select` tag constructor to a string —
/// exactly the AST the surface parser builds for that text.
/// (The surface form of the transformer in
/// `examples/macros/field_macros.gmo`.)
pub fn field_get(arg: Expr) -> Result(Expr, String) {
  case arg {
    ast.Str(label) -> Ok(ast.App(ast.Tag("Select"), ast.Str(label)))
    _ -> Error("field_get needs a string literal")
  }
}

pub fn default_macros() -> List(#(String, Macro)) {
  [#("field_get", field_get)]
}

/// Expand macros over the AST, before lowering. An application
/// whose head is a bare variable naming a registered macro is
/// a macro call; everything else is expanded recursively.
pub fn expand(
  expr: Expr,
  macros: List(#(String, Macro)),
) -> Result(Expr, String) {
  case expr {
    ast.Int(_)
    | ast.Str(_)
    | ast.Var(_)
    | ast.Tag(_)
    | ast.Select(_)
    | ast.Extend(_)
    | ast.Empty
    | ast.Vacant -> Ok(expr)
    ast.Lam(x, body) -> result.map(expand(body, macros), ast.Lam(x, _))
    ast.Let(x, value, body) -> {
      use value <- result.try(expand(value, macros))
      use body <- result.try(expand(body, macros))
      Ok(ast.Let(x, value, body))
    }
    ast.Record(fields) -> {
      use expanded <- result.try(
        list.try_map(fields, fn(field) {
          use value <- result.try(expand(field.1, macros))
          Ok(#(field.0, value))
        }),
      )
      Ok(ast.Record(expanded))
    }
    ast.App(head, arg) ->
      case head {
        ast.Var(name) ->
          case list.find(macros, fn(pair) { pair.0 == name }) {
            Ok(#(_, expand_fn)) -> {
              use expanded_arg <- result.try(expand(arg, macros))
              use expanded <- result.try(expand_fn(expanded_arg))
              expand(expanded, macros)
            }
            Error(_) -> expand_app(head, arg, macros)
          }
        _ -> expand_app(head, arg, macros)
      }
  }
}

fn expand_app(
  head: Expr,
  arg: Expr,
  macros: List(#(String, Macro)),
) -> Result(Expr, String) {
  use head <- result.try(expand(head, macros))
  use arg <- result.try(expand(arg, macros))
  Ok(ast.App(head, arg))
}

// ---------------------------------------------------------------- pipeline

/// Source text -> expanded, lowered IR.
pub fn compile(source: String) -> Result(ir.Node(Nil), String) {
  use expanded_ast <- result.try(parse(source))
  use expanded <- result.try(expand(expanded_ast, default_macros()))
  Ok(ast.lower(expanded))
}
