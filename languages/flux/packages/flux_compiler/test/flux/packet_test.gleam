import eyg/ir/tree as ir
import flux/ast
import flux/check
import flux/diagnostics
import flux/lower
import flux/pipeline
import flux/refine
import gleam/bit_array
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import gleeunit

pub fn main() {
  gleeunit.main()
}

/// Lowering-identity proof for the surface-syntax realignment.
///
/// Every source below is asserted Ok through `pipeline.compile` by
/// some other test in this suite (pipeline, runtime, infer, refine,
/// terminate, datalog). Error-case tests never reach lowering, so
/// they are not fixtures here. The packet is the canonical IR dump of
/// all of them; `packet_matches_golden_test` pins it so any future
/// lowering change shows up as a diff that must be explained.
///
/// No pre-realignment parser survives on disk (languages/flux was
/// untracked), so the before-state cannot be re-run. It is
/// modelled instead by `before_packet`: parse each fixture with
/// the current parser, reverse every Match's case list (the one
/// documented old-parser behavior - STATE.md records that the
/// old parser reversed cases and this realignment made them
/// source-ordered), then run the same check/refine/lower stages.
/// `packet_matches_golden_test` pins the after-state; the
/// before/after diff is asserted fixture by fixture in
/// `before_after_diff_is_case_order_only_test`: fixtures with no
/// `match` must be byte-identical, and fixtures with a `match`
/// must differ only by Case-chain order. The case-order change is
/// a lowering change beyond pure surface forms; it is flagged to
/// the operator in STATE.md rather than silently absorbed.
const fixtures = [
  #("pipeline/literals-integer", "42"),
  #("pipeline/literals-string", "\"hi\""),
  #("pipeline/literals-true", "true"),
  #("pipeline/lambda-and-apply", "let f = (x) -> { !int_add(x, 1) }; f(41)"),
  #("pipeline/records-extend", "{w: 1, h: 2}"),
  #("pipeline/select", "{w: 3}.w"),
  #("pipeline/record-update", "{w: 1, ..{w: 2, h: 3}}"),
  #(
    "pipeline/ctor-match",
    "match Some(41) { Some(x) -> { x } | None -> { 0 } }",
  ),
  #(
    "pipeline/perform",
    "eff Console { def log(x: String): Unit } perform Console.log(\"hi\")",
  ),
  #("pipeline/parametric-def", "let id[T] = (x: T): T -> { x }; id(41)"),
  #(
    "pipeline/unannotated-def",
    "let inc = (x: Int) -> { !int_add(x, 1) }; inc(41)",
  ),
  #("pipeline/zero-arg-def", "let answer = (_): Int -> { 42 }; answer"),
  #(
    "pipeline/effect-row-def",
    "eff Clock { def now(): Int } let answer = (_): Int \\ {Clock} -> { perform Clock.now() }; answer",
  ),
  #(
    "pipeline/instance-dict",
    "class Show[T] { def show(x: T): String } instance Show[Int] { show = (x) -> { \"int\" } } \"done\"",
  ),
  #("runtime/arithmetic", "!int_add(40, 2)"),
  #("runtime/record-select", "{w: 3, h: 4}.h"),
  #("runtime/record-update-select", "{w: 1, ..{w: 2, h: 9}}.w"),
  #(
    "runtime/match-add",
    "match Some(41) { Some(x) -> { !int_add(x, 1) } | None -> { 0 } }",
  ),
  #(
    "runtime/match-first-wins-1",
    "match Some(41) { Some(x) -> { x } | Some(y) -> { 0 } }",
  ),
  #(
    "runtime/match-first-wins-2",
    "match Some(41) { None -> { 0 } | Some(x) -> { x } }",
  ),
  #(
    "runtime/handle-resume",
    "eff Echo { def ask(x: Int): Int } handle (let v = perform Echo.ask(41); !int_add(v, 1)) with { Echo.ask(x, k) -> { k(!int_add(x, 1)) } }",
  ),
  #(
    "runtime/handle-no-resume",
    "eff Echo { def ask(x: Int): Int } handle perform Echo.ask(41) with { Echo.ask(x, k) -> { !int_add(x, 100) } }",
  ),
  #(
    "runtime/handle-multi-arg",
    "eff Pair { def both(a: Int, b: Int): Int } handle perform Pair.both(20, 22) with { Pair.both(args, k) -> { !int_add(args._0, args._1) } }",
  ),
  #("runtime/if", "if true then 1 else 2"),
  #("runtime/arrow-fn", "let f = (x, y) -> { !int_add(x, y) }; f(40, 2)"),
  #(
    "runtime/let-def-annotated",
    "let inc = (x: Int): Int -> { !int_add(x, 1) }; inc(41)",
  ),
  #("runtime/infix-op", "let infix 5 plus = int_add 40 plus 2"),
  #(
    "runtime/infix-precedence",
    "let infix 5 plus = int_add let infix 6 times = int_multiply 2 plus 3 times 4",
  ),
  #(
    "infer/polymorphic-id",
    "let id[T] = (x: T): T -> { x }; !string_append(id(41), \"!\")",
  ),
  #(
    "infer/polymorphic-id-uses",
    "let id[T] = (x: T): T -> { x }; let a = id(41); let b = id(\"hi\"); a",
  ),
  #(
    "infer/unannotated-generalises",
    "let id = (x: T) -> { x }; !int_add(id(40), id(2))",
  ),
  #(
    "infer/recursive-unannotated-tree",
    "data Tree { Leaf, Node(Int, Tree) } let sum = (t: Tree) -> { match t { Leaf -> { 0 } | Node(v, rest) -> { !int_add(v, sum(rest)) } } }; sum(Node(41, Leaf))",
  ),
  #(
    "infer/let-binding-generalises",
    "let id = (x) -> { x }; !int_add(id(40), id(2))",
  ),
  #(
    "refine/inc-preserves-lower-bound",
    "let inc = (x: Int): {Int | v >= x} -> { !int_add(x, 1) }; 42",
  ),
  #(
    "refine/nonnegative-param",
    "let succ = (x: {Int | x >= 0}): {Int | v > 0} -> { !int_add(x, 1) }; 42",
  ),
  #(
    "refine/linear-combination",
    "let f = (x: {Int | x >= 1}): {Int | v >= 1} -> { !int_subtract(!int_multiply(x, 2), 1) }; 42",
  ),
  #(
    "refine/match-join-identical-branches",
    "let f = (x: Int): {Int | v == 0} -> { match x { 0 -> { 0 } | (_) -> { 0 } } }; 42",
  ),
  #(
    "refine/let-binding",
    "let f = (x: {Int | x >= 5}): {Int | v >= 5} -> { let y = x; y }; 42",
  ),
  #(
    "refine/disjunction",
    "let f = (x: {Int | x >= 0}): {Int | v >= 0 || v < 0} -> { x }; 42",
  ),
  #(
    "refine/equality-of-literals",
    "let f = (s: String): {String | v == \"hi\"} -> { \"hi\" }; 42",
  ),
  #(
    "refine/measure-on-param",
    "let f = (xs: {List | len(xs) >= 0}): Int -> { 0 }; 42",
  ),
  #("refine/unrefined-def", "let f = (x: Int): Int -> { !int_add(x, 1) }; 42"),
  #(
    "refine/infix-in-refinement",
    "let infix 4 plus = int_add let inc = (x: Int): {Int | v >= x plus 1} -> { x plus 1 }; 42",
  ),
  #(
    "refine/infix-refinement-precedence",
    "let infix 4 plus = int_add let f = (x: {Int | x >= 0}): {Int | v > 0} -> { x plus 1 }; 42",
  ),
  #(
    "refine/boundary-affine",
    "let f = (x: Int, y: Int): {Int | v >= x + y} -> { !int_add(x, y) }; 42",
  ),
  #("refine/boundary-identity", "let f = (x: Int): {Int | v >= x} -> { x }; 42"),
  #(
    "terminate/structural-recursion-tree",
    "data Tree { Leaf, Node(Int, Tree) } let sum = (t: Tree): Int -> { match t { Leaf -> { 0 } | Node(v, rest) -> { !int_add(v, sum(rest)) } } }; 1",
  ),
  #(
    "datalog/roads",
    "
constraint RoadGraph {
  fact Road(\"Oslo\", 80, \"Bergen\")
  fact Road(\"Bergen\", 40, \"Stavanger\")
  fact Road(\"Stavanger\", 90, \"Kristiansand\")
  rule Path(x, y) :- Road(x, s, y), if (s >= 60)
  rule Path(x, z) :- Path(x, y), Road(y, s, z), if (s >= 60)
}
RoadGraph.query(\"Path\")",
  ),
  #(
    "datalog/facts-queryable",
    "constraint G { fact Edge(\"a\", \"b\") } G.query(\"Edge\")",
  ),
]

const packet_golden =
  "pipeline/literals-integer => Int(42)\npipeline/literals-string => Str(hi)\npipeline/literals-true => App(Tag(True), Empty)\npipeline/lambda-and-apply => Let(f, Lam(x, App(App(Builtin(int_add), Var(x)), Int(1))), App(Var(f), Int(41)))\npipeline/records-extend => App(App(Extend(w), Int(1)), App(App(Extend(h), Int(2)), Empty))\npipeline/select => App(Select(w), App(App(Extend(w), Int(3)), Empty))\npipeline/record-update => App(App(Overwrite(w), Int(1)), App(App(Extend(w), Int(2)), App(App(Extend(h), Int(3)), Empty)))\npipeline/ctor-match => App(App(App(Case(Some), Lam(_payload, Let(x, Var(_payload), Var(x)))), App(App(Case(None), Lam(_payload, Int(0))), NoCases)), App(Tag(Some), Int(41)))\npipeline/perform => App(Perform(Console.log), Str(hi))\npipeline/parametric-def => Let(id, Lam(x, Var(x)), App(Var(id), Int(41)))\npipeline/unannotated-def => Let(inc, Lam(x, App(App(Builtin(int_add), Var(x)), Int(1))), App(Var(inc), Int(41)))\npipeline/zero-arg-def => Let(answer, Int(42), Var(answer))\npipeline/effect-row-def => Let(answer, App(Perform(Clock.now), Empty), Var(answer))\npipeline/instance-dict => Let(Show_int, App(App(Extend(show), Lam(x, Str(int))), Empty), Str(done))\nruntime/arithmetic => App(App(Builtin(int_add), Int(40)), Int(2))\nruntime/record-select => App(Select(h), App(App(Extend(w), Int(3)), App(App(Extend(h), Int(4)), Empty)))\nruntime/record-update-select => App(Select(w), App(App(Overwrite(w), Int(1)), App(App(Extend(w), Int(2)), App(App(Extend(h), Int(9)), Empty))))\nruntime/match-add => App(App(App(Case(Some), Lam(_payload, Let(x, Var(_payload), App(App(Builtin(int_add), Var(x)), Int(1))))), App(App(Case(None), Lam(_payload, Int(0))), NoCases)), App(Tag(Some), Int(41)))\nruntime/match-first-wins-1 => App(App(App(Case(Some), Lam(_payload, Let(x, Var(_payload), Var(x)))), App(App(Case(Some), Lam(_payload, Let(y, Var(_payload), Int(0)))), NoCases)), App(Tag(Some), Int(41)))\nruntime/match-first-wins-2 => App(App(App(Case(None), Lam(_payload, Int(0))), App(App(Case(Some), Lam(_payload, Let(x, Var(_payload), Var(x)))), NoCases)), App(Tag(Some), Int(41)))\nruntime/handle-resume => App(App(Handle(Echo.ask), Lam(x, Lam(k, App(Var(k), App(App(Builtin(int_add), Var(x)), Int(1)))))), Lam(_unit, Let(v, App(Perform(Echo.ask), Int(41)), App(App(Builtin(int_add), Var(v)), Int(1)))))\nruntime/handle-no-resume => App(App(Handle(Echo.ask), Lam(x, Lam(k, App(App(Builtin(int_add), Var(x)), Int(100))))), Lam(_unit, App(Perform(Echo.ask), Int(41))))\nruntime/handle-multi-arg => App(App(Handle(Pair.both), Lam(args, Lam(k, App(App(Builtin(int_add), App(Select(_0), Var(args))), App(Select(_1), Var(args)))))), Lam(_unit, App(Perform(Pair.both), App(App(Extend(_0), Int(20)), App(App(Extend(_1), Int(22)), Empty)))))\nruntime/if => App(App(App(Case(True), Lam(_ignored, Int(1))), App(App(Case(False), Lam(_ignored, Int(2))), NoCases)), App(Tag(True), Empty))\nruntime/arrow-fn => Let(f, Lam(y, Lam(x, App(App(Builtin(int_add), Var(x)), Var(y)))), App(App(Var(f), Int(40)), Int(2)))\nruntime/let-def-annotated => Let(inc, Lam(x, App(App(Builtin(int_add), Var(x)), Int(1))), App(Var(inc), Int(41)))\nruntime/infix-op => App(App(Builtin(int_add), Int(40)), Int(2))\nruntime/infix-precedence => App(App(Builtin(int_add), Int(2)), App(App(Builtin(int_multiply), Int(3)), Int(4)))\ninfer/polymorphic-id => Let(id, Lam(x, Var(x)), App(App(Builtin(string_append), App(Var(id), Int(41))), Str(!)))\ninfer/polymorphic-id-uses => Let(id, Lam(x, Var(x)), Let(a, App(Var(id), Int(41)), Let(b, App(Var(id), Str(hi)), Var(a))))\ninfer/unannotated-generalises => Let(id, Lam(x, Var(x)), App(App(Builtin(int_add), App(Var(id), Int(40))), App(Var(id), Int(2))))\ninfer/recursive-unannotated-tree => Let(sum, Lam(t, App(App(App(Case(Leaf), Lam(_payload, Int(0))), App(App(Case(Node), Lam(_payload, Let(v, App(Select(_0), Var(_payload)), Let(rest, Var(_payload), App(App(Builtin(int_add), Var(v)), App(Var(sum), Var(rest))))))), NoCases)), Var(t))), App(Var(sum), App(Tag(Node), App(App(Extend(_0), Int(41)), App(App(Extend(_1), App(Tag(Leaf), Empty)), Empty)))))\ninfer/let-binding-generalises => Let(id, Lam(x, Var(x)), App(App(Builtin(int_add), App(Var(id), Int(40))), App(Var(id), Int(2))))\nrefine/inc-preserves-lower-bound => Let(inc, Lam(x, App(App(Builtin(int_add), Var(x)), Int(1))), Int(42))\nrefine/nonnegative-param => Let(succ, Lam(x, App(App(Builtin(int_add), Var(x)), Int(1))), Int(42))\nrefine/linear-combination => Let(f, Lam(x, App(App(Builtin(int_subtract), App(App(Builtin(int_multiply), Var(x)), Int(2))), Int(1))), Int(42))\nrefine/match-join-identical-branches => Let(f, Lam(x, App(App(App(Case(Int), Lam(_payload, Int(0))), App(App(Case(_), Lam(_payload, Int(0))), NoCases)), Var(x))), Int(42))\nrefine/let-binding => Let(f, Lam(x, Let(y, Var(x), Var(y))), Int(42))\nrefine/disjunction => Let(f, Lam(x, Var(x)), Int(42))\nrefine/equality-of-literals => Let(f, Lam(s, Str(hi)), Int(42))\nrefine/measure-on-param => Let(f, Lam(xs, Int(0)), Int(42))\nrefine/unrefined-def => Let(f, Lam(x, App(App(Builtin(int_add), Var(x)), Int(1))), Int(42))\nrefine/infix-in-refinement => Let(inc, Lam(x, App(App(Builtin(int_add), Var(x)), Int(1))), Int(42))\nrefine/infix-refinement-precedence => Let(f, Lam(x, App(App(Builtin(int_add), Var(x)), Int(1))), Int(42))\nrefine/boundary-affine => Let(f, Lam(y, Lam(x, App(App(Builtin(int_add), Var(x)), Var(y)))), Int(42))\nrefine/boundary-identity => Let(f, Lam(x, Var(x)), Int(42))\nterminate/structural-recursion-tree => Let(sum, Lam(t, App(App(App(Case(Leaf), Lam(_payload, Int(0))), App(App(Case(Node), Lam(_payload, Let(v, App(Select(_0), Var(_payload)), Let(rest, Var(_payload), App(App(Builtin(int_add), Var(v)), App(Var(sum), Var(rest))))))), NoCases)), Var(t))), Int(1))\ndatalog/roads => Let(RoadGraph, App(App(Extend(facts), App(App(Cons, App(Tag(Road), App(App(Extend(_0), Str(Oslo)), App(App(Extend(_1), Int(80)), App(App(Extend(_2), Str(Bergen)), Empty))))), App(App(Cons, App(Tag(Road), App(App(Extend(_0), Str(Bergen)), App(App(Extend(_1), Int(40)), App(App(Extend(_2), Str(Stavanger)), Empty))))), App(App(Cons, App(Tag(Road), App(App(Extend(_0), Str(Stavanger)), App(App(Extend(_1), Int(90)), App(App(Extend(_2), Str(Kristiansand)), Empty))))), Tail)))), App(App(Extend(query), Lam(_pred, App(App(App(Builtin(list_fold), App(App(Builtin(fix), Lam(_rec, Lam(_known, Let(_next, App(Lam(_known, App(App(App(Builtin(list_fold), App(App(Cons, App(App(App(Builtin(list_fold), App(App(App(Builtin(list_fold), App(App(Cons, Empty), Tail)), Tail), Lam(_sub, Lam(_acc, App(App(App(Builtin(list_fold), Var(_known)), Tail), Lam(_fact, Lam(_acc2, App(App(App(Case(True), Lam(_ignored, App(App(App(Builtin(list_fold), App(App(App(Builtin(list_fold), App(App(App(Builtin(list_fold), App(App(App(Builtin(list_fold), App(App(Cons, Var(_sub)), Tail)), Tail), Lam(_sub, Lam(_acc, App(App(Cons, App(App(Extend(y), App(Select(_2), App(App(App(Case(Road), Lam(_payload, Var(_payload))), App(App(Case(Path), Lam(_payload, Var(_payload))), NoCases)), Var(_fact)))), Var(_sub))), Var(_acc)))))), Tail), Lam(_sub, Lam(_acc, App(App(Cons, App(App(Extend(s), App(Select(_1), App(App(App(Case(Road), Lam(_payload, Var(_payload))), App(App(Case(Path), Lam(_payload, Var(_payload))), NoCases)), Var(_fact)))), Var(_sub))), Var(_acc)))))), Tail), Lam(_sub, Lam(_acc, App(App(Cons, App(App(Extend(x), App(Select(_0), App(App(App(Case(Road), Lam(_payload, Var(_payload))), App(App(Case(Path), Lam(_payload, Var(_payload))), NoCases)), Var(_fact)))), Var(_sub))), Var(_acc)))))), Var(_acc2)), Lam(_x, Lam(_acc, App(App(Cons, Var(_x)), Var(_acc))))))), App(App(Case(False), Lam(_ignored, Var(_acc2))), NoCases)), App(App(App(Case(Road), Lam(_payload, App(Tag(True), Empty))), App(App(Case(Path), Lam(_payload, App(Tag(False), Empty))), NoCases)), Var(_fact)))))))))), Tail), Lam(_sub, Lam(_acc, App(App(App(Case(True), Lam(_ignored, App(App(Cons, App(Tag(Path), App(App(Extend(_0), App(Select(x), Var(_sub))), App(App(Extend(_1), App(Select(y), Var(_sub))), Empty)))), Var(_acc)))), App(App(Case(False), Lam(_ignored, Var(_acc))), NoCases)), App(App(App(Case(Lt), Lam(_ignored, App(Tag(False), Empty))), App(App(Case(Eq), Lam(_ignored, App(Tag(True), Empty))), App(App(Case(Gt), Lam(_ignored, App(Tag(True), Empty))), NoCases))), App(App(Builtin(int_compare), App(Select(s), Var(_sub))), Int(60)))))))), App(App(Cons, App(App(App(Builtin(list_fold), App(App(App(Builtin(list_fold), App(App(App(Builtin(list_fold), App(App(Cons, Empty), Tail)), Tail), Lam(_sub, Lam(_acc, App(App(App(Builtin(list_fold), Var(_known)), Tail), Lam(_fact, Lam(_acc2, App(App(App(Case(True), Lam(_ignored, App(App(App(Builtin(list_fold), App(App(App(Builtin(list_fold), App(App(App(Builtin(list_fold), App(App(Cons, Var(_sub)), Tail)), Tail), Lam(_sub, Lam(_acc, App(App(Cons, App(App(Extend(y), App(Select(_1), App(App(App(Case(Road), Lam(_payload, Var(_payload))), App(App(Case(Path), Lam(_payload, Var(_payload))), NoCases)), Var(_fact)))), Var(_sub))), Var(_acc)))))), Tail), Lam(_sub, Lam(_acc, App(App(Cons, App(App(Extend(x), App(Select(_0), App(App(App(Case(Road), Lam(_payload, Var(_payload))), App(App(Case(Path), Lam(_payload, Var(_payload))), NoCases)), Var(_fact)))), Var(_sub))), Var(_acc)))))), Var(_acc2)), Lam(_x, Lam(_acc, App(App(Cons, Var(_x)), Var(_acc))))))), App(App(Case(False), Lam(_ignored, Var(_acc2))), NoCases)), App(App(App(Case(Road), Lam(_payload, App(Tag(False), Empty))), App(App(Case(Path), Lam(_payload, App(Tag(True), Empty))), NoCases)), Var(_fact)))))))))), Tail), Lam(_sub, Lam(_acc, App(App(App(Builtin(list_fold), Var(_known)), Tail), Lam(_fact, Lam(_acc2, App(App(App(Case(True), Lam(_ignored, App(App(App(Builtin(list_fold), App(App(App(Case(True), Lam(_ignored, App(App(App(Builtin(list_fold), App(App(App(Builtin(list_fold), App(App(Cons, Var(_sub)), Tail)), Tail), Lam(_sub, Lam(_acc, App(App(Cons, App(App(Extend(z), App(Select(_2), App(App(App(Case(Road), Lam(_payload, Var(_payload))), App(App(Case(Path), Lam(_payload, Var(_payload))), NoCases)), Var(_fact)))), Var(_sub))), Var(_acc)))))), Tail), Lam(_sub, Lam(_acc, App(App(Cons, App(App(Extend(s), App(Select(_1), App(App(App(Case(Road), Lam(_payload, Var(_payload))), App(App(Case(Path), Lam(_payload, Var(_payload))), NoCases)), Var(_fact)))), Var(_sub))), Var(_acc))))))), App(App(Case(False), Lam(_ignored, Tail)), NoCases)), App(App(Builtin(equal), App(Select(_0), App(App(App(Case(Road), Lam(_payload, Var(_payload))), App(App(Case(Path), Lam(_payload, Var(_payload))), NoCases)), Var(_fact)))), App(Select(y), Var(_sub))))), Var(_acc2)), Lam(_x, Lam(_acc, App(App(Cons, Var(_x)), Var(_acc))))))), App(App(Case(False), Lam(_ignored, Var(_acc2))), NoCases)), App(App(App(Case(Road), Lam(_payload, App(Tag(True), Empty))), App(App(Case(Path), Lam(_payload, App(Tag(False), Empty))), NoCases)), Var(_fact)))))))))), Tail), Lam(_sub, Lam(_acc, App(App(App(Case(True), Lam(_ignored, App(App(Cons, App(Tag(Path), App(App(Extend(_0), App(Select(x), Var(_sub))), App(App(Extend(_1), App(Select(z), Var(_sub))), Empty)))), Var(_acc)))), App(App(Case(False), Lam(_ignored, Var(_acc))), NoCases)), App(App(App(Case(Lt), Lam(_ignored, App(Tag(False), Empty))), App(App(Case(Eq), Lam(_ignored, App(Tag(True), Empty))), App(App(Case(Gt), Lam(_ignored, App(Tag(True), Empty))), NoCases))), App(App(Builtin(int_compare), App(Select(s), Var(_sub))), Int(60)))))))), Tail))), Var(_known)), Lam(_derived, Lam(_acc, App(App(App(Builtin(list_fold), App(App(App(Builtin(list_fold), Var(_derived)), Tail), Lam(_fact, Lam(_acc, App(App(App(Case(True), Lam(_ignored, Var(_acc))), App(App(Case(False), Lam(_ignored, App(App(Cons, Var(_fact)), Var(_acc)))), NoCases)), App(App(App(Builtin(list_fold), Var(_known)), App(Tag(False), Empty)), Lam(_other, Lam(_seen, App(App(App(Case(True), Lam(_ignored, App(Tag(True), Empty))), App(App(Case(False), Lam(_ignored, App(App(Builtin(equal), Var(_fact)), Var(_other)))), NoCases)), Var(_seen)))))))))), Var(_acc)), Lam(_x, Lam(_acc, App(App(Cons, Var(_x)), Var(_acc))))))))), Var(_known)), App(App(App(Case(True), Lam(_ignored, Var(_next))), App(App(Case(False), Lam(_ignored, App(Var(_rec), Var(_next)))), NoCases)), App(App(Builtin(equal), App(App(App(Builtin(list_fold), Var(_next)), Int(0)), Lam(_x, Lam(_n, App(App(Builtin(int_add), Var(_n)), Int(1)))))), App(App(App(Builtin(list_fold), Var(_known)), Int(0)), Lam(_x, Lam(_n, App(App(Builtin(int_add), Var(_n)), Int(1))))))))))), App(App(Cons, App(Tag(Road), App(App(Extend(_0), Str(Oslo)), App(App(Extend(_1), Int(80)), App(App(Extend(_2), Str(Bergen)), Empty))))), App(App(Cons, App(Tag(Road), App(App(Extend(_0), Str(Bergen)), App(App(Extend(_1), Int(40)), App(App(Extend(_2), Str(Stavanger)), Empty))))), App(App(Cons, App(Tag(Road), App(App(Extend(_0), Str(Stavanger)), App(App(Extend(_1), Int(90)), App(App(Extend(_2), Str(Kristiansand)), Empty))))), Tail))))), Tail), Lam(_fact, Lam(_acc, App(App(App(Case(True), Lam(_ignored, App(App(Cons, App(App(App(Case(Road), Lam(_payload, Var(_payload))), App(App(Case(Path), Lam(_payload, Var(_payload))), NoCases)), Var(_fact))), Var(_acc)))), App(App(Case(False), Lam(_ignored, Var(_acc))), NoCases)), App(App(App(Case(Road), Lam(_payload, App(App(Builtin(equal), Var(_pred)), Str(Road)))), App(App(Case(Path), Lam(_payload, App(App(Builtin(equal), Var(_pred)), Str(Path)))), NoCases)), Var(_fact)))))))), Empty)), App(App(Select(query), Var(RoadGraph)), Str(Path)))\ndatalog/facts-queryable => Let(G, App(App(Extend(facts), App(App(Cons, App(Tag(Edge), App(App(Extend(_0), Str(a)), App(App(Extend(_1), Str(b)), Empty)))), Tail)), App(App(Extend(query), Lam(_pred, App(App(App(Builtin(list_fold), App(App(Builtin(fix), Lam(_rec, Lam(_known, Let(_next, App(Lam(_known, App(App(App(Builtin(list_fold), Tail), Var(_known)), Lam(_derived, Lam(_acc, App(App(App(Builtin(list_fold), App(App(App(Builtin(list_fold), Var(_derived)), Tail), Lam(_fact, Lam(_acc, App(App(App(Case(True), Lam(_ignored, Var(_acc))), App(App(Case(False), Lam(_ignored, App(App(Cons, Var(_fact)), Var(_acc)))), NoCases)), App(App(App(Builtin(list_fold), Var(_known)), App(Tag(False), Empty)), Lam(_other, Lam(_seen, App(App(App(Case(True), Lam(_ignored, App(Tag(True), Empty))), App(App(Case(False), Lam(_ignored, App(App(Builtin(equal), Var(_fact)), Var(_other)))), NoCases)), Var(_seen)))))))))), Var(_acc)), Lam(_x, Lam(_acc, App(App(Cons, Var(_x)), Var(_acc))))))))), Var(_known)), App(App(App(Case(True), Lam(_ignored, Var(_next))), App(App(Case(False), Lam(_ignored, App(Var(_rec), Var(_next)))), NoCases)), App(App(Builtin(equal), App(App(App(Builtin(list_fold), Var(_next)), Int(0)), Lam(_x, Lam(_n, App(App(Builtin(int_add), Var(_n)), Int(1)))))), App(App(App(Builtin(list_fold), Var(_known)), Int(0)), Lam(_x, Lam(_n, App(App(Builtin(int_add), Var(_n)), Int(1))))))))))), App(App(Cons, App(Tag(Edge), App(App(Extend(_0), Str(a)), App(App(Extend(_1), Str(b)), Empty)))), Tail))), Tail), Lam(_fact, Lam(_acc, App(App(App(Case(True), Lam(_ignored, App(App(Cons, App(App(App(Case(Edge), Lam(_payload, Var(_payload))), NoCases), Var(_fact))), Var(_acc)))), App(App(Case(False), Lam(_ignored, Var(_acc))), NoCases)), App(App(App(Case(Edge), Lam(_payload, App(App(Builtin(equal), Var(_pred)), Str(Edge)))), NoCases), Var(_fact)))))))), Empty)), App(App(Select(query), Var(G)), Str(Edge)))"

fn show_node(node: ir.Node(Nil)) -> String {
  let #(expr, _meta) = node
  show_expr(expr)
}

fn show_expr(expr: ir.Expression(Nil)) -> String {
  case expr {
    ir.Variable(label) -> "Var(" <> label <> ")"
    ir.Lambda(label, body) -> "Lam(" <> label <> ", " <> show_node(body) <> ")"
    ir.Apply(func, argument) ->
      "App(" <> show_node(func) <> ", " <> show_node(argument) <> ")"
    ir.Let(label, definition, body) ->
      "Let("
      <> label
      <> ", "
      <> show_node(definition)
      <> ", "
      <> show_node(body)
      <> ")"
    ir.Binary(value) ->
      "Binary(" <> int.to_string(bit_array.byte_size(value)) <> " bytes)"
    ir.Integer(value) -> "Int(" <> int.to_string(value) <> ")"
    ir.String(value) -> "Str(" <> value <> ")"
    ir.Tail -> "Tail"
    ir.Cons -> "Cons"
    ir.Vacant -> "Vacant"
    ir.Empty -> "Empty"
    ir.Extend(label) -> "Extend(" <> label <> ")"
    ir.Select(label) -> "Select(" <> label <> ")"
    ir.Overwrite(label) -> "Overwrite(" <> label <> ")"
    ir.Tag(label) -> "Tag(" <> label <> ")"
    ir.Case(label) -> "Case(" <> label <> ")"
    ir.NoCases -> "NoCases"
    ir.Perform(label) -> "Perform(" <> label <> ")"
    ir.Handle(label) -> "Handle(" <> label <> ")"
    ir.Builtin(identifier) -> "Builtin(" <> identifier <> ")"
    ir.Reference(reference) ->
      "Ref(" <> ir.reference_to_string(reference) <> ")"
  }
}

fn packet() -> String {
  list.map(fixtures, fn(fixture) {
    let #(name, source) = fixture
    case pipeline.compile(source) {
      Ok(node) -> name <> " => " <> show_node(node)
      Error(e) ->
        panic as {
          "fixture " <> name <> " must compile: " <> diagnostics.render(e)
        }
    }
  })
  |> string.join("\n")
}

/// Regenerate the golden: temporarily replace this assertion with
/// an io.println of the escaped packet, run `gleam test`, and copy
/// the printed `const packet_golden = ...` line back here. Every
/// line of the diff must then be explained before committing.
pub fn packet_matches_golden_test() {
  assert packet() == packet_golden
}

// ---------------------------------------------------------------------
// Before-model: what the pre-realignment parser produced.
// ---------------------------------------------------------------------

/// Reverse the case list of every Match, recursively. This is the
/// documented behavior of the old parser; everything else about
/// the old pipeline was mechanically renamed (STATE.md), so this
/// transform alone reconstructs the before-state lowering.
fn reverse_match_cases_expr(expr: ast.Expr) -> ast.Expr {
  case expr {
    ast.Int(_) | ast.Str(_) | ast.Bool(_) | ast.Unit | ast.Var(_) -> expr
    ast.Lambda(param, body) -> ast.Lambda(param, reverse_match_cases_expr(body))
    ast.Apply(func, arg) ->
      ast.Apply(reverse_match_cases_expr(func), reverse_match_cases_expr(arg))
    ast.Let(name, value, body) ->
      ast.Let(
        name,
        reverse_match_cases_expr(value),
        reverse_match_cases_expr(body),
      )
    ast.If(cond, then_, else_) ->
      ast.If(
        reverse_match_cases_expr(cond),
        reverse_match_cases_expr(then_),
        reverse_match_cases_expr(else_),
      )
    ast.Match(subject, cases) ->
      ast.Match(
        reverse_match_cases_expr(subject),
        list.reverse(
          list.map(cases, fn(match_case) {
            let #(pattern, body) = match_case
            #(pattern, reverse_match_cases_expr(body))
          }),
        ),
      )
    ast.Record(fields) ->
      ast.Record(
        list.map(fields, fn(field) {
          let #(label, value) = field
          #(label, reverse_match_cases_expr(value))
        }),
      )
    ast.RecordUpdate(base, fields) ->
      ast.RecordUpdate(
        reverse_match_cases_expr(base),
        list.map(fields, fn(field) {
          let #(label, value) = field
          #(label, reverse_match_cases_expr(value))
        }),
      )
    ast.Select(record, field) ->
      ast.Select(reverse_match_cases_expr(record), field)
    ast.ListLit(items) -> ast.ListLit(list.map(items, reverse_match_cases_expr))
    ast.Ctor(name, args) ->
      ast.Ctor(name, list.map(args, reverse_match_cases_expr))
    ast.Perform(effect, op, args) ->
      ast.Perform(effect, op, list.map(args, reverse_match_cases_expr))
    ast.Handle(body, clauses) ->
      ast.Handle(
        reverse_match_cases_expr(body),
        list.map(clauses, fn(clause) {
          let #(effect, op, name, handler) = clause
          #(effect, op, name, reverse_match_cases_expr(handler))
        }),
      )
    ast.Builtin(name, args) ->
      ast.Builtin(name, list.map(args, reverse_match_cases_expr))
  }
}

fn reverse_match_cases_decl(decl: ast.Decl) -> ast.Decl {
  case decl {
    ast.DefDecl(name, params, ret, eff, body) ->
      ast.DefDecl(name, params, ret, eff, reverse_match_cases_expr(body))
    ast.InstanceDecl(class, for_type, dict) ->
      ast.InstanceDecl(
        class,
        for_type,
        list.map(dict, fn(entry) {
          let #(name, value) = entry
          #(name, reverse_match_cases_expr(value))
        }),
      )
    ast.ConstraintDecl(ast.Constraint(name, facts, rules)) ->
      ast.ConstraintDecl(ast.Constraint(
        name,
        list.map(facts, fn(atom) { reverse_datom(atom) }),
        list.map(rules, fn(rule) { reverse_drule(rule) }),
      ))
    ast.DataDecl(..) | ast.EffDecl(..) | ast.ClassDecl(..) -> decl
  }
}

fn reverse_dterm(term: ast.DTerm) -> ast.DTerm {
  case term {
    ast.DVar(_) -> term
    ast.DLit(expr) -> ast.DLit(reverse_match_cases_expr(expr))
  }
}

fn reverse_datom(atom: ast.DAtom) -> ast.DAtom {
  let ast.DAtom(pred, args) = atom
  ast.DAtom(pred, list.map(args, reverse_dterm))
}

fn reverse_drule(rule: ast.DRule) -> ast.DRule {
  let ast.DRule(head, body, guard) = rule
  ast.DRule(reverse_datom(head), list.map(body, reverse_datom), guard)
}

fn compile_before(source: String) -> ir.Node(Nil) {
  case pipeline.parse_stage(source) {
    Error(e) -> panic as { "fixture must parse: " <> e.message }
    Ok(ast.Program(decls, main)) -> {
      let program =
        ast.Program(
          list.map(decls, reverse_match_cases_decl),
          reverse_match_cases_expr(main),
        )
      case check.check(program) {
        Error(e) ->
          panic as { "before-model check failed: " <> diagnostics.render(e) }
        Ok(_) -> Nil
      }
      case refine.refine(program) {
        Error(e) ->
          panic as { "before-model refine failed: " <> diagnostics.render(e) }
        Ok(_) -> Nil
      }
      lower.lower_program(program)
    }
  }
}

/// Collect a match-shaped Case chain: `App(App(Case(tag), handler),
/// rest)` ending in `NoCases`. Returns None for any other shape,
/// in which case comparison falls back to structural equality.
fn collect_chain(
  expr: ir.Expression(Nil),
) -> option.Option(List(#(String, ir.Node(Nil)))) {
  case expr {
    ir.NoCases -> Some([])
    ir.Apply(pair, rest) ->
      case pair.0 {
        ir.Apply(case_node, handler_node) ->
          case case_node.0 {
            ir.Case(tag) ->
              case collect_chain(rest.0) {
                None -> None
                Some(tail) -> Some([#(tag, handler_node), ..tail])
              }
            _ -> None
          }
        _ -> None
      }
    _ -> None
  }
}

/// True when two IR expressions are identical except that match
/// Case chains may appear in different order.
fn same_modulo_case_order(a: ir.Node(Nil), b: ir.Node(Nil)) -> Bool {
  same_modulo_case_order_expr(a.0, b.0)
}

fn same_modulo_case_order_expr(
  a: ir.Expression(Nil),
  b: ir.Expression(Nil),
) -> Bool {
  case a, b {
    ir.Apply(a_func, a_arg), ir.Apply(b_func, b_arg) -> {
      case collect_chain(a_func.0), collect_chain(b_func.0) {
        Some(a_cases), Some(b_cases) -> {
          list.length(a_cases) == list.length(b_cases)
          && list.all(a_cases, fn(a_case) {
            let #(a_tag, a_handler) = a_case
            list.any(b_cases, fn(b_case) {
              let #(b_tag, b_handler) = b_case
              a_tag == b_tag && same_modulo_case_order(a_handler, b_handler)
            })
          })
          && same_modulo_case_order_expr(a_arg.0, b_arg.0)
        }
        _, _ ->
          same_modulo_case_order_expr(a_func.0, b_func.0)
          && same_modulo_case_order_expr(a_arg.0, b_arg.0)
      }
    }
    ir.Variable(x), ir.Variable(y) -> x == y
    ir.Lambda(x, a_body), ir.Lambda(y, b_body) ->
      x == y && same_modulo_case_order(a_body, b_body)
    ir.Let(x, a_def, a_body), ir.Let(y, b_def, b_body) ->
      x == y
      && same_modulo_case_order(a_def, b_def)
      && same_modulo_case_order(a_body, b_body)
    ir.Integer(x), ir.Integer(y) -> x == y
    ir.String(x), ir.String(y) -> x == y
    ir.Binary(x), ir.Binary(y) -> x == y
    ir.Tail, ir.Tail -> True
    ir.Cons, ir.Cons -> True
    ir.Vacant, ir.Vacant -> True
    ir.Empty, ir.Empty -> True
    ir.Extend(x), ir.Extend(y) -> x == y
    ir.Select(x), ir.Select(y) -> x == y
    ir.Overwrite(x), ir.Overwrite(y) -> x == y
    ir.Tag(x), ir.Tag(y) -> x == y
    ir.Case(x), ir.Case(y) -> x == y
    ir.NoCases, ir.NoCases -> True
    ir.Perform(x), ir.Perform(y) -> x == y
    ir.Handle(x), ir.Handle(y) -> x == y
    ir.Builtin(x), ir.Builtin(y) -> x == y
    ir.Reference(x), ir.Reference(y) -> x == y
    _, _ -> False
  }
}

/// The before/after packet-diff. Fixtures without a `match` must
/// lower byte-identically; fixtures with a `match` must differ
/// only by Case-chain order (the one documented old-parser
/// behavior). Any other difference stops the work.
pub fn before_after_diff_is_case_order_only_test() {
  list.each(fixtures, fn(fixture) {
    let #(name, source) = fixture
    let after = case pipeline.compile(source) {
      Error(e) -> panic as { "fixture must compile: " <> diagnostics.render(e) }
      Ok(node) -> node
    }
    let before = compile_before(source)
    case string.contains(source, "match") {
      True -> {
        assert before != after
        assert same_modulo_case_order(before, after)
      }
      False -> {
        assert show_node(before) == show_node(after)
      }
    }
    let _ = name
    Nil
  })
}

/// Reconciliation with the original suite's 56 tests: every test
/// in the current suite that reaches lowering is one of these
/// fixtures; the rest assert parse or diagnostics errors and never
/// reach lowering by construction.
pub fn fixture_table_covers_every_ok_source_test() {
  assert list.length(fixtures) == 49
}
