import gleam/list

pub type Token {
  Comment(String)
  Whitespace(String)
  Name(String)
  Uppername(String)
  Integer(String)
  String(String)
  // A `b"..."` binary literal. The payload is the decoded text
  // between the delimiters, exactly as `String` carries it; the
  // parser turns it into an `ir.Binary` node.
  Binary(String)
  // A `"""` block. `raw` is the text between the delimiters as written; the
  // layout and escape rules are applied by eyg/parser/block. `size` is the
  // byte length of the whole literal, so the parser can give the node a span.
  StringBlock(raw: String, size: Int)
  Let
  Match
  Perform
  Deep
  Handle
  Import
  Todo
  Extern
  // The `in` that delimits a let's continuation: `let x = v in body`. It
  // keeps a continuation that starts with `(` from gluing onto the value as
  // an application (`let x = todo\n(y) -> {…}` re-parses with `(y)` applied
  // to `todo`). Optional: the layout spelling `let x = v\nbody` is unchanged.
  In
  // Having keyword token instead of using name prevents keywords used as names
  Equal
  Comma
  DotDot
  Dot
  Colon
  RightArrow
  Minus
  Bang
  Bar
  Hash
  At

  LeftParen
  RightParen
  LeftBrace
  RightBrace
  LeftSquare
  RightSquare

  // Invalid token
  UnexpectedGrapheme(String)
  UnterminatedString(String)
  InvalidEscape(String)
}

pub fn drop_whitespace(tokens) {
  list.filter(tokens, fn(token) {
    case token {
      #(Whitespace(_), _) -> False
      _ -> True
    }
  })
}

pub fn drop_comments(tokens) {
  list.filter(tokens, fn(token) {
    case token {
      #(Comment(_), _) -> False
      _ -> True
    }
  })
}

/// The word keywords, in declaration order. The table a bare name is ranked
/// against at parse time (`nearby.nearby`): the words a mistyped keyword
/// produces as a `Name`.
pub fn keywords() {
  [
    "let",
    "match",
    "perform",
    "deep",
    "handle",
    "import",
    "todo",
    "extern",
    "in",
  ]
}

pub fn to_string(token) {
  case token {
    Comment(content) -> "//" <> content
    Whitespace(raw) -> raw
    Name(raw) -> raw
    Uppername(raw) -> raw
    Integer(raw) -> raw
    String(raw) -> "\"" <> raw <> "\""
    Binary(raw) -> "b\"" <> raw <> "\""
    StringBlock(raw, _) -> "\"\"\"" <> raw <> "\"\"\""
    Let -> "let"
    Match -> "match"
    Perform -> "perform"
    Deep -> "deep"
    Handle -> "handle"
    Import -> "import"
    Todo -> "todo"
    Extern -> "extern"
    In -> "in"
    // Having keyword token instead of using name prevents keywords used as names
    Equal -> "="
    Comma -> ","
    DotDot -> ".."
    Dot -> "."
    Colon -> ":"
    RightArrow -> "->"
    Minus -> "-"
    Bang -> "!"
    Bar -> "|"
    Hash -> "#"
    At -> "@"

    LeftParen -> "("
    RightParen -> ")"
    LeftBrace -> "{"
    RightBrace -> "}"
    LeftSquare -> "["
    RightSquare -> "]"

    // Invalid token
    UnexpectedGrapheme(raw) -> raw
    UnterminatedString(raw) -> "\"" <> raw
    InvalidEscape(raw) -> "\"" <> raw
  }
}
