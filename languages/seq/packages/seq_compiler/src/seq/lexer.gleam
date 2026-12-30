import gleam/bit_array
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import seq/ast

/// Lexer for `seq`. Produces tokens with byte spans so every later
/// diagnostic can point at source text. No parser state lives here.
///
/// Scanning works on bounded native slices of the source bit array:
/// taking "the rest of the file" per token is O(n^2) copies, and
/// recursing per byte over it overflows small stacks (QuickJS
/// guests). Byte-at-a-time helpers below are tail-recursive.
pub type Token {
  /// Identifier or keyword, as written.
  Ident(value: String, span: ast.Span)
  IntLit(value: Int, span: ast.Span)
  StrLit(value: String, span: ast.Span)
  Sym(value: String, span: ast.Span)
  Eof(span: ast.Span)
}

pub type LexError {
  LexError(message: String, span: ast.Span)
}

const keywords = [
  "fn", "let", "linear", "if", "then", "else", "case", "data", "codata", "macro",
  "match", "infixl", "infixr", "infix", "with", "do", "true", "false", "unit",
  "foreign", "host", "extern",
]

pub fn is_keyword(text: String) -> Bool {
  list.contains(keywords, text)
}

pub fn tokenize(source: String) -> Result(List(Token), LexError) {
  do_scan(bit_array.from_string(source), 0, [])
  |> result.map(list.reverse)
}

fn span(start: Int, end: Int) -> ast.Span {
  ast.span(start, end)
}

fn length(bytes: BitArray) -> Int {
  bit_array.bit_size(bytes) / 8
}

fn byte_at(bytes: BitArray, pos: Int) -> option.Option(Int) {
  case bit_array.slice(bytes, pos, 1) {
    Ok(<<c>>) -> Some(c)
    _ -> None
  }
}

fn do_scan(
  bytes: BitArray,
  pos: Int,
  acc: List(Token),
) -> Result(List(Token), LexError) {
  case pos >= length(bytes) {
    True -> Ok([Eof(span(pos, pos)), ..acc])
    False ->
      case byte_at(bytes, pos) {
        None -> Ok([Eof(span(pos, pos)), ..acc])
        Some(c) ->
          case c {
            32 | 9 | 10 | 13 -> do_scan(bytes, pos + 1, acc)
            34 -> scan_string(bytes, pos, pos + 1, "", acc)
            _ ->
              case c >= 48 && c <= 57 {
                True -> scan_int(bytes, pos, acc)
                False ->
                  case c == 95 || c >= 65 && c <= 90 || c >= 97 && c <= 122 {
                    True -> scan_ident(bytes, pos, acc)
                    False -> scan_symbol(bytes, pos, acc)
                  }
              }
          }
      }
  }
}

fn scan_string(
  bytes: BitArray,
  start: Int,
  pos: Int,
  text: String,
  tokens: List(Token),
) -> Result(List(Token), LexError) {
  case byte_at(bytes, pos) {
    None -> Error(LexError("unterminated string", span(start, pos)))
    Some(34) ->
      do_scan(bytes, pos + 1, [StrLit(text, span(start, pos + 1)), ..tokens])
    Some(92) ->
      case byte_at(bytes, pos + 1) {
        Some(110) -> scan_string(bytes, start, pos + 2, text <> "\n", tokens)
        Some(116) -> scan_string(bytes, start, pos + 2, text <> "\t", tokens)
        Some(34) -> scan_string(bytes, start, pos + 2, text <> "\"", tokens)
        _ ->
          scan_string(
            bytes,
            start,
            pos + 1,
            text <> bit_array.to_string(<<92>>) |> result.unwrap(""),
            tokens,
          )
      }
    Some(c) ->
      scan_string(
        bytes,
        start,
        pos + 1,
        text <> bit_array.to_string(<<c>>) |> result.unwrap(""),
        tokens,
      )
  }
}

fn scan_int(
  bytes: BitArray,
  start: Int,
  tokens: List(Token),
) -> Result(List(Token), LexError) {
  let end = int_end(bytes, start)
  let text =
    bit_array.slice(bytes, start, end - start)
    |> result.try(bit_array.to_string)
    |> result.unwrap("")
  case int.parse(text) {
    Ok(value) ->
      do_scan(bytes, end, [IntLit(value, span(start, end)), ..tokens])
    Error(_) -> Error(LexError("bad integer " <> text, span(start, end)))
  }
}

fn int_end(bytes: BitArray, pos: Int) -> Int {
  case byte_at(bytes, pos) {
    Some(c) if c >= 48 && c <= 57 -> int_end(bytes, pos + 1)
    _ -> pos
  }
}

fn scan_ident(
  bytes: BitArray,
  start: Int,
  tokens: List(Token),
) -> Result(List(Token), LexError) {
  let end = ident_end(bytes, start)
  let text =
    bit_array.slice(bytes, start, end - start)
    |> result.try(bit_array.to_string)
    |> result.unwrap("")
  do_scan(bytes, end, [Ident(text, span(start, end)), ..tokens])
}

fn ident_end(bytes: BitArray, pos: Int) -> Int {
  case byte_at(bytes, pos) {
    Some(c)
      if c == 95
      || c >= 65
      && c <= 90
      || c >= 97
      && c <= 122
      || c >= 48
      && c <= 57
    -> ident_end(bytes, pos + 1)
    _ -> pos
  }
}

fn scan_symbol(
  bytes: BitArray,
  start: Int,
  tokens: List(Token),
) -> Result(List(Token), LexError) {
  // Two-character symbols first: -> => .. == != <= >=
  case bit_array.slice(bytes, start, 2) {
    Ok(<<45, 62>>) ->
      do_scan(bytes, start + 2, [Sym("->", span(start, start + 2)), ..tokens])
    Ok(<<61, 62>>) ->
      do_scan(bytes, start + 2, [Sym("=>", span(start, start + 2)), ..tokens])
    Ok(<<46, 46>>) ->
      do_scan(bytes, start + 2, [Sym("..", span(start, start + 2)), ..tokens])
    Ok(<<61, 61>>) ->
      do_scan(bytes, start + 2, [Sym("==", span(start, start + 2)), ..tokens])
    Ok(<<60, 61>>) ->
      do_scan(bytes, start + 2, [Sym("<=", span(start, start + 2)), ..tokens])
    Ok(<<60, 62>>) ->
      do_scan(bytes, start + 2, [Sym("<>", span(start, start + 2)), ..tokens])
    _ ->
      case byte_at(bytes, start) {
        None -> Ok([Eof(span(start, start))])
        Some(c) ->
          case c {
            40
            | 41
            | 123
            | 125
            | 91
            | 93
            | 44
            | 58
            | 59
            | 60
            | 62
            | 43
            | 45
            | 42
            | 46
            | 124
            | 61
            | 35
            | 33 ->
              do_scan(bytes, start + 1, [
                Sym(
                  bit_array.to_string(<<c>>) |> result.unwrap("?"),
                  span(start, start + 1),
                ),
                ..tokens
              ])
            _ ->
              Error(LexError(
                "unexpected character "
                  <> bit_array.to_string(<<c>>) |> result.unwrap("?"),
                span(start, start + 1),
              ))
          }
      }
  }
}
