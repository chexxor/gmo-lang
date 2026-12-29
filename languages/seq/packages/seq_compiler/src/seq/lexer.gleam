import gleam/bit_array
import gleam/int
import gleam/list
import gleam/result
import seq/ast

/// Lexer for `seq`. Produces tokens with byte spans so every later
/// diagnostic can point at source text. No parser state lives here.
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
  "with", "do", "true", "false", "unit",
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

fn do_scan(
  bytes: BitArray,
  pos: Int,
  acc: List(Token),
) -> Result(List(Token), LexError) {
  case pos >= bit_array_length(bytes) {
    True -> Ok([Eof(span(pos, pos)), ..acc])
    False -> {
      let rest = slice_from(bytes, pos)
      case rest {
        <<c, _rest:bytes>> if c == 32 || c == 9 || c == 10 || c == 13 ->
          do_scan(bytes, pos + 1, acc)
        <<34, _rest:bytes>> -> scan_string(bytes, pos, pos + 1, "", acc)
        <<c, _rest:bytes>> if c >= 48 && c <= 57 -> scan_int(bytes, pos, acc)
        <<c, _rest:bytes>>
          if c == 95 || c >= 65 && c <= 90 || c >= 97 && c <= 122
        -> scan_ident(bytes, pos, acc)
        _ -> scan_symbol(bytes, pos, acc)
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
  case slice_from(bytes, pos) {
    <<>> -> Error(LexError("unterminated string", span(start, pos)))
    <<34, _rest:bytes>> ->
      do_scan(bytes, pos + 1, [StrLit(text, span(start, pos + 1)), ..tokens])
    <<92, 110, _rest:bytes>> ->
      scan_string(bytes, start, pos + 2, text <> "\n", tokens)
    <<92, 116, _rest:bytes>> ->
      scan_string(bytes, start, pos + 2, text <> "\t", tokens)
    <<92, 34, _rest:bytes>> ->
      scan_string(bytes, start, pos + 2, text <> "\"", tokens)
    <<c, _rest:bytes>> ->
      scan_string(
        bytes,
        start,
        pos + 1,
        text <> bit_array.to_string(<<c>>) |> result.unwrap(""),
        tokens,
      )
    _ -> Error(LexError("unterminated string", span(start, pos)))
  }
}

fn scan_int(
  bytes: BitArray,
  start: Int,
  tokens: List(Token),
) -> Result(List(Token), LexError) {
  let end = int_end(bytes, start)
  let text =
    bit_array_slice(bytes, start, end - start)
    |> bit_array.to_string
    |> result.unwrap("")
  case int.parse(text) {
    Ok(value) ->
      do_scan(bytes, end, [IntLit(value, span(start, end)), ..tokens])
    Error(_) -> Error(LexError("bad integer " <> text, span(start, end)))
  }
}

fn int_end(bytes: BitArray, pos: Int) -> Int {
  case slice_from(bytes, pos) {
    <<c, _rest:bytes>> if c >= 48 && c <= 57 -> int_end(bytes, pos + 1)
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
    bit_array_slice(bytes, start, end - start)
    |> bit_array.to_string
    |> result.unwrap("")
  do_scan(bytes, end, [Ident(text, span(start, end)), ..tokens])
}

fn ident_end(bytes: BitArray, pos: Int) -> Int {
  case slice_from(bytes, pos) {
    <<c, _rest:bytes>>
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
  case slice_from(bytes, start) {
    <<45, 62, _rest:bytes>> ->
      do_scan(bytes, start + 2, [Sym("->", span(start, start + 2)), ..tokens])
    <<61, 62, _rest:bytes>> ->
      do_scan(bytes, start + 2, [Sym("=>", span(start, start + 2)), ..tokens])
    <<46, 46, _rest:bytes>> ->
      do_scan(bytes, start + 2, [Sym("..", span(start, start + 2)), ..tokens])
    <<61, 61, _rest:bytes>> ->
      do_scan(bytes, start + 2, [Sym("==", span(start, start + 2)), ..tokens])
    <<60, 61, _rest:bytes>> ->
      do_scan(bytes, start + 2, [Sym("<=", span(start, start + 2)), ..tokens])
    <<c, _rest:bytes>>
      if c == 40
      || c == 41
      || c == 123
      || c == 125
      || c == 91
      || c == 93
      || c == 44
      || c == 58
      || c == 59
      || c == 60
      || c == 62
      || c == 43
      || c == 45
      || c == 42
      || c == 46
      || c == 124
      || c == 61
    ->
      do_scan(bytes, start + 1, [
        Sym(
          bit_array.to_string(<<c>>) |> result.unwrap("?"),
          span(start, start + 1),
        ),
        ..tokens
      ])
    <<c, _rest:bytes>> ->
      Error(LexError(
        "unexpected character "
          <> bit_array.to_string(<<c>>) |> result.unwrap("?"),
        span(start, start + 1),
      ))
    <<>> -> Ok([Eof(span(start, start))])
    _ -> Error(LexError("unexpected input", span(start, start + 1)))
  }
}

fn slice_from(bytes: BitArray, from: Int) -> BitArray {
  take_bytes(skip_bytes(bytes, from), bit_array_length(bytes) - from)
}

fn bit_array_slice(bytes: BitArray, from: Int, count: Int) -> BitArray {
  take_bytes(skip_bytes(bytes, from), count)
}

fn skip_bytes(bytes: BitArray, n: Int) -> BitArray {
  case n <= 0 {
    True -> bytes
    False ->
      case bytes {
        <<_:size(8), rest:bytes>> -> skip_bytes(rest, n - 1)
        <<>> -> <<>>
        _ -> <<>>
      }
  }
}

fn take_bytes(bytes: BitArray, n: Int) -> BitArray {
  case n <= 0 {
    True -> <<>>
    False ->
      case bytes {
        <<b:size(8), rest:bytes>> ->
          bit_array.append(<<b>>, take_bytes(rest, n - 1))
        <<>> -> <<>>
        _ -> <<>>
      }
  }
}

fn bit_array_length(bytes: BitArray) -> Int {
  case bytes {
    <<_:size(8), rest:bytes>> -> 1 + bit_array_length(rest)
    <<>> -> 0
    _ -> 0
  }
}
