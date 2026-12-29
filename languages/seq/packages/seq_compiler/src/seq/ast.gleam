import gleam/option.{type Option}

/// Surface syntax of `seq`, the sequent-calculus-inspired language.
///
/// The AST is deliberately plain data: every later stage (resolution,
/// type checking, elaboration, lowering) transforms it into a new,
/// narrower representation rather than annotating this one in place.
/// That staging is the point of a traditional compiler pipeline.
pub type Span {
  Span(start: Int, end: Int)
}

/// A type. Type variables are generics: they appear only in declarations
/// and are instantiated at use sites, never solved by inference.
pub type Ty {
  TInt
  TStr
  TBool
  TUnit
  TVar(name: String)
  TFun(from: Ty, to: Ty)
  TRec(fields: List(#(String, Ty)))
  TData(name: String)
  TCodata(name: String)
}

/// A top-level declaration.
pub type Decl {
  /// `data Name<T> { Ctor(T), ... }`
  DataDecl(name: String, params: List(String), ctors: List(Ctor))
  /// `codata Name { method(args): Ret, ... }`
  CodataDecl(name: String, methods: List(Method))
  /// `macro name(x, y) = body`
  MacroDecl(name: String, params: List(String), body: Expr)
}

pub type Ctor {
  Ctor(label: String, arg: Ty)
}

pub type Method {
  Method(name: String, args: List(#(String, Ty)), ret: Ty)
}

/// Surface expressions.
pub type Expr {
  IntLit(value: Int, span: Span)
  StrLit(value: String, span: Span)
  BoolLit(value: Bool, span: Span)
  UnitLit(span: Span)
  Var(name: String, span: Span)
  /// `fn(x: T): Ret { body }`, optionally generic: `fn f<T>(x: T): T { ... }`
  Fn(
    name: Option(String),
    tparams: List(String),
    params: List(#(String, Ty)),
    ret: Ty,
    body: Expr,
    span: Span,
  )
  /// `f(a, b)`
  Apply(func: Expr, args: List(Expr), span: Span)
  /// `let x: T = v; body` (`linear x` marks use-once)
  Let(name: String, linear: Bool, ty: Ty, value: Expr, body: Expr, span: Span)
  /// `if c then a else b`
  If(cond: Expr, then: Expr, else_: Expr, span: Span)
  /// `case scrut { Label(p) => body, ... }`
  Case(scrut: Expr, arms: List(Arm), span: Span)
  /// `{ field: value, ... }`
  RecordLit(fields: List(#(String, Expr)), span: Span)
  /// `expr.field`
  Select(expr: Expr, field: String, span: Span)
  /// `Name { m = fn(...) {...}, ... }` — a codata value / handler.
  CodataLit(name: String, methods: List(#(String, Expr)), span: Span)
  /// `Ctor(arg)` / bare `Ctor` — elaborated from a data declaration.
  CtorLit(label: String, arg: Option(Expr), span: Span)
  /// `with cap: State = handler do body` — capability passing: the
  /// handler is an ordinary codata value bound lexically, so it can
  /// never escape its scope by construction (second-class by scoping).
  WithCap(name: String, ty: Ty, handler: Expr, body: Expr, span: Span)
  /// Binary operators: `+ - * < ==` — desugared to builtins.
  Bin(op: BinOp, left: Expr, right: Expr, span: Span)
}

pub type Arm {
  Arm(label: String, binder: Option(String), body: Expr)
}

pub type BinOp {
  Add
  Sub
  Mul
  Lt
  Eq
}

pub type Program {
  Program(decls: List(Decl), main: Expr)
}

pub fn span(start: Int, end: Int) -> Span {
  Span(start:, end:)
}
