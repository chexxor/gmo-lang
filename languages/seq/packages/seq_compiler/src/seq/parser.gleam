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

type P {
  P(tokens: List(lexer.Token), pos: Int)
}

pub fn parse(source: String) -> Result(ast.Program, String) {
  use tokens <- result.try(
    lexer.tokenize(source)
    |> result.map_error(fn(e) { e.message <> " at " <> span_text(e.span) }),
  )
  let p = P(tokens:, pos: 0)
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

fn do_parse(p: P) -> Result(#(ast.Program, P), ParseError) {
  use #(decls, p) <- result.try(parse_decls(p, []))
  use #(main, p) <- result.try(parse_expr(p))
  Ok(#(ast.Program(decls:, main:), p))
}

fn parse_decls(
  p: P,
  acc: List(ast.Decl),
) -> Result(#(List(ast.Decl), P), ParseError) {
  case peek(p) {
    lexer.Ident(kw, _) if kw == "data" -> {
      use #(decl, p) <- result.try(parse_data_decl(bump(p)))
      parse_decls(p, list.append(acc, [decl]))
    }
    lexer.Ident(kw, _) if kw == "codata" -> {
      use #(decl, p) <- result.try(parse_codata_decl(bump(p)))
      parse_decls(p, list.append(acc, [decl]))
    }
    lexer.Ident(kw, _) if kw == "macro" -> {
      use #(decl, p) <- result.try(parse_macro_decl(bump(p)))
      parse_decls(p, list.append(acc, [decl]))
    }
    lexer.Ident(kw, _) if kw == "instance" -> {
      use #(decl, p) <- result.try(parse_instance_decl(bump(p)))
      parse_decls(p, list.append(acc, [decl]))
    }
    lexer.Ident(kw, _) if kw == "foreign" -> {
      use #(decl, p) <- result.try(parse_foreign_decl(bump(p)))
      parse_decls(p, list.append(acc, [decl]))
    }
    lexer.Ident(kw, _) if kw == "host" -> {
      use #(decl, p) <- result.try(parse_host_decl(bump(p)))
      parse_decls(p, list.append(acc, [decl]))
    }
    _ -> Ok(#(acc, p))
  }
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
  Ok(#(
    ast.ForeignDecl(name:, span: span_of(P(tokens: p.tokens, pos: start), p)),
    p,
  ))
}

fn parse_host_decl(p: P) -> Result(#(ast.Decl, P), ParseError) {
  let start = p.pos
  use #(name, p) <- result.try(expect_name(p))
  use p <- result.try(expect_sym(p, "{"))
  use #(methods, p) <- result.try(parse_methods(p, []))
  use p <- result.try(expect_sym(p, "}"))
  Ok(#(
    ast.HostDecl(
      name:,
      methods:,
      span: span_of(P(tokens: p.tokens, pos: start), p),
    ),
    p,
  ))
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
      span: span_of(P(tokens: p.tokens, pos: start), p),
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
    False -> {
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
    tok ->
      Error(ParseError(
        "expected a type, found " <> token_text(tok),
        tok_span(tok),
      ))
  }
}

fn parse_expr(p: P) -> Result(#(ast.Expr, P), ParseError) {
  case peek(p) {
    lexer.Ident(kw, _) if kw == "fn" -> parse_fn(bump(p))
    lexer.Ident(kw, _) if kw == "let" -> parse_let(bump(p))
    lexer.Ident(kw, _) if kw == "if" -> parse_if(bump(p))
    lexer.Ident(kw, _) if kw == "case" -> parse_case(bump(p))
    lexer.Ident(kw, _) if kw == "with" -> parse_with(bump(p))
    _ -> parse_binop(p, 0)
  }
}

fn parse_fn(p: P) -> Result(#(ast.Expr, P), ParseError) {
  // fn [name]<T>(params): Ret { body }
  let start = p.pos
  // Current token is what follows `fn`: an identifier means a named
  // function; `(` or `<` means anonymous / generic-typed params follow.
  let has_name = case peek(p) {
    lexer.Sym("(", _) -> False
    lexer.Sym("<", _) -> False
    lexer.Ident(_, _) -> True
    _ -> False
  }
  use #(name, p) <- result.try(case has_name {
    True -> result.map(expect_name(p), fn(r) { #(Some(r.0), r.1) })
    False -> Ok(#(None, p))
  })
  use #(tparams, p) <- result.try(parse_type_params(p))
  use p <- result.try(expect_sym(p, "("))
  use #(params, p) <- result.try(parse_params(p, []))
  use p <- result.try(expect_sym(p, ")"))
  use p <- result.try(expect_sym(p, ":"))
  use #(ret, p) <- result.try(parse_ty(p))
  use p <- result.try(expect_sym(p, "{"))
  use #(body, p) <- result.try(parse_expr(p))
  use p <- result.try(expect_sym(p, "}"))
  Ok(#(
    ast.Fn(
      name:,
      tparams:,
      params:,
      ret:,
      body:,
      span: span_of(P(tokens: p.tokens, pos: start), p),
    ),
    p,
  ))
}

fn parse_let(p: P) -> Result(#(ast.Expr, P), ParseError) {
  let start = p.pos
  let #(linear, p) = case at_ident(p, "linear") {
    True -> #(True, bump(p))
    False -> #(False, p)
  }
  use #(name, p) <- result.try(expect_name(p))
  use p <- result.try(expect_sym(p, ":"))
  use #(ty, p) <- result.try(parse_ty(p))
  use p <- result.try(expect_sym(p, "="))
  use #(value, p) <- result.try(parse_expr(p))
  use p <- result.try(expect_sym(p, ";"))
  use #(body, p) <- result.try(parse_expr(p))
  Ok(#(
    ast.Let(
      name:,
      linear:,
      ty:,
      value:,
      body:,
      span: span_of(P(tokens: p.tokens, pos: start), p),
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
  Ok(#(
    ast.If(
      cond:,
      then:,
      else_:,
      span: span_of(P(tokens: p.tokens, pos: start), p),
    ),
    p,
  ))
}

fn parse_case(p: P) -> Result(#(ast.Expr, P), ParseError) {
  let start = p.pos
  use #(scrut, p) <- result.try(parse_expr(p))
  use p <- result.try(expect_sym(p, "{"))
  use #(arms, p) <- result.try(parse_arms(p, []))
  use p <- result.try(expect_sym(p, "}"))
  Ok(#(
    ast.Case(scrut:, arms:, span: span_of(P(tokens: p.tokens, pos: start), p)),
    p,
  ))
}

fn parse_arms(
  p: P,
  acc: List(ast.Arm),
) -> Result(#(List(ast.Arm), P), ParseError) {
  case at_sym(p, "}") {
    True -> Ok(#(acc, p))
    False -> {
      use #(label, p) <- result.try(expect_name(p))
      use #(binder, p) <- result.try(case at_sym(p, "(") {
        True -> {
          use p <- result.try(expect_sym(p, "("))
          use #(name, p) <- result.try(expect_name(p))
          use p <- result.try(expect_sym(p, ")"))
          Ok(#(Some(name), p))
        }
        False -> Ok(#(None, p))
      })
      use p <- result.try(expect_sym(p, "=>"))
      use #(body, p) <- result.try(parse_expr(p))
      let p = case at_sym(p, ",") {
        True -> bump(p)
        False -> p
      }
      parse_arms(p, list.append(acc, [ast.Arm(label:, binder:, body:)]))
    }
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
      span: span_of(P(tokens: p.tokens, pos: start), p),
    ),
    p,
  ))
}

const prec = [0, 1, 2, 3, 4]

fn parse_binop(p: P, level: Int) -> Result(#(ast.Expr, P), ParseError) {
  case level >= list.length(prec) {
    True -> parse_postfix(p)
    False -> {
      use #(left, p) <- result.try(parse_binop(p, level + 1))
      parse_binop_rest(p, level, left)
    }
  }
}

fn parse_binop_rest(
  p: P,
  level: Int,
  left: ast.Expr,
) -> Result(#(ast.Expr, P), ParseError) {
  case binop_for_level(p, level) {
    Some(op) -> {
      use p <- result.try(expect_sym(p, op_symbol(op)))
      use #(right, p) <- result.try(parse_binop(p, level + 1))
      let end = p.pos
      parse_binop_rest(
        p,
        level,
        ast.Bin(op:, left:, right:, span: ast.span(0, end)),
      )
    }
    None -> Ok(#(left, p))
  }
}

fn binop_for_level(p: P, level: Int) -> Option(ast.BinOp) {
  case level {
    0 ->
      case peek(p) {
        lexer.Sym("==", _) -> Some(ast.Eq)
        _ -> None
      }
    1 ->
      case peek(p) {
        lexer.Sym("<", _) -> Some(ast.Lt)
        _ -> None
      }
    2 ->
      case peek(p) {
        lexer.Sym("<>", _) -> Some(ast.Concat)
        _ -> None
      }
    3 ->
      case peek(p) {
        lexer.Sym("-", _) -> Some(ast.Sub)
        _ -> None
      }
    _ ->
      case peek(p) {
        lexer.Sym("+", _) -> Some(ast.Add)
        lexer.Sym("*", _) -> Some(ast.Mul)
        _ -> None
      }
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

fn op_symbol(op: ast.BinOp) -> String {
  case op {
    ast.Add -> "+"
    ast.Sub -> "-"
    ast.Mul -> "*"
    ast.Lt -> "<"
    ast.Eq -> "=="
    ast.Concat -> "<>"
  }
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
    lexer.Sym("(", _) -> {
      use p <- result.try(expect_sym(p, "("))
      use #(expr, p) <- result.try(parse_expr(p))
      use p <- result.try(expect_sym(p, ")"))
      Ok(#(expr, p))
    }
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
  Ok(#(
    ast.CodataLit(
      name:,
      methods:,
      span: span_of(P(tokens: p.tokens, pos: start), p),
    ),
    p,
  ))
}

fn parse_record_or_codata(p: P) -> Result(#(ast.Expr, P), ParseError) {
  // A bare `{ ... }` is a record literal. Codata values are written
  // `Name { m = ..., ... }` and are handled in parse_atom.
  let start = p.pos
  use p <- result.try(expect_sym(p, "{"))
  use #(fields, p) <- result.try(parse_record_fields(p, []))
  use p <- result.try(expect_sym(p, "}"))
  Ok(#(
    ast.RecordLit(fields:, span: span_of(P(tokens: p.tokens, pos: start), p)),
    p,
  ))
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

fn parse_record_fields(
  p: P,
  acc: List(#(String, ast.Expr)),
) -> Result(#(List(#(String, ast.Expr)), P), ParseError) {
  case at_sym(p, "}") {
    True -> Ok(#(acc, p))
    False -> {
      use #(name, p) <- result.try(expect_name(p))
      use p <- result.try(expect_sym(p, ":"))
      use #(value, p) <- result.try(parse_expr(p))
      let p = case at_sym(p, ",") {
        True -> bump(p)
        False -> p
      }
      parse_record_fields(p, list.append(acc, [#(name, value)]))
    }
  }
}
