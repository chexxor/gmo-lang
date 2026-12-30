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
  TList(elem: Ty)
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
  /// `extern Counter { make(): Counter, read(c: Counter): Int }` —
  /// the single declaration that replaces a `foreign` + `host` pair:
  /// the name is both the opaque type and the namespace its accessors
  /// are selected through. The checker registers it as a foreign
  /// type and a host declaration, so the type a program sees and
  /// the record the host installs cannot drift apart.
  ExternDecl(name: String, methods: List(Method), span: Span)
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

/// A user-declared infix operator: `let infixl 6 add = ...`. The
/// declaration is carried on the `Let` node it binds (not just in
/// the parser's precedence table) so later stages — the checker
/// seeding instance-body environments, surface rendering —
/// can see which lets are operators.
/// The associativity keyword of an infix declaration: `infix`
/// is non-associative, `infixl` left-associative, `infixr`
/// right-associative. Preserved through render so
/// `let infix 6 op` does not silently become `infixl`.
pub type InfixKind {
  Infix
  InfixL
  InfixR
}

pub type InfixDecl {
  InfixDecl(name: String, prec: Int, kind: InfixKind)
}

/// Whether an infix declaration associates to the right.
pub fn infix_right_assoc(kind: InfixKind) -> Bool {
  case kind {
    InfixR -> True
    _ -> False
  }
}

/// Surface expressions.
pub type Expr {
  IntLit(value: Int, span: Span)
  StrLit(value: String, span: Span)
  BoolLit(value: Bool, span: Span)
  UnitLit(span: Span)
  Var(name: String, span: Span)
  /// `(params): Ret -> { body }` — the return annotation is
  /// optional; when absent it is inferred from the body.
  Fn(
    name: Option(String),
    tparams: List(String),
    params: List(#(String, Ty)),
    ret: Option(Ty),
    body: Expr,
    span: Span,
  )
  /// `f(a, b)` — also the desugaring of user-declared infix
  /// operators (`let infixl 6 add = ...`, then `a add b`).
  Apply(func: Expr, args: List(Expr), span: Span)
  /// `let x = v` followed by a body expression on the next line
  /// (`linear x` marks use-once). The annotation is optional;
  /// when absent the value's type is inferred.
  Let(
    name: String,
    linear: Bool,
    ty: Option(Ty),
    value: Expr,
    body: Expr,
    span: Span,
    /// `Some(decl)` when this let is an infix operator
    /// declaration (`let infixl|infixr|infix N name = ...`);
    /// `None` for ordinary lets.
    infix: Option(InfixDecl),
  )
  /// `if c then a else b`
  If(cond: Expr, then: Expr, else_: Expr, span: Span)
  /// `match scrut { Label(p) -> { body }, ... }` with an optional
  /// else arm (`| (_) -> { body }`) catching any unmatched tag.
  Case(scrut: Expr, arms: List(Arm), else_: Option(Expr), span: Span)
  /// `{ field: value, ... }` (shorthand `{ x }` is a variable field)
  RecordLit(fields: List(#(String, Expr)), span: Span)
  /// `{ field: value, ..base }` — record update: listed fields are
  /// overwritten or added, all other fields of `base` carry over.
  RecordUpdate(fields: List(#(String, Expr)), base: Expr, span: Span)
  /// `[item, ..tail]` — list literal; at most one spread, and it
  /// must be the last element.
  ListLit(elements: List(ListElem), span: Span)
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
  /// `!int_add(a, b)` — an EYG builtin applied to its arguments.
  /// Checked against a fixed signature table and lowered to the
  /// corresponding IR builtin.
  Builtin(name: String, args: List(Expr), span: Span)
  /// `#<cid>` - a content reference to a published packet, lowered
  /// to `ir.Reference(Content(cid))`. The packet's type is opaque
  /// to SEQ: it type-checks as a wildcard and the EYG checker
  /// resolves it against the store at use time.
  ContentRef(cid: String, span: Span)
}

/// A match pattern: a constructor applied to a subpattern, a
/// variable binding, or the wildcard `_`. Patterns nest:
/// `Some(Just(x))` is a constructor pattern whose subpattern is
/// another constructor pattern. The checker binds every variable
/// a pattern mentions; elaboration desugars nested patterns into
/// nested `Case`s so lowering only ever sees flat arms.
pub type Pattern {
  PCtor(label: String, sub: Option(Pattern), span: Span)
  PVar(name: String, span: Span)
  PWild(span: Span)
}

pub type Arm {
  Arm(pattern: Pattern, body: Expr)
}

pub type ListElem {
  Elem(expr: Expr)
  /// `..tail` — spreads an existing list as the tail.
  Spread(expr: Expr)
}

pub type Program {
  Program(decls: List(Decl), main: Expr)
}

pub fn span(start: Int, end: Int) -> Span {
  Span(start:, end:)
}
