import flux/ast
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string

/// Lexer + recursive-descent parser for flux surface syntax.
/// The grammar (informal), aligned with EYG/GMO surface forms:
///
///     program := decl* expr
///     decl    := `let` name ('[' names ']')? '=' '(' params ')' ':' ty?
///                ('\\' '{' effs '}')? '->' '{' expr '}'
///              | `let infix` prec name '=' target
///              | `data` Name ('[' names ']')? '{' Ctor ('(' tys ')')? ',' ... '}'
///              | `eff` Name '{' `def` op '(' params ')' ':' ty ... '}'
///              | `class` Name ('[' names ']')? '{' `def` m '(' params ')' ':' ty ... '}'
///              | `instance` Name '[' ty ']' '{' m '=' expr ... '}'
///     expr    := `let` x '=' e ';' e
///              | `if` e `then` e `else` e
///              | `match` e '{' pat '->' '{' e '}' ('|' pat '->' '{' e '}')* '}'
///              | `handle` e `with` '{' op '(' x ',' k ')' '->' '{' e '}' ... '}'
///              | '(' ident (',' ident)* ')' '->' '{' e '}'   - arrow function
///              | record '{' field ':' e ... (',' '..' e)? '}'
///              | binary: postfix (infix-op postfix)* - operators come
///                from `let infix` declarations only
///              | postfix: atom ('.' ident | '(' args ')')*
///     atom    := int | string | `true` | `false` | `()` | ident | Ctor
///              | Ctor '(' args ')' | '[' exprs ']' | '(' expr (',' expr)? ')'
///              | '!' ident '(' args ')' | '(' expr ')'
///     // line comments; multi-char symbols: `=>` `..` `->`
///
/// Top-level `let name = (params) -> { body }` is a function
/// declaration (the old `def ... = body`); a top-level `let` whose
/// right-hand side is not an arrow falls back to an expression.
/// Zero-parameter functions write `(_)` for the parameter list.
pub type Token {
  Word(String)
  IntTok(Int)
  StrTok(String)
  Sym(String)
}

pub type LexError {
  LexError(message: String)
}

pub fn lex(source: String) -> Result(List(Token), LexError) {
  do_lex(string.to_graphemes(source), [])
}

fn do_lex(
  chars: List(String),
  acc: List(Token),
) -> Result(List(Token), LexError) {
  case chars {
    [] -> Ok(list.reverse(acc))
    [" ", ..rest] | ["\n", ..rest] | ["\t", ..rest] | ["\r", ..rest] ->
      do_lex(rest, acc)
    ["/", "/", ..rest] -> do_lex(drop_comment(rest), acc)
    [c, ..rest] ->
      case lex_char(c) {
        IntStart -> {
          let #(digits, rest2) = take_while(rest, is_digit)
          case int.parse(c <> string.concat(digits)) {
            Ok(n) -> do_lex(rest2, [IntTok(n), ..acc])
            Error(_) -> Error(LexError("bad integer literal"))
          }
        }
        WordStart -> {
          let #(word, rest2) = take_while(rest, is_word_char)
          do_lex(rest2, [Word(c <> string.concat(word)), ..acc])
        }
        SymStart -> {
          // Only `=>`, `..` and `->` are multi-character symbols;
          // everything else is a single character, so `}.w`
          // lexes as `}`, `.`, `w` rather than `}.`, `w`.
          case c, rest {
            "=", [">", ..tail] -> do_lex(tail, [Sym("=>"), ..acc])
            ".", [".", ..tail] -> do_lex(tail, [Sym(".."), ..acc])
            "-", [">", ..tail] -> do_lex(tail, [Sym("->"), ..acc])
            _, _ -> do_lex(rest, [Sym(c), ..acc])
          }
        }
        StringStart -> {
          let #(content, rest2) = take_string(rest, "")
          do_lex(rest2, [StrTok(content), ..acc])
        }
        Bad -> Error(LexError("unexpected character: " <> c))
      }
  }
}

pub type CharKind {
  IntStart
  WordStart
  SymStart
  StringStart
  Bad
}

fn lex_char(c: String) -> CharKind {
  case c {
    "\"" -> StringStart
    _ ->
      case is_digit(c), is_word_start(c), is_sym(c) {
        True, _, _ -> IntStart
        _, True, _ -> WordStart
        _, _, True -> SymStart
        _, _, _ -> Bad
      }
  }
}

fn drop_comment(chars: List(String)) -> List(String) {
  case chars {
    ["\n", ..rest] -> rest
    [] -> []
    [_, ..rest] -> drop_comment(rest)
  }
}

fn take_string(chars: List(String), acc: String) -> #(String, List(String)) {
  case chars {
    ["\"", ..rest] -> #(acc, rest)
    [] -> #(acc, [])
    [c, ..rest] -> take_string(rest, acc <> c)
  }
}

fn take_while(
  chars: List(String),
  pred: fn(String) -> Bool,
) -> #(List(String), List(String)) {
  case chars {
    [c, ..rest] ->
      case pred(c) {
        True -> {
          let #(taken, rest2) = take_while(rest, pred)
          #([c, ..taken], rest2)
        }
        False -> #([], chars)
      }
    [] -> #([], [])
  }
}

fn is_digit(c: String) -> Bool {
  case c {
    "0" | "1" | "2" | "3" | "4" | "5" | "6" | "7" | "8" | "9" -> True
    _ -> False
  }
}

fn is_word_start(c: String) -> Bool {
  string.contains("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ_", c)
}

fn is_word_char(c: String) -> Bool {
  is_word_start(c) || is_digit(c)
}

fn is_sym(c: String) -> Bool {
  string.contains("{}()[];,=:<>|!\\.+-*/%", c)
}

pub type ParseError {
  ParseError(message: String)
}

pub fn parse(source: String) -> Result(ast.Program, ParseError) {
  case lex(source) {
    Error(LexError(message)) -> Error(ParseError(message))
    Ok(tokens) -> {
      let #(tokens, ctx) = prescan(tokens)
      parse_program(ctx, tokens)
    }
  }
}

/// A GMO-style infix declaration: `let infix 5 plus = int_add`.
/// Desugared in the parser - `a plus b` becomes
/// `!int_add(a, b)` - so lowering never sees infix operators.
/// Precedence: higher binds tighter; same-precedence operators
/// associate left.
pub type InfixDecl {
  InfixDecl(name: String, prec: Int, target: String)
}

/// Parser context gathered by a pre-pass over the token stream:
/// the constructor names declared by `data` (to tell a bare
/// `Nil` from a variable) and the infix operator table.
pub type Ctx {
  Ctx(ctors: List(String), infixes: List(InfixDecl))
}

/// Strip top-level `let infix` declarations from the token stream
/// and collect the names of all `data` constructors.
fn prescan(tokens: List(Token)) -> #(List(Token), Ctx) {
  let #(tokens, infixes) = strip_infix_decls(tokens, 0, [])
  #(tokens, Ctx(ctors: collect_ctors(tokens), infixes: infixes))
}

fn strip_infix_decls(
  tokens: List(Token),
  depth: Int,
  acc: List(InfixDecl),
) -> #(List(Token), List(InfixDecl)) {
  case tokens {
    [] -> #([], list.reverse(acc))
    [
      Word("let"),
      Word("infix"),
      IntTok(prec),
      Word(name),
      Sym("="),
      Word(target),
      ..rest
    ]
      if depth == 0
    -> strip_infix_decls(rest, depth, [InfixDecl(name, prec, target), ..acc])
    [t, ..rest] -> {
      let depth2 = case t {
        Sym("(") | Sym("[") | Sym("{") -> depth + 1
        Sym(")") | Sym("]") | Sym("}") -> depth - 1
        _ -> depth
      }
      let #(tokens2, infixes) = strip_infix_decls(rest, depth2, acc)
      #([t, ..tokens2], infixes)
    }
  }
}

/// Constructor names are the capitalized words at the start of
/// a constructor entry inside a top-level `data` block - that is,
/// preceded by `{` or `,`. Only the name matters; the pre-pass
/// does not care about constructor arguments.
fn collect_ctors(tokens: List(Token)) -> List(String) {
  collect_ctors_mode(tokens, 0, NotInData, "", [])
}

type CtorScan {
  NotInData
  ExpectBrace
  InData(depth: Int)
}

fn collect_ctors_mode(
  tokens: List(Token),
  depth: Int,
  mode: CtorScan,
  prev: String,
  acc: List(String),
) -> List(String) {
  case tokens {
    [] -> list.reverse(acc)
    [Word("data"), ..rest] if depth == 0 && mode == NotInData ->
      collect_ctors_mode(rest, depth, ExpectBrace, "data", acc)
    [Sym("{"), ..rest] -> {
      let depth2 = depth + 1
      let mode2 = case mode {
        ExpectBrace -> InData(1)
        InData(d) -> InData(d + 1)
        NotInData -> NotInData
      }
      collect_ctors_mode(rest, depth2, mode2, "{", acc)
    }
    [Sym("}"), ..rest] -> {
      let depth2 = depth - 1
      let mode2 = case mode {
        InData(1) -> NotInData
        InData(d) -> InData(d - 1)
        _ -> mode
      }
      collect_ctors_mode(rest, depth2, mode2, "}", acc)
    }
    [Word(w), ..rest] -> {
      let acc2 = case mode, prev {
        InData(_), "{" | InData(_), "," ->
          case is_ctor_name(w) {
            True -> [w, ..acc]
            False -> acc
          }
        _, _ -> acc
      }
      collect_ctors_mode(rest, depth, mode, w, acc2)
    }
    [t, ..rest] -> {
      let depth2 = case t {
        Sym("(") | Sym("[") -> depth + 1
        Sym(")") | Sym("]") -> depth - 1
        _ -> depth
      }
      let prev2 = case t {
        Sym(s) -> s
        _ -> ""
      }
      collect_ctors_mode(rest, depth2, mode, prev2, acc)
    }
  }
}

fn err(message: String) -> Result(a, ParseError) {
  Error(ParseError(message))
}

fn expect_sym(
  tokens: List(Token),
  sym: String,
) -> Result(List(Token), ParseError) {
  case tokens {
    [Sym(got), ..rest] if got == sym -> Ok(rest)
    _ -> err("expected '" <> sym <> "'")
  }
}

fn expect_word(
  tokens: List(Token),
  word: String,
) -> Result(List(Token), ParseError) {
  case tokens {
    [Word(got), ..rest] if got == word -> Ok(rest)
    _ -> err("expected '" <> word <> "'")
  }
}

fn take_word(
  tokens: List(Token),
) -> Result(#(String, List(Token)), ParseError) {
  case tokens {
    [Word(w), ..rest] -> Ok(#(w, rest))
    _ -> err("expected an identifier")
  }
}

fn peek_word(tokens: List(Token)) -> Option(String) {
  case tokens {
    [Word(w), ..] -> Some(w)
    _ -> None
  }
}

pub fn parse_program(
  ctx: Ctx,
  tokens: List(Token),
) -> Result(ast.Program, ParseError) {
  parse_decls(ctx, tokens, [])
}

fn parse_decls(
  ctx: Ctx,
  tokens: List(Token),
  acc: List(ast.Decl),
) -> Result(ast.Program, ParseError) {
  case tokens {
    [Sym(";"), ..rest] -> parse_decls(ctx, rest, acc)
    _ -> parse_decls_inner(ctx, tokens, acc)
  }
}

fn parse_decls_inner(
  ctx: Ctx,
  tokens: List(Token),
  acc: List(ast.Decl),
) -> Result(ast.Program, ParseError) {
  case peek_word(tokens) {
    Some("let") ->
      // A top-level `let` with an arrow right-hand side is a
      // function declaration; anything else is the main
      // expression, parsed as an ordinary `let` binding.
      case parse_let_def(ctx, tokens) {
        Ok(#(decl, rest)) -> parse_decls(ctx, rest, [decl, ..acc])
        Error(_) -> parse_main(ctx, tokens, acc)
      }
    Some("data") -> {
      case parse_data(ctx, tokens) {
        Ok(#(decl, rest)) -> parse_decls(ctx, rest, [decl, ..acc])
        Error(e) -> Error(e)
      }
    }
    Some("eff") -> {
      case parse_eff(ctx, tokens) {
        Ok(#(decl, rest)) -> parse_decls(ctx, rest, [decl, ..acc])
        Error(e) -> Error(e)
      }
    }
    Some("class") -> {
      case parse_class(ctx, tokens) {
        Ok(#(decl, rest)) -> parse_decls(ctx, rest, [decl, ..acc])
        Error(e) -> Error(e)
      }
    }
    Some("instance") -> {
      case parse_instance(ctx, tokens) {
        Ok(#(decl, rest)) -> parse_decls(ctx, rest, [decl, ..acc])
        Error(e) -> Error(e)
      }
    }
    Some("constraint") -> {
      case parse_constraint(tokens) {
        Ok(#(decl, rest)) -> parse_decls(ctx, rest, [decl, ..acc])
        Error(e) -> Error(e)
      }
    }
    _ -> parse_main(ctx, tokens, acc)
  }
}

fn parse_main(
  ctx: Ctx,
  tokens: List(Token),
  acc: List(ast.Decl),
) -> Result(ast.Program, ParseError) {
  case parse_expr(ctx, tokens) {
    Ok(#(main, [])) -> Ok(ast.Program(list.reverse(acc), main))
    Ok(#(_, _rest)) -> err("trailing tokens after main expression")
    Error(e) -> Error(e)
  }
}

/// `let name [T] = (params)[: Ret] [\\ {Eff}] -> { body }` - a
/// top-level function declaration. The effect row sits between the
/// parameters and the arrow; `(_)` is the zero-parameter form.
/// The return type is optional - omit it and `flux/infer`
/// infers and generalises it.
fn parse_let_def(
  ctx: Ctx,
  tokens: List(Token),
) -> Result(#(ast.Decl, List(Token)), ParseError) {
  use rest <- result_try(expect_word(tokens, "let"))
  use #(name, rest) <- result_try(take_word(rest))
  // Type parameters are surface-only: IR has no type nodes, so
  // they are parsed and dropped here (polymorphism is erased).
  use #(_type_params, rest) <- result_try(parse_name_brackets(rest))
  use rest <- result_try(expect_sym(rest, "="))
  use #(params, rest) <- result_try(parse_let_params(ctx, rest))
  use #(ret, rest) <- result_try(parse_optional_ret(ctx, rest))
  use #(eff, rest) <- result_try(parse_eff_row(rest))
  use rest <- result_try(expect_sym(rest, "->"))
  use rest <- result_try(expect_sym(rest, "{"))
  use #(body, rest) <- result_try(parse_expr(ctx, rest))
  use rest <- result_try(expect_sym(rest, "}"))
  Ok(#(ast.DefDecl(name, params, ret, eff, body), rest))
}

fn parse_let_params(
  ctx: Ctx,
  tokens: List(Token),
) -> Result(#(List(#(String, ast.Ty)), List(Token)), ParseError) {
  case tokens {
    [Sym("("), Word("_"), Sym(")"), ..rest] -> Ok(#([], rest))
    _ -> parse_params(ctx, tokens)
  }
}

fn parse_optional_ret(
  ctx: Ctx,
  tokens: List(Token),
) -> Result(#(Option(ast.Ty), List(Token)), ParseError) {
  case tokens {
    [Sym(":"), ..rest] -> {
      use #(ret, rest) <- result_try(parse_ty(ctx, rest))
      Ok(#(Some(ret), rest))
    }
    _ -> Ok(#(None, tokens))
  }
}

fn result_try(
  result: Result(a, ParseError),
  cont: fn(a) -> Result(b, ParseError),
) -> Result(b, ParseError) {
  case result {
    Ok(v) -> cont(v)
    Error(e) -> Error(e)
  }
}

fn parse_params(
  ctx: Ctx,
  tokens: List(Token),
) -> Result(#(List(#(String, ast.Ty)), List(Token)), ParseError) {
  use rest <- result_try(expect_sym(tokens, "("))
  case rest {
    [Sym(")"), ..tail] -> Ok(#([], tail))
    _ -> parse_params_rest(ctx, rest, [])
  }
}

fn parse_params_rest(
  ctx: Ctx,
  tokens: List(Token),
  acc: List(#(String, ast.Ty)),
) -> Result(#(List(#(String, ast.Ty)), List(Token)), ParseError) {
  use #(name, rest) <- result_try(take_word(tokens))
  use rest <- result_try(expect_sym(rest, ":"))
  use #(ty, rest) <- result_try(parse_ty(ctx, rest))
  case rest {
    [Sym(","), ..tail] -> parse_params_rest(ctx, tail, [#(name, ty), ..acc])
    [Sym(")"), ..tail] ->
      Ok(#(list.reverse(list.append(acc, [#(name, ty)])), tail))
    _ -> err("expected ',' or ')' in parameter list")
  }
}

fn parse_ty(
  ctx: Ctx,
  tokens: List(Token),
) -> Result(#(ast.Ty, List(Token)), ParseError) {
  case tokens {
    // `{T | pred}` - a liquid-style refinement on a base type.
    [Sym("{"), ..rest] -> {
      use #(base, rest) <- result_try(parse_ty(ctx, rest))
      use rest <- result_try(expect_sym(rest, "|"))
      use #(pred, rest) <- result_try(parse_refinement(ctx, rest))
      use rest <- result_try(expect_sym(rest, "}"))
      Ok(#(ast.TRefined(base, pred), rest))
    }
    [Word("Int"), ..rest] -> Ok(#(ast.TInt, rest))
    [Word("String"), ..rest] -> Ok(#(ast.TStr, rest))
    [Word("Bool"), ..rest] -> Ok(#(ast.TBool, rest))
    [Word("Unit"), ..rest] -> Ok(#(ast.TUnit, rest))
    [Word(w), ..rest] ->
      // Type variables are single uppercase letters (T, A, B);
      // data types are multi-letter capitalized names (Option),
      // optionally applied to bracketed type arguments: List[T].
      case string.length(w) == 1 && is_upper(w) {
        True -> Ok(#(ast.TVar(w), rest))
        False -> parse_ty_args(ctx, w, rest)
      }
    _ -> err("expected a type")
  }
}

/// Bracketed type arguments on a data type name: `List[T]`,
/// `Option[Tree]`; no brackets means no arguments.
fn parse_ty_args(
  ctx: Ctx,
  name: String,
  tokens: List(Token),
) -> Result(#(ast.Ty, List(Token)), ParseError) {
  case tokens {
    [Sym("["), ..rest] -> parse_ty_arg_list(ctx, name, rest, [])
    _ -> Ok(#(ast.TData(name, []), tokens))
  }
}

fn parse_ty_arg_list(
  ctx: Ctx,
  name: String,
  tokens: List(Token),
  acc: List(ast.Ty),
) -> Result(#(ast.Ty, List(Token)), ParseError) {
  use #(ty, rest) <- result_try(parse_ty(ctx, tokens))
  case rest {
    [Sym(","), ..tail] -> parse_ty_arg_list(ctx, name, tail, [ty, ..acc])
    [Sym("]"), ..tail] ->
      Ok(#(ast.TData(name, list.reverse([ty, ..acc])), tail))
    _ -> err("expected ',' or ']' in type arguments")
  }
}

/// Refinement grammar, parsed by precedence climbing. Higher
/// precedence binds tighter; same-precedence operators associate
/// left. Built-in precedences: `||` 1, `&&` 2, comparisons 3,
/// `+ -` 4, `* / %` 5. `let infix` declarations join the same table
/// at their declared precedence - an infix operator whose target is
/// an arithmetic builtin (`int_add`, ...) is usable in
/// refinements, desugaring to the same AST node the symbol would
/// produce.
///
///   unary  := "!" unary | atom
///   atom   := IntTok | StrTok | true | false | "(" pred ")"
///           | word ("(" pred ")")?            - measure call or variable
///           | ("forall" | "exists") word ":" Ty "," pred
/// The parser deliberately accepts the non-fragment operators (`*`,
/// `/`, `%`, quantifiers); `flux/refine` rejects them with a named
/// diagnostic. `&&`/`||` lex as two single `&`/`|` symbols.
fn parse_refinement(
  ctx: Ctx,
  tokens: List(Token),
) -> Result(#(ast.Refinement, List(Token)), ParseError) {
  parse_refine_bp(ctx, tokens, 0)
}

fn parse_refine_bp(
  ctx: Ctx,
  tokens: List(Token),
  min_prec: Int,
) -> Result(#(ast.Refinement, List(Token)), ParseError) {
  use #(left, rest) <- result_try(parse_refine_unary(ctx, tokens))
  parse_refine_bp_rest(ctx, left, rest, min_prec)
}

fn parse_refine_bp_rest(
  ctx: Ctx,
  left: ast.Refinement,
  tokens: List(Token),
  min_prec: Int,
) -> Result(#(ast.Refinement, List(Token)), ParseError) {
  case refine_op(ctx, tokens) {
    Ok(#(prec, make, tail)) if prec > min_prec -> {
      // Right-hand side at the same precedence: with the `>`
      // loop test this keeps tighter operators inside the
      // right operand and same-precedence ones left-associative.
      use #(right, rest) <- result_try(parse_refine_bp(ctx, tail, prec))
      parse_refine_bp_rest(ctx, make(left, right), rest, min_prec)
    }
    _ -> Ok(#(left, tokens))
  }
}

type RefineOp =
  fn(ast.Refinement, ast.Refinement) -> ast.Refinement

fn refine_op(
  ctx: Ctx,
  tokens: List(Token),
) -> Result(#(Int, RefineOp, List(Token)), Nil) {
  case tokens {
    [Sym("|"), Sym("|"), ..rest] -> Ok(#(1, ast.ROr, rest))
    [Sym("&"), Sym("&"), ..rest] -> Ok(#(2, ast.RAnd, rest))
    [Sym("<"), Sym("="), ..rest] ->
      Ok(#(3, fn(a, b) { ast.RCmp("<=", a, b) }, rest))
    [Sym(">"), Sym("="), ..rest] ->
      Ok(#(3, fn(a, b) { ast.RCmp(">=", a, b) }, rest))
    [Sym("="), Sym("="), ..rest] ->
      Ok(#(3, fn(a, b) { ast.RCmp("==", a, b) }, rest))
    [Sym("!"), Sym("="), ..rest] ->
      Ok(#(3, fn(a, b) { ast.RCmp("!=", a, b) }, rest))
    [Sym("<"), ..rest] -> Ok(#(3, fn(a, b) { ast.RCmp("<", a, b) }, rest))
    [Sym(">"), ..rest] -> Ok(#(3, fn(a, b) { ast.RCmp(">", a, b) }, rest))
    [Sym("+"), ..rest] -> Ok(#(4, ast.RAdd, rest))
    [Sym("-"), ..rest] -> Ok(#(4, ast.RSub, rest))
    [Sym("*"), ..rest] -> Ok(#(5, ast.RMul, rest))
    [Sym("/"), ..rest] -> Ok(#(5, ast.RDiv, rest))
    [Sym("%"), ..rest] -> Ok(#(5, ast.RMod, rest))
    [Word(name), ..rest] ->
      case list.find(ctx.infixes, fn(d) { d.name == name }) {
        Ok(decl) ->
          case infix_to_refine_op(decl.target) {
            Some(make) -> Ok(#(decl.prec, make, rest))
            None -> Error(Nil)
          }
        Error(_) -> Error(Nil)
      }
    _ -> Error(Nil)
  }
}

fn infix_to_refine_op(target: String) -> Option(RefineOp) {
  case target {
    "int_add" -> Some(ast.RAdd)
    "int_subtract" | "int_sub" -> Some(ast.RSub)
    "int_multiply" | "int_mul" -> Some(ast.RMul)
    "int_div" -> Some(ast.RDiv)
    "int_mod" -> Some(ast.RMod)
    _ -> None
  }
}

fn parse_refine_unary(
  ctx: Ctx,
  tokens: List(Token),
) -> Result(#(ast.Refinement, List(Token)), ParseError) {
  case tokens {
    [Sym("!"), ..rest] -> {
      use #(inner, rest) <- result_try(parse_refine_unary(ctx, rest))
      Ok(#(ast.RNot(inner), rest))
    }
    _ -> parse_refine_atom(ctx, tokens)
  }
}

fn parse_refine_atom(
  ctx: Ctx,
  tokens: List(Token),
) -> Result(#(ast.Refinement, List(Token)), ParseError) {
  case tokens {
    [IntTok(n), ..rest] -> Ok(#(ast.RLit(n), rest))
    [StrTok(s), ..rest] -> Ok(#(ast.RStr(s), rest))
    [Word("true"), ..rest] -> Ok(#(ast.RBool(True), rest))
    [Word("false"), ..rest] -> Ok(#(ast.RBool(False), rest))
    [Word("forall"), ..rest] | [Word("exists"), ..rest] -> {
      let quant = case tokens {
        [Word(q), ..] -> q
        _ -> "forall"
      }
      use #(var, rest) <- result_try(take_word(rest))
      use rest <- result_try(expect_sym(rest, ":"))
      use #(ty, rest) <- result_try(parse_ty(ctx, rest))
      use rest <- result_try(expect_sym(rest, ","))
      use #(body, rest) <- result_try(parse_refinement(ctx, rest))
      Ok(#(ast.RQuant(quant, var, ty, body), rest))
    }
    [Sym("("), ..rest] -> {
      use #(inner, rest) <- result_try(parse_refinement(ctx, rest))
      use rest <- result_try(expect_sym(rest, ")"))
      Ok(#(inner, rest))
    }
    [Word(w), ..rest] ->
      case rest {
        // `len(x)` - a structural measure call.
        [Sym("("), ..tail] -> {
          use #(arg, rest) <- result_try(parse_refinement(ctx, tail))
          use rest <- result_try(expect_sym(rest, ")"))
          Ok(#(ast.RMeasure(w, arg), rest))
        }
        _ -> Ok(#(ast.RVar(w), rest))
      }
    _ -> err("expected a refinement term")
  }
}

fn parse_eff_row(
  tokens: List(Token),
) -> Result(#(List(String), List(Token)), ParseError) {
  case tokens {
    [Sym("\\"), Sym("{"), ..rest] -> parse_eff_row_rest(rest, [])
    _ -> Ok(#([], tokens))
  }
}

fn parse_eff_row_rest(
  tokens: List(Token),
  acc: List(String),
) -> Result(#(List(String), List(Token)), ParseError) {
  use #(name, rest) <- result_try(take_word(tokens))
  case rest {
    [Sym(","), ..tail] -> parse_eff_row_rest(tail, [name, ..acc])
    [Sym("}"), ..tail] -> Ok(#(list.reverse([name, ..acc]), tail))
    _ -> err("expected ',' or '}' in effect row")
  }
}

fn parse_data(
  ctx: Ctx,
  tokens: List(Token),
) -> Result(#(ast.Decl, List(Token)), ParseError) {
  use rest <- result_try(expect_word(tokens, "data"))
  use #(name, rest) <- result_try(take_word(rest))
  use #(params, rest) <- result_try(parse_name_brackets(rest))
  use rest <- result_try(expect_sym(rest, "{"))
  use #(ctors, rest) <- result_try(parse_ctors(ctx, rest, []))
  Ok(#(ast.DataDecl(name, params, list.reverse(ctors)), rest))
}

fn parse_name_brackets(
  tokens: List(Token),
) -> Result(#(List(String), List(Token)), ParseError) {
  case tokens {
    [Sym("["), ..rest] -> parse_name_list(rest, [])
    _ -> Ok(#([], tokens))
  }
}

fn parse_name_list(
  tokens: List(Token),
  acc: List(String),
) -> Result(#(List(String), List(Token)), ParseError) {
  use #(name, rest) <- result_try(take_word(tokens))
  case rest {
    [Sym(","), ..tail] -> parse_name_list(tail, [name, ..acc])
    [Sym("]"), ..tail] -> Ok(#(list.reverse([name, ..acc]), tail))
    _ -> err("expected ',' or ']'")
  }
}

fn parse_ctors(
  ctx: Ctx,
  tokens: List(Token),
  acc: List(#(String, List(ast.Ty))),
) -> Result(#(List(#(String, List(ast.Ty))), List(Token)), ParseError) {
  case tokens {
    [Sym("}"), ..rest] -> Ok(#(acc, rest))
    _ -> {
      use #(name, rest) <- result_try(take_word(tokens))
      use #(tys, rest) <- result_try(parse_ty_brackets(ctx, rest))
      case rest {
        [Sym(","), ..tail] -> parse_ctors(ctx, tail, [#(name, tys), ..acc])
        _ -> parse_ctors(ctx, rest, [#(name, tys), ..acc])
      }
    }
  }
}

fn parse_ty_brackets(
  ctx: Ctx,
  tokens: List(Token),
) -> Result(#(List(ast.Ty), List(Token)), ParseError) {
  case tokens {
    [Sym("("), ..rest] -> parse_ty_list(ctx, rest, [])
    _ -> Ok(#([], tokens))
  }
}

fn parse_ty_list(
  ctx: Ctx,
  tokens: List(Token),
  acc: List(ast.Ty),
) -> Result(#(List(ast.Ty), List(Token)), ParseError) {
  case tokens {
    [Sym(")"), ..rest] -> Ok(#(list.reverse(acc), rest))
    _ -> parse_ty_list_inner(ctx, tokens, acc)
  }
}

fn parse_ty_list_inner(
  ctx: Ctx,
  tokens: List(Token),
  acc: List(ast.Ty),
) -> Result(#(List(ast.Ty), List(Token)), ParseError) {
  use #(ty, rest) <- result_try(parse_ty(ctx, tokens))
  case rest {
    [Sym(","), ..tail] -> parse_ty_list(ctx, tail, [ty, ..acc])
    [Sym(")"), ..tail] -> Ok(#(list.reverse([ty, ..acc]), tail))
    _ -> err("expected ',' or ')' in type list")
  }
}

fn parse_eff(
  ctx: Ctx,
  tokens: List(Token),
) -> Result(#(ast.Decl, List(Token)), ParseError) {
  use rest <- result_try(expect_word(tokens, "eff"))
  use #(name, rest) <- result_try(take_word(rest))
  use rest <- result_try(expect_sym(rest, "{"))
  use #(ops, rest) <- result_try(parse_eff_ops(ctx, rest, []))
  Ok(#(ast.EffDecl(name, list.reverse(ops)), rest))
}

fn parse_eff_ops(
  ctx: Ctx,
  tokens: List(Token),
  acc: List(#(String, List(#(String, ast.Ty)), ast.Ty)),
) -> Result(
  #(List(#(String, List(#(String, ast.Ty)), ast.Ty)), List(Token)),
  ParseError,
) {
  case tokens {
    [Sym("}"), ..rest] -> Ok(#(acc, rest))
    _ -> {
      use rest <- result_try(expect_word(tokens, "def"))
      use #(name, rest) <- result_try(take_word(rest))
      use #(params, rest) <- result_try(parse_params(ctx, rest))
      use rest <- result_try(expect_sym(rest, ":"))
      use #(ret, rest) <- result_try(parse_ty(ctx, rest))
      parse_eff_ops(ctx, rest, [#(name, params, ret), ..acc])
    }
  }
}

/// `class` declarations keep the signature-only `def` form: a
/// class member is a declaration, not a binding.
fn parse_class(
  ctx: Ctx,
  tokens: List(Token),
) -> Result(#(ast.Decl, List(Token)), ParseError) {
  use rest <- result_try(expect_word(tokens, "class"))
  use #(name, rest) <- result_try(take_word(rest))
  use #(params, rest) <- result_try(parse_name_brackets(rest))
  use rest <- result_try(expect_sym(rest, "{"))
  use #(methods, rest) <- result_try(parse_eff_ops(ctx, rest, []))
  Ok(#(ast.ClassDecl(name, params, methods), rest))
}

fn parse_instance(
  ctx: Ctx,
  tokens: List(Token),
) -> Result(#(ast.Decl, List(Token)), ParseError) {
  use rest <- result_try(expect_word(tokens, "instance"))
  use #(class, rest) <- result_try(take_word(rest))
  use rest <- result_try(expect_sym(rest, "["))
  use #(for_type, rest) <- result_try(parse_ty(ctx, rest))
  use rest <- result_try(expect_sym(rest, "]"))
  use rest <- result_try(expect_sym(rest, "{"))
  use #(dict, rest) <- result_try(parse_instance_body(ctx, rest, []))
  Ok(#(ast.InstanceDecl(class, for_type, list.reverse(dict)), rest))
}

fn parse_constraint(
  tokens: List(Token),
) -> Result(#(ast.Decl, List(Token)), ParseError) {
  use rest <- result_try(expect_word(tokens, "constraint"))
  use #(name, rest) <- result_try(take_word(rest))
  use rest <- result_try(expect_sym(rest, "{"))
  use #(#(facts, rules), rest) <- result_try(
    parse_constraint_body(rest, #([], [])),
  )
  Ok(#(ast.ConstraintDecl(ast.Constraint(name, facts, rules)), rest))
}

fn parse_constraint_body(
  tokens: List(Token),
  acc: #(List(ast.DAtom), List(ast.DRule)),
) -> Result(#(#(List(ast.DAtom), List(ast.DRule)), List(Token)), ParseError) {
  case tokens {
    [Sym("}"), ..rest] -> Ok(#(acc, rest))
    _ ->
      case peek_word(tokens) {
        Some("fact") -> {
          let rest = drop_word(tokens)
          use #(atom, rest) <- result_try(parse_datom(rest))
          parse_constraint_body(rest, #(list.append(acc.0, [atom]), acc.1))
        }
        Some("rule") -> {
          let rest = drop_word(tokens)
          use #(rule, rest) <- result_try(parse_rule(rest))
          parse_constraint_body(rest, #(acc.0, list.append(acc.1, [rule])))
        }
        _ -> err("expected 'fact', 'rule' or '}' in constraint")
      }
  }
}

fn parse_rule(
  tokens: List(Token),
) -> Result(#(ast.DRule, List(Token)), ParseError) {
  use #(head, rest) <- result_try(parse_datom(tokens))
  use rest <- result_try(expect_sym(rest, ":"))
  use rest <- result_try(expect_sym(rest, "-"))
  use #(body, guard, rest) <- result_try(parse_rule_body(rest, [], None))
  Ok(#(ast.DRule(head, body, guard), rest))
}

fn parse_rule_body(
  tokens: List(Token),
  acc: List(ast.DAtom),
  guard: Option(ast.DGuard),
) -> Result(#(List(ast.DAtom), Option(ast.DGuard), List(Token)), ParseError) {
  case peek_word(tokens) {
    Some("if") -> {
      let rest = drop_word(tokens)
      use rest <- result_try(expect_sym(rest, "("))
      use #(var, rest) <- result_try(take_word(rest))
      use #(op, rest) <- result_try(parse_guard_op(rest))
      use #(lit, rest) <- result_try(take_int(rest))
      use rest <- result_try(expect_sym(rest, ")"))
      Ok(#(acc, Some(ast.DGuard(var, op, lit)), rest))
    }
    Some("fact") | Some("rule") -> Ok(#(acc, guard, tokens))
    _ -> {
      case tokens {
        [Sym("}"), ..] -> Ok(#(acc, guard, tokens))
        [Sym(","), ..rest] -> parse_rule_body(rest, acc, guard)
        _ -> {
          use #(atom, rest) <- result_try(parse_datom(tokens))
          case rest {
            [Sym(","), ..tail] ->
              parse_rule_body(tail, list.append(acc, [atom]), guard)
            _ -> parse_rule_body(rest, list.append(acc, [atom]), guard)
          }
        }
      }
    }
  }
}

fn parse_guard_op(
  tokens: List(Token),
) -> Result(#(String, List(Token)), ParseError) {
  case tokens {
    [Sym(">"), Sym("="), ..rest] -> Ok(#(">=", rest))
    [Sym("<"), Sym("="), ..rest] -> Ok(#("<=", rest))
    [Sym(">"), ..rest] -> Ok(#(">", rest))
    [Sym("<"), ..rest] -> Ok(#("<", rest))
    _ -> err("expected a guard operator")
  }
}

fn take_int(tokens: List(Token)) -> Result(#(Int, List(Token)), ParseError) {
  case tokens {
    [IntTok(n), ..rest] -> Ok(#(n, rest))
    _ -> err("expected an integer literal")
  }
}

fn parse_datom(
  tokens: List(Token),
) -> Result(#(ast.DAtom, List(Token)), ParseError) {
  use #(pred, rest) <- result_try(take_word(tokens))
  use rest <- result_try(expect_sym(rest, "("))
  use #(args, rest) <- result_try(parse_dterms(rest, []))
  Ok(#(ast.DAtom(pred, args), rest))
}

fn parse_dterms(
  tokens: List(Token),
  acc: List(ast.DTerm),
) -> Result(#(List(ast.DTerm), List(Token)), ParseError) {
  case tokens {
    [Sym(")"), ..rest] -> Ok(#(list.reverse(acc), rest))
    _ -> {
      use #(term, rest) <- result_try(parse_dterm(tokens))
      case rest {
        [Sym(","), ..tail] -> parse_dterms(tail, [term, ..acc])
        _ -> parse_dterms(rest, [term, ..acc])
      }
    }
  }
}

fn parse_dterm(
  tokens: List(Token),
) -> Result(#(ast.DTerm, List(Token)), ParseError) {
  case tokens {
    [IntTok(n), ..rest] -> Ok(#(ast.DLit(ast.Int(n)), rest))
    [StrTok(s), ..rest] -> Ok(#(ast.DLit(ast.Str(s)), rest))
    [Word("true"), ..rest] -> Ok(#(ast.DLit(ast.Bool(True)), rest))
    [Word("false"), ..rest] -> Ok(#(ast.DLit(ast.Bool(False)), rest))
    [Word(w), ..rest] -> Ok(#(ast.DVar(w), rest))
    _ -> err("expected a Datalog term")
  }
}

fn parse_instance_body(
  ctx: Ctx,
  tokens: List(Token),
  acc: List(#(String, ast.Expr)),
) -> Result(#(List(#(String, ast.Expr)), List(Token)), ParseError) {
  case tokens {
    [Sym("}"), ..rest] -> Ok(#(acc, rest))
    _ -> {
      use #(name, rest) <- result_try(take_word(tokens))
      use rest <- result_try(expect_sym(rest, "="))
      use #(body, rest) <- result_try(parse_expr(ctx, rest))
      parse_instance_body(ctx, rest, [#(name, body), ..acc])
    }
  }
}

pub fn parse_expr(
  ctx: Ctx,
  tokens: List(Token),
) -> Result(#(ast.Expr, List(Token)), ParseError) {
  case peek_word(tokens) {
    Some("let") -> {
      let rest = drop_word(tokens)
      use #(name, rest) <- result_try(take_word(rest))
      use rest <- result_try(expect_sym(rest, "="))
      use #(value, rest) <- result_try(parse_expr(ctx, rest))
      use rest <- result_try(expect_sym(rest, ";"))
      use #(body, rest) <- result_try(parse_expr(ctx, rest))
      Ok(#(ast.Let(name, value, body), rest))
    }
    Some("if") -> {
      let rest = drop_word(tokens)
      use #(cond, rest) <- result_try(parse_expr(ctx, rest))
      use rest <- result_try(expect_word(rest, "then"))
      use #(then_, rest) <- result_try(parse_expr(ctx, rest))
      use rest <- result_try(expect_word(rest, "else"))
      use #(else_, rest) <- result_try(parse_expr(ctx, rest))
      Ok(#(ast.If(cond, then_, else_), rest))
    }
    Some("match") -> {
      let rest = drop_word(tokens)
      use #(subject, rest) <- result_try(parse_expr(ctx, rest))
      use rest <- result_try(expect_sym(rest, "{"))
      use #(cases, rest) <- result_try(parse_cases(ctx, rest, []))
      Ok(#(ast.Match(subject, cases), rest))
    }
    Some("perform") -> {
      let rest = drop_word(tokens)
      use #(effect, rest) <- result_try(take_word(rest))
      use rest <- result_try(expect_sym(rest, "."))
      use #(op, rest) <- result_try(take_word(rest))
      use #(args, rest) <- result_try(parse_call_args(ctx, rest))
      Ok(#(ast.Perform(effect, op, args), rest))
    }
    Some("handle") -> {
      let rest = drop_word(tokens)
      use #(body, rest) <- result_try(parse_expr(ctx, rest))
      use rest <- result_try(expect_word(rest, "with"))
      use rest <- result_try(expect_sym(rest, "{"))
      use #(clauses, rest) <- result_try(parse_clauses(ctx, rest, []))
      Ok(#(ast.Handle(body, clauses), rest))
    }
    _ -> parse_postfix(ctx, tokens)
  }
}

fn drop_word(tokens: List(Token)) -> List(Token) {
  case tokens {
    [_, ..rest] -> rest
    [] -> []
  }
}

/// Match arms are EYG-style: `pattern -> { body }`, separated by
/// `|`. Cases keep source order - first matching case wins at run
/// time, so the accumulator is reversed on return.
fn parse_cases(
  ctx: Ctx,
  tokens: List(Token),
  acc: List(#(ast.Pattern, ast.Expr)),
) -> Result(#(List(#(ast.Pattern, ast.Expr)), List(Token)), ParseError) {
  case tokens {
    [Sym("}"), ..rest] -> Ok(#(list.reverse(acc), rest))
    [Sym("|"), ..rest] -> parse_cases(ctx, rest, acc)
    _ -> {
      use #(pat, rest) <- result_try(parse_pattern(tokens))
      use rest <- result_try(expect_sym(rest, "->"))
      use rest <- result_try(expect_sym(rest, "{"))
      use #(body, rest) <- result_try(parse_expr(ctx, rest))
      use rest <- result_try(expect_sym(rest, "}"))
      parse_cases(ctx, rest, [#(pat, body), ..acc])
    }
  }
}

fn parse_pattern(
  tokens: List(Token),
) -> Result(#(ast.Pattern, List(Token)), ParseError) {
  case tokens {
    [IntTok(n), ..rest] -> Ok(#(ast.PInt(n), rest))
    [StrTok(s), ..rest] -> Ok(#(ast.PStr(s), rest))
    [Word("true"), ..rest] -> Ok(#(ast.PBool(True), rest))
    [Word("false"), ..rest] -> Ok(#(ast.PBool(False), rest))
    [Sym("("), Sym(")"), ..rest] -> Ok(#(ast.PUnit, rest))
    [Word("_"), ..rest] -> Ok(#(ast.PWildcard, rest))
    [Sym("("), Word("_"), Sym(")"), ..rest] -> Ok(#(ast.PWildcard, rest))
    [Sym("["), ..rest] -> parse_pattern_list(rest, [])
    [Word(w), ..rest] ->
      case is_ctor_name(w) {
        True ->
          case rest {
            [Sym("("), ..tail] -> parse_pattern_args(w, tail, [])
            _ -> Ok(#(ast.PCtor(w, []), rest))
          }
        False -> Ok(#(ast.PVar(w), rest))
      }
    _ -> err("expected a pattern")
  }
}

fn parse_pattern_args(
  ctor: String,
  tokens: List(Token),
  acc: List(String),
) -> Result(#(ast.Pattern, List(Token)), ParseError) {
  case tokens {
    [Sym(")"), ..rest] -> Ok(#(ast.PCtor(ctor, list.reverse(acc)), rest))
    _ -> parse_pattern_args_rest(ctor, tokens, acc)
  }
}

fn parse_pattern_args_rest(
  ctor: String,
  tokens: List(Token),
  acc: List(String),
) -> Result(#(ast.Pattern, List(Token)), ParseError) {
  use #(arg, rest) <- result_try(take_word(tokens))
  case rest {
    [Sym(","), ..tail] -> parse_pattern_args(ctor, tail, [arg, ..acc])
    [Sym(")"), ..tail] ->
      Ok(#(ast.PCtor(ctor, list.reverse([arg, ..acc])), tail))
    _ -> err("expected ',' or ')' in pattern")
  }
}

fn parse_pattern_list(
  tokens: List(Token),
  acc: List(ast.Pattern),
) -> Result(#(ast.Pattern, List(Token)), ParseError) {
  case tokens {
    [Sym("]"), ..rest] -> Ok(#(ast.PList(list.reverse(acc)), rest))
    _ -> {
      use #(pat, rest) <- result_try(parse_pattern(tokens))
      case rest {
        [Sym(","), ..tail] -> parse_pattern_list(tail, [pat, ..acc])
        _ -> parse_pattern_list(rest, [pat, ..acc])
      }
    }
  }
}

/// Handler clauses are `Eff.op(x, k) -> { body }`, separated by
/// `|`; clause arrows only - handler semantics are not unified
/// with EYG's `handle`. The accumulator is returned unreversed,
/// matching the fold order `flux/lower` expects for clauses.
fn parse_clauses(
  ctx: Ctx,
  tokens: List(Token),
  acc: List(#(String, String, String, ast.Expr)),
) -> Result(
  #(List(#(String, String, String, ast.Expr)), List(Token)),
  ParseError,
) {
  case tokens {
    [Sym("}"), ..rest] -> Ok(#(acc, rest))
    [Sym("|"), ..rest] -> parse_clauses(ctx, rest, acc)
    _ -> {
      use #(op, rest) <- result_try(take_word(tokens))
      // Clauses are effect-qualified (`Console.log(x, k)`) so the
      // clause label matches the `Effect.op` perform label exactly.
      let #(op, rest) = case rest {
        [Sym("."), Word(suffix), ..tail] -> #(op <> "." <> suffix, tail)
        _ -> #(op, rest)
      }
      use rest <- result_try(expect_sym(rest, "("))
      use #(arg, rest) <- result_try(take_word(rest))
      use rest <- result_try(expect_sym(rest, ","))
      use #(resume, rest) <- result_try(take_word(rest))
      use rest <- result_try(expect_sym(rest, ")"))
      use rest <- result_try(expect_sym(rest, "->"))
      use rest <- result_try(expect_sym(rest, "{"))
      use #(body, rest) <- result_try(parse_expr(ctx, rest))
      use rest <- result_try(expect_sym(rest, "}"))
      parse_clauses(ctx, rest, [#(op, arg, resume, body), ..acc])
    }
  }
}

/// Expression parsing with precedence climbing over the
/// `let infix` operator table: `a plus b` desugars to
/// `!int_add(a, b)`. Higher precedence binds tighter; same
/// precedence associates left.
fn parse_postfix(
  ctx: Ctx,
  tokens: List(Token),
) -> Result(#(ast.Expr, List(Token)), ParseError) {
  parse_binary(ctx, tokens, 0)
}

fn parse_binary(
  ctx: Ctx,
  tokens: List(Token),
  min_prec: Int,
) -> Result(#(ast.Expr, List(Token)), ParseError) {
  use #(left, rest) <- result_try(parse_unary(ctx, tokens))
  parse_binary_rest(ctx, left, rest, min_prec)
}

fn parse_binary_rest(
  ctx: Ctx,
  left: ast.Expr,
  tokens: List(Token),
  min_prec: Int,
) -> Result(#(ast.Expr, List(Token)), ParseError) {
  case infix_at(ctx.infixes, tokens) {
    Ok(#(decl, tail)) if decl.prec > min_prec -> {
      // As in the refinement parser: right-hand side at the
      // same precedence for left-associative, tighter-inside
      // parsing.
      use #(right, rest) <- result_try(parse_binary(ctx, tail, decl.prec))
      parse_binary_rest(
        ctx,
        ast.Builtin(decl.target, [left, right]),
        rest,
        min_prec,
      )
    }
    _ -> Ok(#(left, tokens))
  }
}

fn infix_at(
  infixes: List(InfixDecl),
  tokens: List(Token),
) -> Result(#(InfixDecl, List(Token)), Nil) {
  case tokens {
    [Word(name), ..rest] ->
      list.find(infixes, fn(d) { d.name == name })
      |> result.map(fn(d) { #(d, rest) })
    _ -> Error(Nil)
  }
}

fn parse_unary(
  ctx: Ctx,
  tokens: List(Token),
) -> Result(#(ast.Expr, List(Token)), ParseError) {
  use #(base, rest) <- result_try(parse_atom(ctx, tokens))
  parse_unary_rest(ctx, base, rest)
}

fn parse_unary_rest(
  ctx: Ctx,
  base: ast.Expr,
  tokens: List(Token),
) -> Result(#(ast.Expr, List(Token)), ParseError) {
  case tokens {
    [Sym("."), ..rest] -> {
      use #(field, rest) <- result_try(take_word(rest))
      parse_unary_rest(ctx, ast.Select(base, field), rest)
    }
    [Sym("("), ..rest] -> {
      use #(args, rest) <- result_try(parse_expr_list(ctx, rest))
      let applied = list.fold(args, base, fn(f, a) { ast.Apply(f, a) })
      parse_unary_rest(ctx, applied, rest)
    }
    _ -> Ok(#(base, tokens))
  }
}

fn parse_expr_list(
  ctx: Ctx,
  tokens: List(Token),
) -> Result(#(List(ast.Expr), List(Token)), ParseError) {
  case tokens {
    [Sym(")"), ..rest] -> Ok(#([], rest))
    _ -> parse_expr_list_rest(ctx, tokens, [])
  }
}

fn parse_expr_list_rest(
  ctx: Ctx,
  tokens: List(Token),
  acc: List(ast.Expr),
) -> Result(#(List(ast.Expr), List(Token)), ParseError) {
  use #(expr, rest) <- result_try(parse_expr(ctx, tokens))
  case rest {
    [Sym(","), ..tail] -> parse_expr_list_rest(ctx, tail, [expr, ..acc])
    [Sym(")"), ..tail] -> Ok(#(list.reverse([expr, ..acc]), tail))
    _ -> err("expected ',' or ')' in argument list")
  }
}

fn is_upper(w: String) -> Bool {
  string.length(w) == 1 && string.contains("ABCDEFGHIJKLMNOPQRSTUVWXYZ", w)
}

fn is_ctor_name(w: String) -> Bool {
  case string.slice(w, 0, 1) {
    c -> c != "" && string.contains("ABCDEFGHIJKLMNOPQRSTUVWXYZ", c)
  }
}

fn parse_atom(
  ctx: Ctx,
  tokens: List(Token),
) -> Result(#(ast.Expr, List(Token)), ParseError) {
  case tokens {
    [IntTok(n), ..rest] -> Ok(#(ast.Int(n), rest))
    [StrTok(s), ..rest] -> Ok(#(ast.Str(s), rest))
    [Word("true"), ..rest] -> Ok(#(ast.Bool(True), rest))
    [Word("false"), ..rest] -> Ok(#(ast.Bool(False), rest))
    [Sym("("), Sym(")"), ..rest] -> Ok(#(ast.Unit, rest))
    [Sym("("), ..rest] -> parse_paren_or_arrow(ctx, rest)
    [Sym("["), ..rest] -> parse_list_lit(ctx, rest, [])
    [Sym("{"), ..rest] -> parse_record(ctx, rest, [])
    [Sym("!"), ..rest] -> {
      use #(name, rest) <- result_try(take_word(rest))
      use #(args, rest) <- result_try(parse_call_args(ctx, rest))
      Ok(#(ast.Builtin(name, args), rest))
    }
    [Word(w), ..rest] ->
      case is_ctor_name(w) {
        True ->
          case rest {
            [Sym("("), ..tail] -> {
              use #(args, rest) <- result_try(parse_expr_list(ctx, tail))
              Ok(#(ast.Ctor(w, args), rest))
            }
            // A bare capitalized word is a constructor when it
            // is declared by a `data` decl (e.g. `Nil`); otherwise
            // it is a variable (e.g. a constraint name in
            // `RoadGraph.query`).
            _ ->
              case list.contains(ctx.ctors, w) {
                True -> Ok(#(ast.Ctor(w, []), rest))
                False -> Ok(#(ast.Var(w), rest))
              }
          }
        False -> Ok(#(ast.Var(w), rest))
      }
    _ -> err("expected an expression")
  }
}

/// `(x, y) -> { body }` is an arrow function; anything else in
/// parentheses is a grouping or a two-field tuple record.
/// Multi-parameter arrows desugar to nested single-parameter
/// `Lambda`s; `(_)` is the zero-parameter form and desugars to
/// the body itself.
fn parse_paren_or_arrow(
  ctx: Ctx,
  tokens: List(Token),
) -> Result(#(ast.Expr, List(Token)), ParseError) {
  case try_arrow(tokens) {
    Some(#(params, after)) ->
      case after {
        [Sym("->"), Sym("{"), ..body_tokens] -> {
          use #(body, rest) <- result_try(parse_expr(ctx, body_tokens))
          use rest <- result_try(expect_sym(rest, "}"))
          Ok(#(fold_params(params, body), rest))
        }
        _ -> parse_paren_expr(ctx, tokens)
      }
    None -> parse_paren_expr(ctx, tokens)
  }
}

/// Scan a parameter list after `(`: identifiers separated by
/// commas, closed by `)`. `(_)` scans as zero parameters.
/// Returns the parameters and the tokens after `)`, or None when
/// the shape does not match - the caller then re-parses as a
/// parenthesised expression.
fn try_arrow(tokens: List(Token)) -> Option(#(List(String), List(Token))) {
  case tokens {
    [Word("_"), Sym(")"), ..rest] -> Some(#([], rest))
    [Word(name), Sym(")"), ..rest] -> Some(#([name], rest))
    [Word(name), Sym(","), ..rest] -> try_arrow_rest(rest, [name])
    _ -> None
  }
}

fn try_arrow_rest(
  tokens: List(Token),
  acc: List(String),
) -> Option(#(List(String), List(Token))) {
  case tokens {
    [Word(name), Sym(")"), ..rest] ->
      Some(#(list.reverse(list.append(acc, [name])), rest))
    [Word(name), Sym(","), ..rest] ->
      try_arrow_rest(rest, list.append(acc, [name]))
    _ -> None
  }
}

fn fold_params(params: List(String), body: ast.Expr) -> ast.Expr {
  list.fold_right(params, body, fn(acc, param) { ast.Lambda(param, acc) })
}

fn parse_paren_expr(
  ctx: Ctx,
  tokens: List(Token),
) -> Result(#(ast.Expr, List(Token)), ParseError) {
  use #(first, rest) <- result_try(parse_expr(ctx, tokens))
  case rest {
    [Sym(","), ..tail] -> {
      use #(second, rest) <- result_try(parse_expr(ctx, tail))
      use rest <- result_try(expect_sym(rest, ")"))
      Ok(#(ast.Record([#("_0", first), #("_1", second)]), rest))
    }
    [Sym(")"), ..tail] -> Ok(#(first, tail))
    _ -> err("expected ',' or ')' in parenthesised expression")
  }
}

fn parse_call_args(
  ctx: Ctx,
  tokens: List(Token),
) -> Result(#(List(ast.Expr), List(Token)), ParseError) {
  case tokens {
    [Sym("("), ..rest] -> parse_expr_list(ctx, rest)
    _ -> Ok(#([], tokens))
  }
}

fn parse_list_lit(
  ctx: Ctx,
  tokens: List(Token),
  acc: List(ast.Expr),
) -> Result(#(ast.Expr, List(Token)), ParseError) {
  case tokens {
    [Sym("]"), ..rest] -> Ok(#(ast.ListLit(list.reverse(acc)), rest))
    _ -> {
      use #(expr, rest) <- result_try(parse_expr(ctx, tokens))
      case rest {
        [Sym(","), ..tail] -> parse_list_lit(ctx, tail, [expr, ..acc])
        _ -> parse_list_lit(ctx, rest, [expr, ..acc])
      }
    }
  }
}

fn parse_record(
  ctx: Ctx,
  tokens: List(Token),
  acc: List(#(String, ast.Expr)),
) -> Result(#(ast.Expr, List(Token)), ParseError) {
  case tokens {
    [Sym("}"), ..rest] -> Ok(#(ast.Record(list.reverse(acc)), rest))
    [Sym(","), ..rest] -> parse_record(ctx, rest, acc)
    [Sym(".."), ..rest] -> {
      use #(base, rest) <- result_try(parse_atom(ctx, rest))
      use rest <- result_try(expect_sym(rest, "}"))
      Ok(#(ast.RecordUpdate(base, list.reverse(acc)), rest))
    }
    _ -> {
      use #(field, rest) <- result_try(take_word(tokens))
      use rest <- result_try(expect_sym(rest, ":"))
      use #(value, rest) <- result_try(parse_expr(ctx, rest))
      parse_record(ctx, rest, [#(field, value), ..acc])
    }
  }
}
