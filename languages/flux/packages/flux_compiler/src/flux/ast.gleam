import gleam/option.{type Option}

/// Surface syntax of `flux`, a Flix-inspired language that compiles to
/// EYG-IR. Plain data, transformed stage by stage like `seq`'s AST;
/// nothing here is annotated in place. See
/// `notes/flux-feature-mapping.md` for which Flix features survive
/// the trip to the IR and which do not.
pub type Span {
  Span(start: Int, end: Int)
}

pub type Ty {
  TInt
  TStr
  TBool
  TUnit
  TVar(name: String)
  TFun(from: Ty, to: Ty, eff: List(String))
  /// `{f = T, ... | row}` - an open record row, the Flix row tail.
  TRec(fields: List(#(String, Ty)), tail: Option(String))
  TData(name: String, params: List(Ty))
  /// `{T | pred}` - a liquid-style refinement: values of type `T`
  /// satisfying `pred`. Checked by `flux/refine` at build time and
  /// erased before lowering; IR has no type nodes.
  TRefined(base: Ty, pred: Refinement)
}

/// A refinement predicate over Int values (and, for equality only,
/// other values). The parser accepts a superset of the decidable
/// fragment - nonlinear terms, division and quantifiers included - so
/// that `flux/refine` can reject them with a diagnostic naming the
/// out-of-fragment construct instead of a bare parse error.
///
/// The fragment (see notes/flux-feature-mapping.md): linear integer
/// arithmetic, uninterpreted-function equality, and structural
/// measures over plain variables (`len(xs)`). No SMT search.
pub type Refinement {
  RTrue
  RVar(name: String)
  RLit(value: Int)
  RStr(value: String)
  RBool(value: Bool)
  RAdd(a: Refinement, b: Refinement)
  RSub(a: Refinement, b: Refinement)
  RMul(a: Refinement, b: Refinement)
  RDiv(a: Refinement, b: Refinement)
  RMod(a: Refinement, b: Refinement)
  /// `len(xs)` - a structural measure; the checker requires the
  /// argument to be a plain variable.
  RMeasure(name: String, arg: Refinement)
  RCmp(op: String, lhs: Refinement, rhs: Refinement)
  RAnd(a: Refinement, b: Refinement)
  ROr(a: Refinement, b: Refinement)
  RNot(a: Refinement)
  /// `forall x: T, body` / `exists x: T, body` - parsed, rejected
  /// by the checker: quantified refinements are out of fragment.
  RQuant(quant: String, var: String, ty: Ty, body: Refinement)
}

pub type Decl {
  /// `data Name[T] { Ctor(T, ...), ... }`
  DataDecl(name: String, params: List(String), ctors: List(#(String, List(Ty))))
  /// `eff Name { def op(args): Ret, ... }`
  EffDecl(name: String, ops: List(#(String, List(#(String, Ty)), Ty)))
  /// `let name = (params): Ret \ {Eff, ...} -> { body }` - the
  /// return type is optional; an omitted return type is inferred
  /// and generalised by `flux/infer`. `(_)` means zero parameters.
  DefDecl(
    name: String,
    params: List(#(String, Ty)),
    ret: Option(Ty),
    eff: List(String),
    body: Expr,
  )
  /// `class Name[T] { def m(...): Ret, ... }` - a class of
  /// operations; the signature-only `def`s inside are declarations,
  /// not bindings.
  ClassDecl(
    name: String,
    params: List(String),
    methods: List(#(String, List(#(String, Ty)), Ty)),
  )
  /// `instance Class[Ty] { m = (x) -> { ... } }` - lowers to a
  /// dictionary record; no class machinery in the IR.
  InstanceDecl(class: String, for_type: Ty, dict: List(#(String, Expr)))
  /// `constraint Name { fact ... rule ... }`
  ConstraintDecl(Constraint)
}

/// Datalog terms: a variable or a literal value.
pub type DTerm {
  DVar(name: String)
  DLit(expr: Expr)
}

/// A Datalog atom: `Pred(arg, arg)`.
pub type DAtom {
  DAtom(pred: String, args: List(DTerm))
}

/// A rule guard over a bound integer variable: `if (v >= 60)`.
pub type DGuard {
  DGuard(var: String, op: String, lit: Int)
}

/// One rule: `Head :- Body, ...` with an optional guard.
pub type DRule {
  DRule(head: DAtom, body: List(DAtom), guard: Option(DGuard))
}

/// `constraint Name { fact ... rule ... }` - a first-class Datalog
/// constraint module. Elaboration (flux/datalog.gleam) turns this
/// into an ordinary IR record `{facts, query}` via a `!fix`
/// fixpoint evaluator, so a packet built from it is importable by
/// any EYG-ecosystem language.
pub type Constraint {
  Constraint(name: String, facts: List(DAtom), rules: List(DRule))
}

pub type Expr {
  Int(value: Int)
  Str(value: String)
  Bool(value: Bool)
  Unit
  Var(name: String)
  Lambda(param: String, body: Expr)
  Apply(func: Expr, arg: Expr)
  Let(name: String, value: Expr, body: Expr)
  If(cond: Expr, then_: Expr, else_: Expr)
  Match(subject: Expr, cases: List(#(Pattern, Expr)))
  Record(fields: List(#(String, Expr)))
  /// `{f: e, ..base}` - record extension over an existing record.
  RecordUpdate(base: Expr, fields: List(#(String, Expr)))
  Select(record: Expr, field: String)
  ListLit(items: List(Expr))
  /// `Ctor(e, e)` - a data constructor, lowered to `ir.tagged`.
  Ctor(name: String, args: List(Expr))
  /// `Effect.op(args)` - lowered to `Perform("Effect.op")`.
  Perform(effect: String, op: String, args: List(Expr))
  /// `handle body with { op(x, k) -> { handler } }` - lowered to
  /// `Handle(label)` applied to a handler function and the body.
  /// Resume-as-last-step only; multi-shot resumption needs
  /// delimited continuations, which EYG-IR does not have.
  Handle(body: Expr, clauses: List(#(String, String, String, Expr)))
  /// `!builtin(args)`.
  Builtin(name: String, args: List(Expr))
}

pub type Pattern {
  PVar(name: String)
  PCtor(name: String, args: List(String))
  PInt(value: Int)
  PStr(value: String)
  PBool(value: Bool)
  PUnit
  PList(items: List(Pattern))
  PWildcard
}

pub type Program {
  Program(decls: List(Decl), main: Expr)
}
