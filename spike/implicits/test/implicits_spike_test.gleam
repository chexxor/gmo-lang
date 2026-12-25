import gleeunit
import gleeunit/should
import spike/kind_gen
import spike/kind_vars
import spike/kinds
import spike/least_depth
import spike/order
import spike/scope
import spike/termination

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

pub fn fuel_exhaustion_is_distinct_from_no_derivation_test() {
  least_depth.resolve("ShowList", show_givens(), 1)
  |> should.equal(Error(least_depth.FuelExhausted("ShowList")))
  least_depth.resolve("ShowFloat", show_givens(), 3)
  |> should.equal(Error(least_depth.NoDerivation("ShowFloat")))
}
