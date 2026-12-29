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
  /// An opaque foreign handle: no constructors, no fields, unforgeable
  /// from SEQ. Only host methods declared with `host` can produce
  /// or consume values of this type.
  TForeign(name: String)
}

/// A top-level declaration.
pub type Decl {
  /// `data Name<T> { Ctor(T), ... }`
  DataDecl(name: String, params: List(String), ctors: List(Ctor))
  /// `codata Name<T> { method(args): Ret, ... }`
  CodataDecl(name: String, params: List(String), methods: List(Method))
  /// `macro name(x, y) = body`
  MacroDecl(name: String, params: List(String), body: Expr)
  /// `foreign Handle` — an opaque type with no constructors.
  /// Values arrive only through host methods.
  ForeignDecl(name: String, span: Span)
  /// `host CounterApi { make(): Counter, read(c: Counter): Int }` —
  /// accessors the host supplies on the JavaScript backend. The host
  /// installs a record of functions on `globalThis.__seq_host` before
  /// evaluating compiled code; the checker rewrites a host name to
  /// `__seq_host`, so lowering needs no new IR node.
  HostDecl(name: String, methods: List(Method), span: Span)
  /// `instance Semigroup<Point> { append = fn(a: Point, b: Point): Point { ... } }`
  /// A codata-dictionary instance: the body is a codata literal for
  /// the named class, checked against the class declaration and
  /// bound by a generated let wrapping the main expression.
  InstanceDecl(
    class: String,
    type_args: List(Ty),
    methods: List(#(String, Expr)),
    span: Span,
  )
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
  /// Binary operators: `+ - * < == <>` — desugared to builtins and
  /// class-dictionary method calls during checking.
  Bin(op: BinOp, left: Expr, right: Expr, span: Span)
  /// A primitive class instance (e.g. `Semigroup<Int>`), produced by
  /// the checker when an operator dispatches on a built-in type.
  /// Lowered to a record of IR functions/builtins; never written
  /// in source.
  BuiltinDict(class: String, type_args: List(Ty), span: Span)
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
  /// `<>`: Semigroup append.
  Concat
}

pub type Program {
  Program(decls: List(Decl), main: Expr)
}

pub fn span(start: Int, end: Int) -> Span {
  Span(start:, end:)
}
