import gleam/bit_array
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import seq/ast
import seq/lexer

/// Recursive-descent parser: tokens -> surface AST. One function per
/// precedence level, declarations before the main expression. Errors
/// carry the span of the token that broke the expectation.
pub type ParseError {
  ParseError(message: String, span: ast.Span)
}

/// A user-declared infix operator: `let infixl 6 add = ...`.
/// Operators must textually precede their uses, so the table is
/// built in one pass as declarations are seen.
type P {
  P(tokens: List(lexer.Token), pos: Int, ops: List(ast.InfixDecl))
}

pub fn parse(source: String) -> Result(ast.Program, String) {
  use tokens <- result.try(
    lexer.tokenize(source)
    |> result.map_error(fn(e) { e.message <> " at " <> span_text(e.span) }),
  )
  let p = P(tokens:, pos: 0, ops: [])
  case do_parse(p) {
    Ok(#(program, p)) ->
      case peek(p) {
        lexer.Eof(_) -> Ok(program)
        tok ->
          Error(
            "unexpected "
            <> token_text(tok)
            <> " at "
            <> span_text(tok_span(tok)),
          )
      }
    Error(e) -> Error(e.message <> " at " <> span_text(e.span))
  }
}

pub fn span_text(span: ast.Span) -> String {
  int_to_string(span.start) <> ".." <> int_to_string(span.end)
}

fn int_to_string(n: Int) -> String {
  int.to_string(n)
}

fn gleam_int_to_string(n: Int) -> String {
  int.to_string(n)
}

fn tok_span(tok: lexer.Token) -> ast.Span {
  case tok {
    lexer.Ident(_, span:) -> span
    lexer.IntLit(_, span:) -> span
    lexer.StrLit(_, span:) -> span
    lexer.Sym(_, span:) -> span
    lexer.Eof(span:) -> span
  }
}

fn token_text(tok: lexer.Token) -> String {
  case tok {
    lexer.Ident(v, _) -> v
    lexer.IntLit(v, _) -> gleam_int_to_string(v)
    lexer.StrLit(v, _) -> "\"" <> v <> "\""
    lexer.Sym(v, _) -> v
    lexer.Eof(_) -> "<eof>"
  }
}

fn peek(p: P) -> lexer.Token {
  case list.drop(p.tokens, p.pos) {
    [tok, ..] -> tok
    [] -> lexer.Eof(ast.span(p.pos, p.pos))
  }
}

fn bump(p: P) -> P {
  P(..p, pos: p.pos + 1)
}

fn at_sym(p: P, sym: String) -> Bool {
  case peek(p) {
    lexer.Sym(v, _) -> v == sym
    _ -> False
  }
}

fn at_ident(p: P, kw: String) -> Bool {
  case peek(p) {
    lexer.Ident(v, _) -> v == kw
    _ -> False
  }
}

fn expect_sym(p: P, sym: String) -> Result(P, ParseError) {
  case peek(p) {
    lexer.Sym(v, _) if v == sym -> Ok(bump(p))
    tok ->
      Error(ParseError(
        "expected '" <> sym <> "', found " <> token_text(tok),
        tok_span(tok),
      ))
  }
}

fn expect_ident(p: P, kw: String) -> Result(P, ParseError) {
  case peek(p) {
    lexer.Ident(v, _) if v == kw -> Ok(bump(p))
    tok ->
      Error(ParseError(
        "expected '" <> kw <> "', found " <> token_text(tok),
        tok_span(tok),
      ))
  }
}

fn expect_name(p: P) -> Result(#(String, P), ParseError) {
  case peek(p) {
    lexer.Ident(v, _) ->
      case lexer.is_keyword(v) {
        True ->
          Error(ParseError(
            "expected a name, found keyword " <> v,
            tok_span(peek(p)),
          ))
        False -> Ok(#(v, bump(p)))
      }
    tok ->
      Error(ParseError(
        "expected a name, found " <> token_text(tok),
        tok_span(tok),
      ))
  }
}

fn span_of(p: P, end_p: P) -> ast.Span {
  ast.span(p.pos, end_p.pos)
}

fn with_ops(p: P, ops: List(ast.InfixDecl)) -> P {
  P(..p, ops:)
}

/// A fresh parser state at the same position with the given ops
/// table, for spans computed across a declaration boundary.
fn state_at(p: P, pos: Int) -> P {
  P(tokens: p.tokens, pos:, ops: p.ops)
}

fn do_parse(p: P) -> Result(#(ast.Program, P), ParseError) {
  // Pre-register every `let infixl|infixr|infix N name` in the
  // token stream before parsing any declaration, so macro bodies
  // (parsed as decls, before the main expression's lets) can use
  // user-land operators too. The declarations themselves still
  // parse as ordinary lets in the main expression chain.
  let p = with_ops(p, prescan_infix_decls(p.tokens))
  use #(decls, infix_lets, p) <- result.try(parse_decls(p, [], []))
  use #(main, p) <- result.try(parse_expr(p))
  // The wrappers span to the end of the main expression, like
  // ordinary nested lets, so span-based navigation sees the whole
  // program rather than just each declaration.
  let main = wrap_infix_lets(main, infix_lets, p.pos)
  Ok(#(ast.Program(decls:, main:), p))
}

fn prescan_infix_decls(tokens: List(lexer.Token)) -> List(ast.InfixDecl) {
  case tokens {
    [
      lexer.Ident("let", _),
      lexer.Ident(kw, _),
      lexer.IntLit(prec, _),
      lexer.Ident(name, _),
      ..
    ]
      if kw == "infixl" || kw == "infixr" || kw == "infix"
    -> [
      ast.InfixDecl(name:, prec:, kind: infix_kind(kw)),
      ..prescan_infix_decls(tokens |> list.drop(4))
    ]
    [_, ..rest] -> prescan_infix_decls(rest)
    [] -> []
  }
}

fn parse_decls(
  p: P,
  acc: List(ast.Decl),
  infix_lets: List(#(ast.InfixDecl, ast.Expr, ast.Span)),
) -> Result(
  #(List(ast.Decl), List(#(ast.InfixDecl, ast.Expr, ast.Span)), P),
  ParseError,
) {
  case peek(p) {
    lexer.Ident(_, _) ->
      case is_infix_let(p) {
        True -> parse_top_infix_let(p, acc, infix_lets)
        False -> parse_decl_rest(p, acc, infix_lets)
      }
    _ -> Ok(#(acc, infix_lets, p))
  }
}

fn parse_decl_rest(
  p: P,
  acc: List(ast.Decl),
  infix_lets: List(#(ast.InfixDecl, ast.Expr, ast.Span)),
) -> Result(
  #(List(ast.Decl), List(#(ast.InfixDecl, ast.Expr, ast.Span)), P),
  ParseError,
) {
  case peek(p) {
    lexer.Ident(kw, _) if kw == "data" -> {
      use #(decl, p) <- result.try(parse_data_decl(bump(p)))
      parse_decls(p, list.append(acc, [decl]), infix_lets)
    }
    lexer.Ident(kw, _) if kw == "codata" -> {
      use #(decl, p) <- result.try(parse_codata_decl(bump(p)))
      parse_decls(p, list.append(acc, [decl]), infix_lets)
    }
    lexer.Ident(kw, _) if kw == "macro" -> {
      use #(decl, p) <- result.try(parse_macro_decl(bump(p)))
      parse_decls(p, list.append(acc, [decl]), infix_lets)
    }
    lexer.Ident(kw, _) if kw == "instance" -> {
      use #(decl, p) <- result.try(parse_instance_decl(bump(p)))
      parse_decls(p, list.append(acc, [decl]), infix_lets)
    }
    lexer.Ident(kw, _) if kw == "foreign" -> {
      use #(decl, p) <- result.try(parse_foreign_decl(bump(p)))
      parse_decls(p, list.append(acc, [decl]), infix_lets)
    }
    lexer.Ident(kw, _) if kw == "host" -> {
      use #(decl, p) <- result.try(parse_host_decl(bump(p)))
      parse_decls(p, list.append(acc, [decl]), infix_lets)
    }
    lexer.Ident(kw, _) if kw == "extern" -> {
      use #(decl, p) <- result.try(parse_extern_decl(bump(p)))
      parse_decls(p, list.append(acc, [decl]), infix_lets)
    }
    _ -> Ok(#(acc, infix_lets, p))
  }
}

/// A top-level `let infixl|infixr|infix N name = value`: the
/// operator is registered (by the pre-scan) and the let is
/// collected to wrap the main expression, so declarations may
/// precede `data`/`codata` decls as well as the main expression.
/// True when the tokens starting at `p` form `let infixl|infixr|infix`.
fn is_infix_let(p: P) -> Bool {
  case peek(p) {
    lexer.Ident("let", _) -> is_infix_rest(p)
    _ -> False
  }
}

fn is_infix_rest(p: P) -> Bool {
  case p.tokens |> list.drop(p.pos + 1) {
    [lexer.Ident(kw, _), ..] ->
      kw == "infixl" || kw == "infixr" || kw == "infix"
    _ -> False
  }
}

fn parse_top_infix_let(
  p: P,
  acc: List(ast.Decl),
  infix_lets: List(#(ast.InfixDecl, ast.Expr, ast.Span)),
) -> Result(
  #(List(ast.Decl), List(#(ast.InfixDecl, ast.Expr, ast.Span)), P),
  ParseError,
) {
  let start = p.pos
  use #(infix, p) <- result.try(parse_infix_decl(bump(p)))
  case infix {
    None ->
      Error(ParseError("expected an infix declaration", tok_span(peek(p))))
    Some(decl) -> {
      use #(_ty, p) <- result.try(case at_sym(p, ":") {
        True -> {
          use p <- result.try(expect_sym(p, ":"))
          use #(ty, p) <- result.try(parse_ty(p))
          Ok(#(Some(ty), p))
        }
        False -> Ok(#(None, p))
      })
      use p <- result.try(expect_sym(p, "="))
      use #(value, p) <- result.try(parse_expr(p))
      // The wrapped let carries the declaration's own span: with
      // span (0, 0) the surface layer could not see any byte inside
      // the program, so selection chains came back empty.
      let span = span_of(state_at(p, start), p)
      parse_decls(p, acc, list.append(infix_lets, [#(decl, value, span)]))
    }
  }
}

fn wrap_infix_lets(
  main: ast.Expr,
  infix_lets: List(#(ast.InfixDecl, ast.Expr, ast.Span)),
  end_pos: Int,
) -> ast.Expr {
  list.fold_right(infix_lets, main, fn(body, let_) {
    let #(decl, value, span) = let_
    ast.Let(
      name: decl.name,
      linear: False,
      ty: None,
      value:,
      body:,
      span: ast.Span(start: span.start, end: end_pos),
      infix: Some(decl),
    )
  })
}

fn parse_data_decl(p: P) -> Result(#(ast.Decl, P), ParseError) {
  use #(name, p) <- result.try(expect_name(p))
  use #(params, p) <- result.try(parse_type_params(p))
  use p <- result.try(expect_sym(p, "{"))
  use #(ctors, p) <- result.try(parse_ctors(p, []))
  use p <- result.try(expect_sym(p, "}"))
  Ok(#(ast.DataDecl(name:, params:, ctors:), p))
}

fn parse_type_params(p: P) -> Result(#(List(String), P), ParseError) {
  case at_sym(p, "<") {
    False -> Ok(#([], p))
    True -> {
      use p <- result.try(expect_sym(p, "<"))
      use #(params, p) <- result.try(parse_names(p, []))
      use p <- result.try(expect_sym(p, ">"))
      Ok(#(params, p))
    }
  }
}

fn parse_names(
  p: P,
  acc: List(String),
) -> Result(#(List(String), P), ParseError) {
  use #(name, p) <- result.try(expect_name(p))
  let acc = list.append(acc, [name])
  case at_sym(p, ",") {
    True -> {
      use p <- result.try(expect_sym(p, ","))
      parse_names(p, acc)
    }
    False -> Ok(#(acc, p))
  }
}

fn parse_ctors(
  p: P,
  acc: List(ast.Ctor),
) -> Result(#(List(ast.Ctor), P), ParseError) {
  case at_sym(p, "}") {
    True -> Ok(#(acc, p))
    False -> {
      use #(label, p) <- result.try(expect_name(p))
      use #(arg, p) <- result.try(case at_sym(p, "(") {
        True -> {
          use p <- result.try(expect_sym(p, "("))
          use #(ty, p) <- result.try(parse_ty(p))
          use p <- result.try(expect_sym(p, ")"))
          Ok(#(ty, p))
        }
        False -> Ok(#(ast.TUnit, p))
      })
      let ctor = ast.Ctor(label:, arg:)
      let p = case at_sym(p, ",") {
        True -> bump(p)
        False -> p
      }
      parse_ctors(p, list.append(acc, [ctor]))
    }
  }
}

fn parse_codata_decl(p: P) -> Result(#(ast.Decl, P), ParseError) {
  use #(name, p) <- result.try(expect_name(p))
  use #(params, p) <- result.try(parse_type_params(p))
  use p <- result.try(expect_sym(p, "{"))
  use #(methods, p) <- result.try(parse_methods(p, []))
  use p <- result.try(expect_sym(p, "}"))
  Ok(#(ast.CodataDecl(name:, params:, methods:), p))
}

fn parse_foreign_decl(p: P) -> Result(#(ast.Decl, P), ParseError) {
  let start = p.pos
  use #(name, p) <- result.try(expect_name(p))
  Ok(#(ast.ForeignDecl(name:, span: span_of(state_at(p, start), p)), p))
}

fn parse_host_decl(p: P) -> Result(#(ast.Decl, P), ParseError) {
  let start = p.pos
  use #(name, p) <- result.try(expect_name(p))
  use p <- result.try(expect_sym(p, "{"))
  use #(methods, p) <- result.try(parse_methods(p, []))
  use p <- result.try(expect_sym(p, "}"))
  Ok(#(ast.HostDecl(name:, methods:, span: span_of(state_at(p, start), p)), p))
}

fn parse_extern_decl(p: P) -> Result(#(ast.Decl, P), ParseError) {
  let start = p.pos
  use #(name, p) <- result.try(expect_name(p))
  use p <- result.try(expect_sym(p, "{"))
  use #(methods, p) <- result.try(parse_methods(p, []))
  use p <- result.try(expect_sym(p, "}"))
  Ok(#(ast.ExternDecl(name:, methods:, span: span_of(state_at(p, start), p)), p))
}

fn parse_instance_decl(p: P) -> Result(#(ast.Decl, P), ParseError) {
  let start = p.pos
  use #(class, p) <- result.try(expect_name(p))
  use p <- result.try(expect_sym(p, "<"))
  use #(type_args, p) <- result.try(parse_type_list(p, []))
  use p <- result.try(expect_sym(p, ">"))
  use p <- result.try(expect_sym(p, "{"))
  use #(methods, p) <- result.try(parse_codata_methods(p, []))
  use p <- result.try(expect_sym(p, "}"))
  Ok(#(
    ast.InstanceDecl(
      class:,
      type_args:,
      methods:,
      span: span_of(state_at(p, start), p),
    ),
    p,
  ))
}

fn parse_type_list(
  p: P,
  acc: List(ast.Ty),
) -> Result(#(List(ast.Ty), P), ParseError) {
  use #(ty, p) <- result.try(parse_ty(p))
  let acc = list.append(acc, [ty])
  case at_sym(p, ",") {
    True -> {
      use p <- result.try(expect_sym(p, ","))
      parse_type_list(p, acc)
    }
    False -> Ok(#(acc, p))
  }
}

fn parse_methods(
  p: P,
  acc: List(ast.Method),
) -> Result(#(List(ast.Method), P), ParseError) {
  case at_sym(p, "}") {
    True -> Ok(#(acc, p))
    False -> {
      use #(name, p) <- result.try(expect_name(p))
      use #(args, p) <- result.try(case at_sym(p, "(") {
        True -> {
          use p <- result.try(expect_sym(p, "("))
          use #(args, p) <- result.try(parse_params(p, []))
          use p <- result.try(expect_sym(p, ")"))
          Ok(#(args, p))
        }
        False -> Ok(#([], p))
      })
      use p <- result.try(expect_sym(p, ":"))
      use #(ret, p) <- result.try(parse_ty(p))
      let method = ast.Method(name:, args:, ret:)
      let p = case at_sym(p, ",") {
        True -> bump(p)
        False -> p
      }
      parse_methods(p, list.append(acc, [method]))
    }
  }
}

fn parse_params(
  p: P,
  acc: List(#(String, ast.Ty)),
) -> Result(#(List(#(String, ast.Ty)), P), ParseError) {
  case at_sym(p, ")") {
    True -> Ok(#(acc, p))
    False ->
      case peek(p) {
        // `(_)` is the dummy parameter of a zero-argument codata
        // method: shorthand for `_: Unit`.
        lexer.Ident("_", _) -> {
          let p = bump(p)
          let p = case at_sym(p, ",") {
            True -> bump(p)
            False -> p
          }
          parse_params(p, list.append(acc, [#("_", ast.TUnit)]))
        }
        _ -> {
          use #(name, p) <- result.try(expect_name(p))
          use p <- result.try(expect_sym(p, ":"))
          use #(ty, p) <- result.try(parse_ty(p))
          let p = case at_sym(p, ",") {
            True -> bump(p)
            False -> p
          }
          parse_params(p, list.append(acc, [#(name, ty)]))
        }
      }
  }
}

fn parse_macro_decl(p: P) -> Result(#(ast.Decl, P), ParseError) {
  use #(name, p) <- result.try(expect_name(p))
  use p <- result.try(expect_sym(p, "("))
  use #(params, p) <- result.try(parse_names(p, []))
  use p <- result.try(expect_sym(p, ")"))
  use p <- result.try(expect_sym(p, "="))
  use #(body, p) <- result.try(parse_expr(p))
  Ok(#(ast.MacroDecl(name:, params:, body:), p))
}

fn parse_ty(p: P) -> Result(#(ast.Ty, P), ParseError) {
  use #(base, p) <- result.try(parse_ty_atom(p))
  case at_sym(p, "->") {
    True -> {
      use p <- result.try(expect_sym(p, "->"))
      use #(to, p) <- result.try(parse_ty(p))
      Ok(#(ast.TFun(from: base, to:), p))
    }
    False -> Ok(#(base, p))
  }
}

fn parse_ty_atom(p: P) -> Result(#(ast.Ty, P), ParseError) {
  case peek(p) {
    lexer.Ident("Int", _) -> Ok(#(ast.TInt, bump(p)))
    lexer.Ident("Str", _) -> Ok(#(ast.TStr, bump(p)))
    lexer.Ident("Bool", _) -> Ok(#(ast.TBool, bump(p)))
    lexer.Ident("Unit", _) -> Ok(#(ast.TUnit, bump(p)))
    lexer.Ident(name, _) ->
      case list.contains(["Int", "Str", "Bool", "Unit"], name) {
        True -> Error(ParseError("unexpected type name", tok_span(peek(p))))
        False -> Ok(#(ast.TVar(name), bump(p)))
      }
    lexer.Sym("[", _) -> {
      use p <- result.try(expect_sym(p, "["))
      use #(elem, p) <- result.try(parse_ty(p))
      use p <- result.try(expect_sym(p, "]"))
      Ok(#(ast.TList(elem:), p))
    }
    lexer.Sym("{", _) -> parse_record_ty(bump(p), [])
    tok ->
      Error(ParseError(
        "expected a type, found " <> token_text(tok),
        tok_span(tok),
      ))
  }
}

/// `{ label: Ty, ... }` — a record type. Fields are separated
/// by commas, a trailing comma is allowed, and the type may be
/// empty. Field order is preserved; the checker treats records
/// as unordered for unification.
fn parse_record_ty(
  p: P,
  acc: List(#(String, ast.Ty)),
) -> Result(#(ast.Ty, P), ParseError) {
  case at_sym(p, "}") {
    True -> Ok(#(ast.TRec(fields: list.reverse(acc)), bump(p)))
    False -> {
      use #(name, p) <- result.try(expect_name(p))
      use p <- result.try(expect_sym(p, ":"))
      use #(ty, p) <- result.try(parse_ty(p))
      let p = case at_sym(p, ",") {
        True -> bump(p)
        False -> p
      }
      parse_record_ty(p, [#(name, ty), ..acc])
    }
  }
}

fn parse_expr(p: P) -> Result(#(ast.Expr, P), ParseError) {
  case peek(p) {
    lexer.Ident(kw, _) if kw == "let" -> parse_let(bump(p))
    lexer.Ident(kw, _) if kw == "with" -> parse_with(bump(p))
    lexer.Ident(kw, _) if kw == "if" -> parse_if(bump(p))
    lexer.Ident(kw, _) if kw == "match" -> parse_match(bump(p))
    lexer.Sym("(", _) -> parse_lambda(p)
    lexer.Ident(kw, _) if kw == "fn" || kw == "case" ->
      Error(ParseError(
        "'" <> kw <> "' is no longer part of SEQ syntax",
        tok_span(peek(p)),
      ))
    _ -> parse_infix(p, 0)
  }
}

/// `(params): Ret -> { body }` or `(params) -> { body }`. A
/// parenthesised expression is handled by parse_atom instead, so a
/// lambda is recognised by what follows the closing paren: `->`
/// or `:`. The parser backtracks by scanning the token list.
fn parse_lambda(p: P) -> Result(#(ast.Expr, P), ParseError) {
  case lambda_ahead(p) {
    True -> parse_lambda_rest(p)
    False -> parse_infix(p, 0)
  }
}

fn lambda_ahead(p: P) -> Bool {
  // Scan past `(...)` and an optional `: Type` and look for `->`.
  // The opening paren has already been consumed, so depth starts at 1.
  let rest = list.drop(p.tokens, p.pos + 1)
  scan_lambda(rest, 1)
}

fn scan_lambda(tokens: List(lexer.Token), depth: Int) -> Bool {
  case tokens {
    [lexer.Sym("(", _), ..rest] -> scan_lambda(rest, depth + 1)
    [lexer.Sym(")", _), ..rest] ->
      case depth {
        1 ->
          case rest {
            [lexer.Sym("->", _), ..] -> True
            [lexer.Sym(":", _), ..] -> scan_lambda_type(rest)
            _ -> False
          }
        _ -> scan_lambda(rest, depth - 1)
      }
    [lexer.Sym("<", _), ..rest] -> scan_lambda(rest, depth)
    [lexer.Sym(">", _), ..rest] -> scan_lambda(rest, depth)
    [lexer.Sym(",", _), ..rest] -> scan_lambda(rest, depth)
    [lexer.Sym(":", _), ..rest] -> scan_lambda(rest, depth)
    [lexer.Sym("->", _), ..rest] -> scan_lambda(rest, depth)
    [lexer.Sym("[", _), ..rest] -> scan_lambda(rest, depth + 1)
    [lexer.Sym("]", _), ..rest] -> scan_lambda(rest, depth - 1)
    [lexer.Ident(_, _), ..rest] -> scan_lambda(rest, depth)
    [lexer.IntLit(_, _), ..rest] -> scan_lambda(rest, depth)
    _ -> False
  }
}

fn scan_lambda_type(tokens: List(lexer.Token)) -> Bool {
  case tokens {
    [lexer.Sym(":", _), ..rest] -> scan_lambda_type_rest(rest)
    _ -> scan_lambda_type_rest(tokens)
  }
}

fn scan_lambda_type_rest(tokens: List(lexer.Token)) -> Bool {
  case tokens {
    [lexer.Sym("->", _), ..] -> True
    [lexer.Ident(_, _), ..rest] -> scan_lambda_type_rest(rest)
    [lexer.Sym("<", _), ..rest] -> scan_lambda_type_rest(rest)
    [lexer.Sym(">", _), ..rest] -> scan_lambda_type_rest(rest)
    _ -> False
  }
}

fn parse_lambda_rest(p: P) -> Result(#(ast.Expr, P), ParseError) {
  let start = p.pos
  use p <- result.try(expect_sym(p, "("))
  use #(params, p) <- result.try(parse_params(p, []))
  use p <- result.try(expect_sym(p, ")"))
  // The return annotation is a single type atom: a full `->`-type
  // would be ambiguous with the lambda arrow that follows it.
  use #(ret, p) <- result.try(case at_sym(p, ":") {
    True -> {
      use p <- result.try(expect_sym(p, ":"))
      use #(ty, p) <- result.try(parse_ty_atom(p))
      Ok(#(Some(ty), p))
    }
    False -> Ok(#(None, p))
  })
  use p <- result.try(expect_sym(p, "->"))
  use p <- result.try(expect_sym(p, "{"))
  use #(body, p) <- result.try(parse_expr(p))
  use p <- result.try(expect_sym(p, "}"))
  Ok(#(
    ast.Fn(
      name: None,
      tparams: [],
      params:,
      ret:,
      body:,
      span: span_of(state_at(p, start), p),
    ),
    p,
  ))
}

/// `let` covers three shapes:
///   * plain: `let x[: T] = value` then a body expression
///   * infix operator declaration: `let infixl 6 add = ...`
///   * destructuring: `let {name, age} = record` then a body
/// Bindings are newline-separated: the body is the next
/// expression, not a `;`-terminated suffix.
fn parse_let(p: P) -> Result(#(ast.Expr, P), ParseError) {
  let start = p.pos
  let #(linear, p) = case at_ident(p, "linear") {
    True -> #(True, bump(p))
    False -> #(False, p)
  }
  use #(infix, p) <- result.try(parse_infix_decl(p))
  case at_sym(p, "{") {
    True -> parse_destructuring_let(p, start)
    False -> parse_named_let(p, start, linear, infix)
  }
}

/// `let {name, age: n} = record` then a body: desugared to a
/// temporary binding plus one `let` per field, so the checker and
/// every later stage see only ordinary lets and selections.
fn parse_destructuring_let(
  p: P,
  start: Int,
) -> Result(#(ast.Expr, P), ParseError) {
  use p <- result.try(expect_sym(p, "{"))
  use #(fields, p) <- result.try(parse_destructure_fields(p, []))
  use p <- result.try(expect_sym(p, "}"))
  use p <- result.try(expect_sym(p, "="))
  use #(value, p) <- result.try(parse_expr(p))
  use #(body, p) <- result.try(parse_expr(p))
  let tmp = "__seq_destr_" <> int.to_string(start)
  let span = ast.span(0, p.pos)
  let bound =
    list.fold_right(fields, body, fn(acc, field) {
      let #(bind, source) = case field {
        #(name, None) -> #(name, name)
        #(name, Some(alias)) -> #(alias, name)
      }
      ast.Let(
        name: bind,
        linear: False,
        ty: None,
        value: ast.Select(expr: ast.Var(name: tmp, span:), field: source, span:),
        body: acc,
        span:,
        infix: None,
      )
    })
  Ok(#(
    ast.Let(
      name: tmp,
      linear: False,
      ty: None,
      value:,
      body: bound,
      span:,
      infix: None,
    ),
    p,
  ))
}

fn parse_destructure_fields(
  p: P,
  acc: List(#(String, Option(String))),
) -> Result(#(List(#(String, Option(String))), P), ParseError) {
  case at_sym(p, "}") {
    True -> Ok(#(acc, p))
    False -> {
      use #(name, p) <- result.try(expect_name(p))
      use #(alias, p) <- result.try(case at_sym(p, ":") {
        True -> {
          use p <- result.try(expect_sym(p, ":"))
          use #(alias, p) <- result.try(expect_name(p))
          Ok(#(Some(alias), p))
        }
        False -> Ok(#(None, p))
      })
      let p = case at_sym(p, ",") {
        True -> bump(p)
        False -> p
      }
      parse_destructure_fields(p, list.append(acc, [#(name, alias)]))
    }
  }
}

fn parse_named_let(
  p: P,
  start: Int,
  linear: Bool,
  infix: Option(ast.InfixDecl),
) -> Result(#(ast.Expr, P), ParseError) {
  // An infix declaration already consumed the operator's name.
  use #(name, p) <- result.try(case infix {
    Some(decl) -> Ok(#(decl.name, p))
    None -> expect_name(p)
  })
  use #(ty, p) <- result.try(case at_sym(p, ":") {
    True -> {
      use p <- result.try(expect_sym(p, ":"))
      use #(ty, p) <- result.try(parse_ty(p))
      Ok(#(Some(ty), p))
    }
    False -> Ok(#(None, p))
  })
  use p <- result.try(expect_sym(p, "="))
  use #(value, p) <- result.try(parse_expr(p))
  let p = case infix {
    Some(decl) -> with_ops(p, list.append(p.ops, [decl]))
    None -> p
  }
  use #(body, p) <- result.try(parse_expr(p))
  Ok(#(
    ast.Let(
      name:,
      linear:,
      ty:,
      value:,
      body:,
      span: span_of(state_at(p, start), p),
      infix: infix,
    ),
    p,
  ))
}

fn parse_infix_decl(p: P) -> Result(#(Option(ast.InfixDecl), P), ParseError) {
  case peek(p) {
    lexer.Ident(kw, _) if kw == "infixl" || kw == "infixr" || kw == "infix" -> {
      use p <- result.try(expect_ident(p, kw))
      use #(prec_tok, p) <- result.try(case peek(p) {
        lexer.IntLit(v, _) -> Ok(#(v, bump(p)))
        tok ->
          Error(ParseError(
            "expected an infix precedence, found " <> token_text(tok),
            tok_span(tok),
          ))
      })
      use #(name, p) <- result.try(expect_name(p))
      case prec_tok >= 0 {
        True ->
          Ok(#(
            Some(ast.InfixDecl(name:, prec: prec_tok, kind: infix_kind(kw))),
            p,
          ))
        False ->
          Error(ParseError(
            "infix precedence must be non-negative",
            tok_span(peek(p)),
          ))
      }
    }
    _ -> Ok(#(None, p))
  }
}

fn infix_kind(kw: String) -> ast.InfixKind {
  case kw {
    "infixr" -> ast.InfixR
    "infix" -> ast.Infix
    _ -> ast.InfixL
  }
}

fn parse_with(p: P) -> Result(#(ast.Expr, P), ParseError) {
  let start = p.pos
  use #(name, p) <- result.try(expect_name(p))
  use p <- result.try(expect_sym(p, ":"))
  use #(ty, p) <- result.try(parse_ty(p))
  use p <- result.try(expect_sym(p, "="))
  use #(handler, p) <- result.try(parse_expr(p))
  use p <- result.try(expect_ident(p, "do"))
  use #(body, p) <- result.try(parse_expr(p))
  Ok(#(
    ast.WithCap(
      name:,
      ty:,
      handler:,
      body:,
      span: span_of(state_at(p, start), p),
    ),
    p,
  ))
}

fn parse_if(p: P) -> Result(#(ast.Expr, P), ParseError) {
  let start = p.pos
  use #(cond, p) <- result.try(parse_expr(p))
  use p <- result.try(expect_ident(p, "then"))
  use #(then, p) <- result.try(parse_expr(p))
  use p <- result.try(expect_ident(p, "else"))
  use #(else_, p) <- result.try(parse_expr(p))
  Ok(#(ast.If(cond:, then:, else_:, span: span_of(state_at(p, start), p)), p))
}

fn parse_match(p: P) -> Result(#(ast.Expr, P), ParseError) {
  let start = p.pos
  use #(scrut, p) <- result.try(parse_expr(p))
  use p <- result.try(expect_sym(p, "{"))
  use #(arms, else_, p) <- result.try(parse_match_arms(p, [], None))
  use p <- result.try(expect_sym(p, "}"))
  Ok(#(ast.Case(scrut:, arms:, else_:, span: span_of(state_at(p, start), p)), p))
}

fn parse_match_arms(
  p: P,
  acc: List(ast.Arm),
  else_: Option(ast.Expr),
) -> Result(#(List(ast.Arm), Option(ast.Expr), P), ParseError) {
  case at_sym(p, "}") {
    True -> Ok(#(acc, else_, p))
    False ->
      case at_sym(p, "|") {
        // An else arm terminates the arm list.
        True -> parse_else_arm(p, acc, else_)
        False -> {
          use #(pattern, p) <- result.try(parse_ctor_pattern(p))
          use p <- result.try(expect_sym(p, "->"))
          use p <- result.try(expect_sym(p, "{"))
          use #(body, p) <- result.try(parse_expr(p))
          use p <- result.try(expect_sym(p, "}"))
          let p = case at_sym(p, ",") {
            True -> bump(p)
            False -> p
          }
          parse_match_arms(
            p,
            list.append(acc, [ast.Arm(pattern:, body:)]),
            else_,
          )
        }
      }
  }
}

/// A top-level match arm starts with a constructor pattern. A
/// bare name is a constructor with a `Unit` argument
/// (`None -> { 0 }`); inside parentheses, bare names bind
/// variables, so a nested unit constructor is written `None()`.
fn parse_ctor_pattern(p: P) -> Result(#(ast.Pattern, P), ParseError) {
  use #(pattern, p) <- result.try(parse_pattern(p))
  case pattern {
    ast.PCtor(..) -> Ok(#(pattern, p))
    ast.PVar(name:, span:) -> Ok(#(ast.PCtor(label: name, sub: None, span:), p))
    _ ->
      Error(ParseError(
        "a match arm must start with a constructor",
        tok_span(peek(p)),
      ))
  }
}

/// Parse a pattern: `_` (wildcard), a bare name (variable
/// binding), or a constructor applied to a subpattern:
/// `Label`, `Label(x)`, `Label(_)`, `Label(Other(y))`.
fn parse_pattern(p: P) -> Result(#(ast.Pattern, P), ParseError) {
  let start = p.pos
  case peek(p) {
    lexer.Ident("_", _) ->
      Ok(#(ast.PWild(span: span_of(state_at(p, start), bump(p))), bump(p)))
    lexer.Ident(name, _) -> {
      let p = bump(p)
      case at_sym(p, "(") {
        True -> {
          use p <- result.try(expect_sym(p, "("))
          use #(sub, p) <- result.try(parse_pattern(p))
          use p <- result.try(expect_sym(p, ")"))
          Ok(#(
            ast.PCtor(
              label: name,
              sub: Some(sub),
              span: span_of(state_at(p, start), p),
            ),
            p,
          ))
        }
        False ->
          // A bare capitalized name is a constructor with no
          // argument; anything else binds a variable.
          case starts_uppercase(name) {
            True ->
              Ok(#(
                ast.PCtor(
                  label: name,
                  sub: None,
                  span: span_of(state_at(p, start), p),
                ),
                p,
              ))
            False ->
              Ok(#(ast.PVar(name:, span: span_of(state_at(p, start), p)), p))
          }
      }
    }
    tok ->
      Error(ParseError(
        "expected a pattern, found " <> token_text(tok),
        tok_span(tok),
      ))
  }
}

/// Parse the terminating `|` else arm: `| (_) -> { body }` or
/// `| (name) -> { body }`. The else arm ends the arm list.
fn parse_else_arm(
  p: P,
  acc: List(ast.Arm),
  current: Option(ast.Expr),
) -> Result(#(List(ast.Arm), Option(ast.Expr), P), ParseError) {
  case current {
    Some(_) ->
      Error(ParseError("a match has at most one else arm", tok_span(peek(p))))
    None -> {
      use p <- result.try(expect_sym(p, "|"))
      use #(_binder, p) <- result.try(case at_sym(p, "(") {
        True -> {
          use p <- result.try(expect_sym(p, "("))
          use #(name, p) <- result.try(expect_name(p))
          use p <- result.try(expect_sym(p, ")"))
          Ok(#(Some(name), p))
        }
        False -> Ok(#(None, p))
      })
      use p <- result.try(expect_sym(p, "->"))
      use p <- result.try(expect_sym(p, "{"))
      use #(body, p) <- result.try(parse_expr(p))
      use p <- result.try(expect_sym(p, "}"))
      Ok(#(acc, Some(body), p))
    }
  }
}

fn parse_infix(p: P, min_prec: Int) -> Result(#(ast.Expr, P), ParseError) {
  // The expression's start token, threaded through the precedence
  // climb so each desugared application spans its operands, not
  // the whole file (a span of `0..end` made every byte "inside"
  // the application and broke selection).
  let start = p.pos
  use #(left, p) <- result.try(parse_postfix(p))
  parse_infix_rest(p, min_prec, left, start)
}

fn parse_infix_rest(
  p: P,
  min_prec: Int,
  left: ast.Expr,
  start: Int,
) -> Result(#(ast.Expr, P), ParseError) {
  case infix_decl_at(p) {
    Some(decl) if decl.prec >= min_prec -> {
      let op_span = tok_span(peek(p))
      use #(_op_name, p) <- result.try(expect_name(p))
      let next_min = case ast.infix_right_assoc(decl.kind) {
        True -> decl.prec
        False -> decl.prec + 1
      }
      use #(right, p) <- result.try(parse_infix(p, next_min))
      parse_infix_rest(
        p,
        min_prec,
        ast.Apply(
          func: ast.Var(name: decl.name, span: op_span),
          args: [left, right],
          span: span_of(state_at(p, start), p),
        ),
        start,
      )
    }
    _ -> Ok(#(left, p))
  }
}

fn infix_decl_at(p: P) -> Option(ast.InfixDecl) {
  case peek(p) {
    lexer.Ident(name, _) -> {
      let found = list.find(p.ops, fn(decl) { decl.name == name })
      case found {
        Ok(decl) -> Some(decl)
        Error(_) -> None
      }
    }
    _ -> None
  }
}

fn first_byte(name: String) -> Int {
  case bit_array.from_string(name) {
    <<c, _rest:bytes>> -> c
    <<>> -> 0
    _ -> 0
  }
}

fn starts_uppercase(name: String) -> Bool {
  first_byte(name) >= 65 && first_byte(name) <= 90
}

fn parse_postfix(p: P) -> Result(#(ast.Expr, P), ParseError) {
  use #(expr, p) <- result.try(parse_atom(p))
  parse_postfix_rest(p, expr)
}

fn parse_postfix_rest(
  p: P,
  expr: ast.Expr,
) -> Result(#(ast.Expr, P), ParseError) {
  // `Decl.Ctor` / `Decl.Ctor(arg)` — a bare constructor name followed
  // by `.` and another uppercase name is a qualified constructor,
  // not a field selection. Fold it into one CtorLit so the checker
  // can resolve it against its declaration; case arms stay bare.
  case is_qualified_ctor_head(p, expr) {
    True ->
      case expr {
        ast.CtorLit(label:, span:, ..) -> parse_qualified_ctor(p, label, span)
        _ -> parse_postfix_dot(p, expr)
      }
    False -> parse_postfix_dot(p, expr)
  }
}

/// True when a bare constructor literal is followed by `.` and an
/// uppercase name — a qualified `Decl.Ctor`, not a field selection.
fn is_qualified_ctor_head(p: P, expr: ast.Expr) -> Bool {
  case expr {
    ast.CtorLit(arg: None, label:, ..) -> {
      case string.contains(label, ".") {
        True -> False
        False ->
          case list.drop(p.tokens, p.pos) {
            [lexer.Sym(".", _), lexer.Ident(field, _), ..] ->
              starts_uppercase(field)
            _ -> False
          }
      }
    }
    _ -> False
  }
}

fn parse_qualified_ctor(
  p: P,
  decl: String,
  span: ast.Span,
) -> Result(#(ast.Expr, P), ParseError) {
  // The decl ident was already consumed by parse_atom; p is at `.`.
  use p <- result.try(expect_sym(p, "."))
  use #(field, p) <- result.try(expect_name(p))
  let label = decl <> "." <> field
  case at_sym(p, "(") {
    False -> Ok(#(ast.CtorLit(label:, arg: None, span:), p))
    True -> {
      use p <- result.try(expect_sym(p, "("))
      use #(args, p) <- result.try(parse_call_args(p, []))
      use p <- result.try(expect_sym(p, ")"))
      case args {
        [] -> Ok(#(ast.CtorLit(label:, arg: None, span:), p))
        [arg] -> Ok(#(ast.CtorLit(label:, arg: Some(arg), span:), p))
        _ ->
          Error(ParseError(
            "constructor " <> label <> " takes at most one argument",
            span,
          ))
      }
    }
  }
}

fn parse_postfix_dot(
  p: P,
  expr: ast.Expr,
) -> Result(#(ast.Expr, P), ParseError) {
  case peek(p) {
    lexer.Sym(".", _) -> {
      use p <- result.try(expect_sym(p, "."))
      use #(field, p) <- result.try(expect_name(p))
      parse_postfix_rest(p, ast.Select(expr:, field:, span: ast.span(0, p.pos)))
    }
    lexer.Sym("(", _) -> {
      use p <- result.try(expect_sym(p, "("))
      use #(args, p) <- result.try(parse_call_args(p, []))
      use p <- result.try(expect_sym(p, ")"))
      parse_postfix_rest(
        p,
        ast.Apply(func: expr, args:, span: ast.span(0, p.pos)),
      )
    }
    _ -> Ok(#(expr, p))
  }
}

fn parse_call_args(
  p: P,
  acc: List(ast.Expr),
) -> Result(#(List(ast.Expr), P), ParseError) {
  case at_sym(p, ")") {
    True -> Ok(#(acc, p))
    False -> {
      use #(arg, p) <- result.try(parse_expr(p))
      let p = case at_sym(p, ",") {
        True -> bump(p)
        False -> p
      }
      parse_call_args(p, list.append(acc, [arg]))
    }
  }
}

fn parse_atom(p: P) -> Result(#(ast.Expr, P), ParseError) {
  case peek(p) {
    lexer.IntLit(v, span:) -> Ok(#(ast.IntLit(v, span:), bump(p)))
    lexer.StrLit(v, span:) -> Ok(#(ast.StrLit(v, span:), bump(p)))
    lexer.Ident("true", span:) -> Ok(#(ast.BoolLit(True, span:), bump(p)))
    lexer.Ident("false", span:) -> Ok(#(ast.BoolLit(False, span:), bump(p)))
    lexer.Ident("unit", span:) -> Ok(#(ast.UnitLit(span:), bump(p)))
    lexer.Ident(name, span:) ->
      case lexer.is_keyword(name) {
        True -> Error(ParseError("unexpected keyword " <> name, span))
        False ->
          case list.drop(p.tokens, p.pos + 1) {
            // A codata literal is `Name { ... }` with a capitalized
            // name; a lowercase identifier followed by `{` is a
            // variable (e.g. the scrutinee of `case a { ... }`).
            [lexer.Sym("{", _), ..] ->
              case starts_uppercase(name) {
                True -> parse_codata_literal(p, name)
                False -> Ok(#(ast.Var(name:, span:), bump(p)))
              }
            [lexer.Sym("(", _), ..] ->
              case starts_uppercase(name) {
                True -> {
                  use p <- result.try(expect_sym(bump(p), "("))
                  use #(args, p) <- result.try(parse_call_args(p, []))
                  use p <- result.try(expect_sym(p, ")"))
                  case args {
                    [] -> Ok(#(ast.CtorLit(label: name, arg: None, span:), p))
                    [arg] ->
                      Ok(#(ast.CtorLit(label: name, arg: Some(arg), span:), p))
                    _ ->
                      Error(ParseError(
                        "constructor " <> name <> " takes at most one argument",
                        span,
                      ))
                  }
                }
                False -> Ok(#(ast.Var(name:, span:), bump(p)))
              }
            _ ->
              case starts_uppercase(name) {
                True ->
                  Ok(#(ast.CtorLit(label: name, arg: None, span:), bump(p)))
                False -> Ok(#(ast.Var(name:, span:), bump(p)))
              }
          }
      }
    lexer.Sym("#", _) -> {
      use p <- result.try(expect_sym(p, "#"))
      case peek(p) {
        lexer.Ident(cid, span:) -> Ok(#(ast.ContentRef(cid:, span:), bump(p)))
        tok -> Error(ParseError("expected a CID after '# '", tok_span(tok)))
      }
    }
    lexer.Sym("(", _) -> {
      use p <- result.try(expect_sym(p, "("))
      use #(expr, p) <- result.try(parse_expr(p))
      use p <- result.try(expect_sym(p, ")"))
      Ok(#(expr, p))
    }
    lexer.Sym("!", _) -> {
      use p <- result.try(expect_sym(p, "!"))
      use #(name, p) <- result.try(expect_name(p))
      use p <- result.try(expect_sym(p, "("))
      use #(args, p) <- result.try(parse_call_args(p, []))
      use p <- result.try(expect_sym(p, ")"))
      Ok(#(ast.Builtin(name:, args:, span: ast.span(0, p.pos)), p))
    }
    lexer.Sym("[", _) -> parse_list_literal(p)
    lexer.Sym("{", _) -> parse_record_or_codata(p)
    tok -> Error(ParseError("unexpected " <> token_text(tok), tok_span(tok)))
  }
}

fn parse_codata_literal(
  p: P,
  name: String,
) -> Result(#(ast.Expr, P), ParseError) {
  let start = p.pos
  let p = bump(p)
  use p <- result.try(expect_sym(p, "{"))
  use #(methods, p) <- result.try(parse_codata_methods(p, []))
  use p <- result.try(expect_sym(p, "}"))
  Ok(#(ast.CodataLit(name:, methods:, span: span_of(state_at(p, start), p)), p))
}

fn parse_record_or_codata(p: P) -> Result(#(ast.Expr, P), ParseError) {
  // A bare `{ ... }` is a record literal, possibly an update with a
  // trailing `..base`. Codata values are written `Name { m = ... }`
  // and are handled in parse_atom.
  let start = p.pos
  use p <- result.try(expect_sym(p, "{"))
  use #(fields, spread, p) <- result.try(parse_record_fields(p, []))
  use p <- result.try(expect_sym(p, "}"))
  case spread {
    Some(base) ->
      Ok(#(
        ast.RecordUpdate(fields:, base:, span: span_of(state_at(p, start), p)),
        p,
      ))
    None ->
      Ok(#(ast.RecordLit(fields:, span: span_of(state_at(p, start), p)), p))
  }
}

fn parse_list_literal(p: P) -> Result(#(ast.Expr, P), ParseError) {
  let start = p.pos
  use p <- result.try(expect_sym(p, "["))
  use #(elements, p) <- result.try(parse_list_elements(p, []))
  use p <- result.try(expect_sym(p, "]"))
  Ok(#(ast.ListLit(elements:, span: span_of(state_at(p, start), p)), p))
}

fn parse_list_elements(
  p: P,
  acc: List(ast.ListElem),
) -> Result(#(List(ast.ListElem), P), ParseError) {
  case at_sym(p, "]") {
    True -> Ok(#(acc, p))
    False -> {
      use #(elem, p) <- result.try(case at_sym(p, "..") {
        True -> {
          use p <- result.try(expect_sym(p, ".."))
          use #(expr, p) <- result.try(parse_expr(p))
          case at_sym(p, ",") {
            True ->
              Error(ParseError(
                "a list spread must be the last element",
                tok_span(peek(p)),
              ))
            False -> Ok(#(ast.Spread(expr:), p))
          }
        }
        False -> {
          use #(expr, p) <- result.try(parse_expr(p))
          Ok(#(ast.Elem(expr:), p))
        }
      })
      let p = case at_sym(p, ",") {
        True -> bump(p)
        False -> p
      }
      parse_list_elements(p, list.append(acc, [elem]))
    }
  }
}

fn parse_codata_methods(
  p: P,
  acc: List(#(String, ast.Expr)),
) -> Result(#(List(#(String, ast.Expr)), P), ParseError) {
  case at_sym(p, "}") {
    True -> Ok(#(acc, p))
    False -> {
      use #(name, p) <- result.try(expect_name(p))
      use p <- result.try(expect_sym(p, "="))
      use #(value, p) <- result.try(parse_expr(p))
      let p = case at_sym(p, ",") {
        True -> bump(p)
        False -> p
      }
      parse_codata_methods(p, list.append(acc, [#(name, value)]))
    }
  }
}

/// Returns the fields, the optional trailing `..base` spread, and
/// the parser state. A bare field name is shorthand for
/// `name: name`.
fn parse_record_fields(
  p: P,
  acc: List(#(String, ast.Expr)),
) -> Result(#(List(#(String, ast.Expr)), Option(ast.Expr), P), ParseError) {
  case at_sym(p, "}") {
    True -> Ok(#(acc, None, p))
    False ->
      case at_sym(p, "..") {
        True -> {
          use p <- result.try(expect_sym(p, ".."))
          use #(base, p) <- result.try(parse_expr(p))
          case at_sym(p, ",") {
            True ->
              Error(ParseError(
                "a record spread must be the last field",
                tok_span(peek(p)),
              ))
            False ->
              case acc {
                [] ->
                  Error(ParseError(
                    "a record update needs at least one field assignment",
                    tok_span(peek(p)),
                  ))
                _ -> Ok(#(acc, Some(base), p))
              }
          }
        }
        False -> {
          use #(name, p) <- result.try(expect_name(p))
          use #(value, p) <- result.try(case at_sym(p, ":") {
            True -> {
              use p <- result.try(expect_sym(p, ":"))
              use #(v, p) <- result.try(parse_expr(p))
              Ok(#(v, p))
            }
            False -> Ok(#(ast.Var(name:, span: ast.span(0, p.pos)), p))
          })
          let p = case at_sym(p, ",") {
            True -> bump(p)
            False -> p
          }
          parse_record_fields(p, list.append(acc, [#(name, value)]))
        }
      }
  }
}
