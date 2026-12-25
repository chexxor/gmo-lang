import gleam/int
import gleeunit
import gleeunit/should
import spike/dict_insert
import spike/hygiene
import spike/kind_gen
import spike/kind_vars
import spike/kinds
import spike/least_depth
import spike/order
import spike/prelude
import spike/record_merge
import spike/scope
import spike/termination
import spike/typed_macro

pub fn main() {
  gleeunit.main()
}

// --- M3: termination -------------------------------------------

pub fn strictly_smaller_accepts_list_list_test() {
  let functors = [termination.StripList("Show_list")]
  termination.resolve_strictly_smaller(
    termination.List(termination.List(termination.Int)),
    functors,
  )
  |> should.equal(Ok(["Show_list", "Show_list", "base_int"]))
}

pub fn strictly_smaller_rejects_show_it_test() {
  let functors = [termination.Identity("Show_it")]
  termination.resolve_strictly_smaller(
    termination.List(termination.Int),
    functors,
  )
  |> should.equal(Error(termination.Termination))
}

pub fn fuel_reports_exhaustion_not_termination_test() {
  let functors = [termination.Identity("Show_it")]
  termination.resolve_fuel(termination.List(termination.Int), functors, 3)
  |> should.equal(Error(termination.OutOfFuel))
}

pub fn fuel_report_show_it_names_bound_and_constraint_test() {
  let functors = [termination.Identity("Show_it")]
  termination.resolve_fuel_report(
    termination.List(termination.Int),
    functors,
    3,
  )
  |> should.equal(
    Error(termination.Exhausted(
      fuel: 3,
      target: termination.List(termination.Int),
    )),
  )
}

pub fn fuel_report_show_it_exhausts_at_default_bound_test() {
  let functors = [termination.Identity("Show_it")]
  termination.resolve_fuel_report(
    termination.List(termination.Int),
    functors,
    termination.default_fuel,
  )
  |> should.equal(
    Error(termination.Exhausted(
      fuel: termination.default_fuel,
      target: termination.List(termination.Int),
    )),
  )
}

pub fn fuel_report_accepts_stripping_functor_test() {
  let functors = [termination.StripList("Show_list")]
  termination.resolve_fuel_report(
    termination.List(termination.List(termination.Int)),
    functors,
    termination.default_fuel,
  )
  |> should.equal(Ok(["Show_list", "Show_list", "base_int"]))
}

pub fn fuel_accepts_list_list_test() {
  let functors = [termination.StripList("Show_list")]
  termination.resolve_fuel(
    termination.List(termination.List(termination.Int)),
    functors,
    10,
  )
  |> should.equal(Ok(["Show_list", "Show_list", "base_int"]))
}

// --- M2: resolution order --------------------------------------

pub fn left_to_right_resolves_sqrt_double_test() {
  order.resolve_left_to_right(order.sqrt_double())
  |> should.equal(Ok("float"))
}

pub fn left_to_right_rejects_double_sqrt_test() {
  order.resolve_left_to_right(order.double_sqrt())
  |> should.equal(Error(order.Ambiguous("double")))
}

pub fn fallback_cost_is_one_extra_traversal_and_retry_test() {
  // sqrt(double x): outer resolves first in both
  // strategies — 2 attempts each, no fallback paid.
  order.resolve_left_to_right_counted(order.sqrt_double())
  |> should.equal(#(Ok("float"), 2))
  order.resolve_breadth_first_counted(order.sqrt_double())
  |> should.equal(#(Ok("float"), 2))
  // double(sqrt x): left-to-right gives up after 1
  // attempt; the fallback pays one argument traversal
  // plus one outer retry (3 attempts total) and succeeds.
  order.resolve_left_to_right_counted(order.double_sqrt())
  |> should.equal(#(Error(order.Ambiguous("double")), 1))
  order.resolve_breadth_first_counted(order.double_sqrt())
  |> should.equal(#(Ok("float"), 3))
}

pub fn breadth_first_resolves_double_sqrt_test() {
  order.resolve_breadth_first(order.double_sqrt())
  |> should.equal(Ok("float"))
}

// --- M4/M6: scope precedence -----------------------------------

pub fn local_shadows_table_and_published_test() {
  let entries = [
    scope.Entry(scope.Published, "show_int"),
    scope.Entry(scope.Table, "show_int"),
    scope.Entry(scope.Local, "show_int"),
  ]
  scope.resolve(entries, "show_int")
  |> should.equal(Ok(scope.Entry(scope.Local, "show_int")))
}

pub fn two_published_same_head_is_ambiguous_test() {
  let entries = [
    scope.Entry(scope.Published, "show_int"),
    scope.Entry(scope.Published, "show_int"),
  ]
  scope.resolve(entries, "show_int")
  |> should.equal(Error(scope.Ambiguous("show_int")))
}

pub fn missing_head_is_missing_test() {
  scope.resolve([], "show_int")
  |> should.equal(Error(scope.Missing("show_int")))
}

// --- F1: kinds --------------------------------------------------

pub fn kind_of_list_of_integer_test() {
  kinds.kind_of(kinds.list_of(kinds.int()), [])
  |> should.equal(Ok(kinds.Star))
}

pub fn kind_of_nested_list_test() {
  kinds.kind_of(kinds.list_of(kinds.list_of(kinds.int())), [])
  |> should.equal(Ok(kinds.Star))
}

pub fn kind_of_bad_application_is_error_test() {
  kinds.kind_of(kinds.App(kinds.int(), kinds.int()), [])
  |> should.equal(Error("type application: constructor is not a type operator"))
}

pub fn kind_of_lam_binds_variable_test() {
  let ty = kinds.Lam("a", kinds.Star, kinds.list_of(kinds.Var("a")))
  kinds.kind_of(ty, [])
  |> should.equal(Ok(kinds.Arrow(kinds.Star, kinds.Star)))
}

// --- F5/F4: least-depth coherence and fuel ----------------------

fn show_givens() -> List(least_depth.Given) {
  [
    least_depth.Given("show_int", "ShowInt", []),
    least_depth.Given("show_list", "ShowList", ["ShowInt"]),
  ]
}

pub fn least_depth_unique_minimal_test() {
  least_depth.resolve("ShowList", show_givens(), 3)
  |> should.equal(Ok(["show_list", "show_int"]))
}

pub fn least_depth_tie_is_ambiguous_test() {
  let givens = [
    least_depth.Given("show_int_a", "ShowInt", []),
    least_depth.Given("show_int_b", "ShowInt", []),
  ]
  least_depth.resolve("ShowInt", givens, 3)
  |> should.equal(Error(least_depth.Ambiguous("ShowInt")))
}

// --- DI1: dictionary insertion from context ----------------

pub fn explicit_dictionary_specialises_via_field_type_test() {
  dict_insert.add_int_with(dict_insert.add_int(), 1, 2)
  |> should.equal(3)
  dict_insert.add_float_with(dict_insert.add_float(), 1.5, 2.5)
  |> should.equal(4.0)
}

pub fn insertion_finds_local_instance_by_head_test() {
  dict_insert.insert(dict_insert.standard_context(), "int")
  |> should.equal(Ok("add_int"))
  dict_insert.insert(dict_insert.standard_context(), "float")
  |> should.equal(Ok("add_float"))
}

pub fn insertion_falls_back_to_imported_package_test() {
  dict_insert.insert(dict_insert.standard_context(), "string")
  |> should.equal(Error(dict_insert.NoInstanceForHead("string")))
  dict_insert.insert(dict_insert.with_imported_string(), "string")
  |> should.equal(Ok("add_string"))
}

pub fn effect_carrying_instance_propagates_its_log_test() {
  dict_insert.traced_add(dict_insert.trace_int(), 1, 2)
  |> should.equal(#(3, "added 1 + 2"))
}

pub fn pair_dictionary_composes_two_instances_test() {
  let d = dict_insert.pair(dict_insert.add_int(), dict_insert.add_float())
  dict_insert.pair_add_int(d, 1, 2) |> should.equal(3)
  dict_insert.pair_add_float(d, 1.5, 2.5) |> should.equal(4.0)
}

pub fn wider_dictionary_narrows_to_generic_shape_test() {
  dict_insert.add_int_with(dict_insert.narrow(dict_insert.with_zero()), 1, 2)
  |> should.equal(3)
}

// --- H1: hygienic macros (sets of scopes) -----------------

pub fn introduced_binding_does_not_capture_user_tmp_test() {
  // User `tmp` bound with scope [1]; the macro-introduced
  // `tmp` carries scope [10]. A reference with scope [1, 10]
  // (inside the macro) must bind the introduced one; a
  // reference with only [1] must bind the user's.
  let bindings = [
    hygiene.Binding(
      name: "tmp",
      scopes: [10],
      span: hygiene.Span(start: 0, end: 0),
    ),
    hygiene.Binding(
      name: "tmp",
      scopes: [1],
      span: hygiene.Span(start: 0, end: 0),
    ),
  ]
  let inside =
    hygiene.Var(
      name: "tmp",
      scopes: [1, 10],
      span: hygiene.Span(start: 0, end: 0),
      origin: "user",
    )
  hygiene.resolve(inside, bindings)
  |> should.equal(
    Ok(hygiene.Binding(
      name: "tmp",
      scopes: [10],
      span: hygiene.Span(start: 0, end: 0),
    )),
  )
  let outside =
    hygiene.Var(
      name: "tmp",
      scopes: [1],
      span: hygiene.Span(start: 0, end: 0),
      origin: "user",
    )
  hygiene.resolve(outside, bindings)
  |> should.equal(
    Ok(hygiene.Binding(
      name: "tmp",
      scopes: [1],
      span: hygiene.Span(start: 0, end: 0),
    )),
  )
}

pub fn macro_introduced_binding_is_not_visible_outside_test() {
  let bindings = [
    hygiene.Binding(
      name: "tmp",
      scopes: [10],
      span: hygiene.Span(start: 0, end: 0),
    ),
  ]
  let user_ref =
    hygiene.Var(
      name: "tmp",
      scopes: [1],
      span: hygiene.Span(start: 0, end: 0),
      origin: "user",
    )
  hygiene.resolve(user_ref, bindings)
  |> should.equal(Error("unbound variable: tmp"))
}

pub fn canonicalisation_erases_scope_tokens_test() {
  let a =
    hygiene.Let(
      name: "tmp",
      scopes: [10],
      value: hygiene.Var(
        name: "x",
        scopes: [1],
        span: hygiene.Span(start: 0, end: 0),
        origin: "user",
      ),
      body: hygiene.Var(
        name: "tmp",
        scopes: [1, 10],
        span: hygiene.Span(start: 0, end: 0),
        origin: "macro",
      ),
      span: hygiene.Span(start: 0, end: 0),
    )
  let b =
    hygiene.Let(
      name: "tmp",
      scopes: [99],
      value: hygiene.Var(
        name: "x",
        scopes: [7],
        span: hygiene.Span(start: 0, end: 0),
        origin: "user",
      ),
      body: hygiene.Var(
        name: "tmp",
        scopes: [7, 99],
        span: hygiene.Span(start: 0, end: 0),
        origin: "macro",
      ),
      span: hygiene.Span(start: 0, end: 0),
    )
  hygiene.canonicalise(a) |> should.equal(hygiene.canonicalise(b))
}

pub fn expand_add_preserves_argument_scopes_test() {
  let pattern =
    hygiene.App(
      hygiene.App(
        hygiene.Var(
          name: "add",
          scopes: [],
          span: hygiene.Span(start: 0, end: 0),
          origin: "user",
        ),
        hygiene.Var(
          name: "x",
          scopes: [5],
          span: hygiene.Span(start: 0, end: 0),
          origin: "user",
        ),
      ),
      hygiene.Var(
        name: "y",
        scopes: [5],
        span: hygiene.Span(start: 0, end: 0),
        origin: "user",
      ),
    )
  case hygiene.expand_add(pattern) {
    Ok(expanded) ->
      hygiene.canonicalise(expanded)
      |> should.equal("app(app(var:op,var:x),var:y)")
    Error(_) -> should.fail()
  }
}

// --- T1: typed macros — expand first, then analyse ----------

pub fn expand_then_analyse_add_literals_test() {
  let span = hygiene.Span(start: 10, end: 20)
  typed_macro.expand_then_analyse(
    typed_macro.add_macro,
    typed_macro.Form("add", [typed_macro.IntLit(1), typed_macro.IntLit(2)]),
    span,
  )
  |> should.equal(Ok(3))
}

pub fn expansion_rejects_non_add_form_test() {
  typed_macro.add_macro(typed_macro.Form("sub", [typed_macro.IntLit(1)]))
  |> should.equal(Error("not an add invocation"))
}

pub fn analysis_rejects_unknown_variable_with_span_test() {
  let span = hygiene.Span(start: 10, end: 20)
  typed_macro.expand_then_analyse(
    typed_macro.add_macro,
    typed_macro.Form("add", [typed_macro.VarLit("x"), typed_macro.IntLit(2)]),
    span,
  )
  |> should.equal(Error("unknown variable at span 10-20"))
}

pub fn macro_is_a_plain_function_value_test() {
  // A macro is a value: it can be bound, passed, and
  // called like any function — no special syntax.
  let my_add: typed_macro.Macro = typed_macro.add_macro
  typed_macro.analyse(
    typed_macro.CoreAdd(typed_macro.CoreInt(1), typed_macro.CoreInt(2)),
    hygiene.Span(start: 0, end: 0),
  )
  |> should.equal(Ok(3))
  my_add(
    typed_macro.Form("add", [typed_macro.IntLit(40), typed_macro.IntLit(2)]),
  )
  |> should.equal(
    Ok(typed_macro.CoreAdd(typed_macro.CoreInt(40), typed_macro.CoreInt(2))),
  )
}

// --- P1: PureScript Prelude classes as records --------------

pub fn eq_int_dictionary_test() {
  prelude.eq_with(prelude.eq_int(), 1, 1) |> should.equal(True)
  prelude.eq_with(prelude.eq_int(), 1, 2) |> should.equal(False)
}

pub fn ord_int_dictionary_test() {
  prelude.compare_with(prelude.ord_int(), 1, 2) |> should.equal(prelude.LT)
  prelude.compare_with(prelude.ord_int(), 2, 2) |> should.equal(prelude.EQ)
  prelude.compare_with(prelude.ord_int(), 3, 2) |> should.equal(prelude.GT)
}

pub fn monoid_from_semigroup_and_empty_test() {
  let m = prelude.monoid_from_semigroup(prelude.semigroup_int(), 0)
  prelude.empty_of(m) |> should.equal(0)
  prelude.append_with(m, 1, 2) |> should.equal(3)
}

pub fn show_and_convert_dictionaries_test() {
  prelude.show_with(prelude.show_int(), 42) |> should.equal("42")
  prelude.convert_with(prelude.convert_int_float(), 3) |> should.equal(3.0)
}

pub fn functor_per_ab_dictionary_test() {
  let d = prelude.functor_list_int_float()
  prelude.map_with(d, fn(n) { int.to_float(n) }, [1, 2, 3])
  |> should.equal([1.0, 2.0, 3.0])
}

pub fn map_list_needs_no_dictionary_test() {
  prelude.map_list(fn(n) { n * 2 }, [1, 2, 3]) |> should.equal([2, 4, 6])
}

pub fn monad_per_ab_dictionary_test() {
  let d = prelude.monad_list_int_float()
  prelude.pure_with(d, 1.0) |> should.equal([1.0])
  prelude.bind_with(d, [1, 2], fn(n) { [int.to_float(n), int.to_float(n * 10)] })
  |> should.equal([1.0, 10.0, 2.0, 20.0])
}

// --- K3: kind variables × generalisation -----------------

pub fn kind_var_generalises_with_its_type_var_test() {
  let result =
    kind_vars.generalise(
      kinds.list_of(kinds.Var("a")),
      [kind_vars.TypeVar(name: "a", level: 2, kind: kind_vars.KVar("k"))],
      [kind_vars.KindVar(name: "k", level: 2)],
      1,
    )
  case result {
    Ok(scheme) -> {
      scheme.quantified_types |> should.equal([#("a", kind_vars.KVar("k"))])
      scheme.quantified_kinds |> should.equal(["k"])
    }
    Error(_) -> should.fail()
  }
}

pub fn captured_kind_var_blocks_generalisation_test() {
  let result =
    kind_vars.generalise(
      kinds.list_of(kinds.Var("a")),
      [kind_vars.TypeVar(name: "a", level: 2, kind: kind_vars.KVar("k"))],
      [kind_vars.KindVar(name: "k", level: 1)],
      1,
    )
  result |> should.equal(Error(kind_vars.CapturedKindVar("k")))
}

pub fn captured_kind_var_inside_arrow_blocks_generalisation_test() {
  let result =
    kind_vars.generalise(
      kinds.Var("f"),
      [
        kind_vars.TypeVar(
          name: "f",
          level: 2,
          kind: kind_vars.Arrow(kind_vars.KVar("k"), kind_vars.Star),
        ),
      ],
      [kind_vars.KindVar(name: "k", level: 1)],
      1,
    )
  result |> should.equal(Error(kind_vars.CapturedKindVar("k")))
}

pub fn captured_type_var_stays_free_with_kind_var_test() {
  let result =
    kind_vars.generalise(
      kinds.Var("a"),
      [kind_vars.TypeVar(name: "a", level: 1, kind: kind_vars.KVar("k"))],
      [kind_vars.KindVar(name: "k", level: 2)],
      1,
    )
  case result {
    Ok(scheme) -> {
      scheme.quantified_types |> should.equal([])
      scheme.free_types |> should.equal([#("a", kind_vars.KVar("k"))])
      scheme.quantified_kinds |> should.equal(["k"])
    }
    Error(_) -> should.fail()
  }
}

pub fn instantiate_maps_kind_var_consistently_test() {
  let result =
    kind_vars.generalise(
      kinds.Var("a"),
      [kind_vars.TypeVar(name: "a", level: 2, kind: kind_vars.KVar("k"))],
      [kind_vars.KindVar(name: "k", level: 2)],
      1,
    )
  case result {
    Ok(scheme) -> {
      let #(body, _, kind_mapping, _) = kind_vars.instantiate(scheme, 0)
      body |> should.equal(kinds.Var("a$0"))
      kind_mapping |> should.equal([#("k", "k$1")])
    }
    Error(_) -> should.fail()
  }
}

// --- K2: kinding × level-indexed generalisation ----------

pub fn deeper_var_generalises_and_keeps_kind_test() {
  let scheme =
    kind_gen.generalise(
      kinds.list_of(kinds.Var("a")),
      [kind_gen.VarInfo(name: "a", level: 2, kind: kinds.Star)],
      1,
    )
  scheme.quantified
  |> should.equal([#("a", kinds.Star)])
  scheme.free |> should.equal([])
}

pub fn outer_var_is_captured_not_generalised_test() {
  let scheme =
    kind_gen.generalise(
      kinds.list_of(kinds.Var("a")),
      [kind_gen.VarInfo(name: "a", level: 1, kind: kinds.Star)],
      1,
    )
  scheme.quantified |> should.equal([])
  scheme.free |> should.equal([#("a", kinds.Star)])
}

pub fn instantiate_preserves_operator_kind_test() {
  let scheme =
    kind_gen.generalise(
      kinds.App(kinds.Var("f"), kinds.int()),
      [
        kind_gen.VarInfo(
          name: "f",
          level: 2,
          kind: kinds.Arrow(kinds.Star, kinds.Star),
        ),
      ],
      1,
    )
  let #(body, env, _) = kind_gen.instantiate(scheme, 1, 0)
  kinds.kind_of(body, env) |> should.equal(Ok(kinds.Star))
}

pub fn star_var_used_as_operator_is_rejected_by_kind_test() {
  let scheme =
    kind_gen.generalise(
      kinds.App(kinds.Var("a"), kinds.int()),
      [kind_gen.VarInfo(name: "a", level: 2, kind: kinds.Star)],
      1,
    )
  let #(body, env, _) = kind_gen.instantiate(scheme, 1, 0)
  kinds.kind_of(body, env)
  |> should.equal(Error("type application: constructor is not a type operator"))
}

pub fn instantiate_gives_distinct_fresh_vars_test() {
  let scheme =
    kind_gen.generalise(
      kinds.list_of(kinds.Var("a")),
      [kind_gen.VarInfo(name: "a", level: 2, kind: kinds.Star)],
      1,
    )
  let #(first, first_env, next) = kind_gen.instantiate(scheme, 1, 0)
  let #(second, second_env, _) = kind_gen.instantiate(scheme, 1, next)
  should.not_equal(first, second)
  kinds.kind_of(first, first_env) |> should.equal(Ok(kinds.Star))
  kinds.kind_of(second, second_env) |> should.equal(Ok(kinds.Star))
}

pub fn operator_kind_rejects_wrong_argument_kind_test() {
  let scheme =
    kind_gen.generalise(
      kinds.App(kinds.Var("f"), kinds.Con("List")),
      [
        kind_gen.VarInfo(
          name: "f",
          level: 2,
          kind: kinds.Arrow(kinds.Star, kinds.Star),
        ),
      ],
      1,
    )
  let #(body, env, _) = kind_gen.instantiate(scheme, 1, 0)
  kinds.kind_of(body, env)
  |> should.equal(Error("type application: argument kind mismatch"))
}

// --- record merge + True/False sugar (second macro use-case) ---

pub fn merge_second_record_wins_test() {
  let first = record_merge.Record(fields: [#("x", 1), #("y", 2)])
  let second = record_merge.Record(fields: [#("y", 20), #("z", 30)])
  record_merge.merge(first, second)
  |> should.equal(
    record_merge.Record(fields: [
      #("x", 1),
      #("y", 20),
      #("z", 30),
    ]),
  )
}

pub fn merge_duplicate_label_last_wins_test() {
  let first = record_merge.Record(fields: [#("x", 1), #("x", 2)])
  let second = record_merge.Record(fields: [])
  record_merge.merge(first, second)
  |> should.equal(record_merge.Record(fields: [#("x", 2)]))
}

pub fn merge_empty_is_identity_test() {
  let first = record_merge.Record(fields: [#("x", 1)])
  record_merge.merge(first, record_merge.Record(fields: []))
  |> should.equal(first)
  record_merge.merge(record_merge.Record(fields: []), first)
  |> should.equal(first)
}

pub fn expand_merge_preserves_argument_scopes_test() {
  let x =
    hygiene.Var(
      name: "a",
      scopes: [1],
      span: hygiene.Span(start: 0, end: 0),
      origin: "user",
    )
  let y =
    hygiene.Var(
      name: "b",
      scopes: [2],
      span: hygiene.Span(start: 0, end: 0),
      origin: "user",
    )
  let pattern =
    hygiene.App(
      hygiene.App(
        hygiene.Var(
          name: "merge",
          scopes: [],
          span: hygiene.Span(start: 0, end: 0),
          origin: "user",
        ),
        x,
      ),
      y,
    )
  let assert Ok(expanded) = record_merge.expand_merge(pattern, 10)
  should.equal(
    expanded,
    hygiene.App(
      hygiene.App(
        hygiene.Var(
          name: "merge_records",
          scopes: [10],
          span: hygiene.Span(start: 0, end: 0),
          origin: "macro:merge",
        ),
        x,
      ),
      y,
    ),
  )
  record_merge.expand_merge(x, 10)
  |> should.equal(Error("not a merge pattern"))
}

pub fn expand_merge_canonical_form_is_scope_token_independent_test() {
  let pattern =
    hygiene.App(
      hygiene.App(
        hygiene.Var(
          name: "merge",
          scopes: [],
          span: hygiene.Span(start: 0, end: 0),
          origin: "user",
        ),
        hygiene.Var(
          name: "a",
          scopes: [1],
          span: hygiene.Span(start: 0, end: 0),
          origin: "user",
        ),
      ),
      hygiene.Var(
        name: "b",
        scopes: [2],
        span: hygiene.Span(start: 0, end: 0),
        origin: "user",
      ),
    )
  let assert Ok(one) = record_merge.expand_merge(pattern, 10)
  let assert Ok(other) = record_merge.expand_merge(pattern, 42)
  hygiene.canonicalise(one) |> should.equal(hygiene.canonicalise(other))
}

pub fn expand_bool_stamps_origin_and_preserves_span_test() {
  let pattern =
    hygiene.Var(
      name: "True",
      scopes: [1],
      span: hygiene.Span(start: 7, end: 11),
      origin: "user",
    )
  let assert Ok(expanded) = record_merge.expand_bool(pattern, 10)
  should.equal(
    expanded,
    hygiene.Var(
      name: "true",
      scopes: [10, 1],
      span: hygiene.Span(start: 7, end: 11),
      origin: "macro:True",
    ),
  )
  let false_pattern =
    hygiene.Var(
      name: "False",
      scopes: [],
      span: hygiene.Span(start: 0, end: 0),
      origin: "user",
    )
  record_merge.expand_bool(false_pattern, 10)
  |> should.equal(
    Ok(hygiene.Var(
      name: "false",
      scopes: [10],
      span: hygiene.Span(start: 0, end: 0),
      origin: "macro:False",
    )),
  )
  record_merge.expand_bool(
    hygiene.Var(
      name: "x",
      scopes: [],
      span: hygiene.Span(start: 0, end: 0),
      origin: "user",
    ),
    10,
  )
  |> should.equal(Error("not a True/False pattern"))
}

pub fn fuel_exhaustion_is_distinct_from_no_derivation_test() {
  least_depth.resolve("ShowList", show_givens(), 1)
  |> should.equal(Error(least_depth.FuelExhausted("ShowList")))
  least_depth.resolve("ShowFloat", show_givens(), 3)
  |> should.equal(Error(least_depth.NoDerivation("ShowFloat")))
}
