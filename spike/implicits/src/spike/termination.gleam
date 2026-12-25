//// M3: termination — strictly-smaller constraints (paper §2.2.2) vs
//// a fuel bound. Types are `Int` and `List(t)`; a functor strips
//// one `List` layer (Show_list) or strips nothing (Show_it).
//// The strictly-smaller rule compares, for one functor, the
//// constraint at its inner application with the constraint at
//// its outer application; fuel counts total steps and reports
//// exhaustion distinctly from a termination rejection.

import gleam/list

pub type Ty {
  Int
  List(Ty)
}

pub type Functor {
  /// Strips one List layer: residual constraint is the element type.
  StripList(name: String)
  /// Strips nothing: residual constraint is the same type (Show_it).
  Identity(name: String)
}

pub type ResolveError {
  NoCandidate
  Termination
  OutOfFuel
}

/// Phase-1 default fuel bound (see
/// `notes/implicits-phase1-plan.md` §3). User-overridable
/// at the call site; exhaustion must name this bound.
pub const default_fuel = 32

/// User-visible fuel report: exhaustion names the bound
/// and the unresolved constraint instead of a bare
/// `OutOfFuel`.
pub type FuelError {
  Exhausted(fuel: Int, target: Ty)
  NoCandidateFor(Ty)
}

pub fn ty_size(ty: Ty) -> Int {
  case ty {
    Int -> 1
    List(inner) -> 1 + ty_size(inner)
  }
}

/// Resolve `target` with the strictly-smaller rule. `seen` holds
/// #(functor name, constraint size at that application) for the
/// applications already on the stack, outermost first.
pub fn resolve_strictly_smaller(
  target: Ty,
  functors: List(Functor),
) -> Result(List(String), ResolveError) {
  go(target, functors, [])
}

fn go(
  target: Ty,
  functors: List(Functor),
  seen: List(#(String, Int)),
) -> Result(List(String), ResolveError) {
  case target {
    Int -> Ok(["base_int"])
    List(_) -> {
      let candidates =
        list.filter_map(functors, fn(functor) {
          case strip(functor, target) {
            Ok(residual) -> Ok(#(functor, residual))
            Error(_) -> Error(Nil)
          }
        })
      case candidates {
        [] -> Error(NoCandidate)
        _ -> {
          let results =
            list.filter_map(candidates, fn(pair) {
              let #(functor, residual) = pair
              case check_smaller(seen, functor, ty_size(residual)) {
                Error(_) -> Error(Nil)
                Ok(Nil) -> {
                  case
                    go(residual, functors, [
                      #(functor_name(functor), ty_size(target)),
                      ..seen
                    ])
                  {
                    Ok(rest) -> Ok([functor_name(functor), ..rest])
                    Error(_) -> Error(Nil)
                  }
                }
              }
            })
          case results {
            [] -> Error(Termination)
            [first, ..] -> Ok(first)
          }
        }
      }
    }
  }
}

fn check_smaller(
  seen: List(#(String, Int)),
  functor: Functor,
  residual_size: Int,
) -> Result(Nil, ResolveError) {
  case list.find(seen, fn(entry) { entry.0 == functor_name(functor) }) {
    Error(_) -> Ok(Nil)
    Ok(#(_, outer_size)) ->
      case residual_size < outer_size {
        True -> Ok(Nil)
        False -> Error(Termination)
      }
  }
}

/// Resolve `target` with only a fuel bound: no strictly-smaller
/// check, so a non-well-founded functor terminates by exhaustion
/// and is reported as OutOfFuel, not Termination.
pub fn resolve_fuel(
  target: Ty,
  functors: List(Functor),
  fuel: Int,
) -> Result(List(String), ResolveError) {
  case fuel <= 0 {
    True -> Error(OutOfFuel)
    False -> {
      case target {
        Int -> Ok(["base_int"])
        List(_) -> {
          let candidates =
            list.filter_map(functors, fn(functor) {
              case strip(functor, target) {
                Ok(residual) -> Ok(#(functor, residual))
                Error(_) -> Error(Nil)
              }
            })
          case candidates {
            [] -> Error(NoCandidate)
            _ -> {
              let results =
                list.filter_map(candidates, fn(pair) {
                  let #(functor, residual) = pair
                  case resolve_fuel(residual, functors, fuel - 1) {
                    Ok(rest) -> Ok([functor_name(functor), ..rest])
                    Error(_) -> Error(Nil)
                  }
                })
              case results {
                [] -> Error(OutOfFuel)
                [first, ..] -> Ok(first)
              }
            }
          }
        }
      }
    }
  }
}

/// Resolve with a fuel bound, reporting exhaustion as
/// `Exhausted(bound, target)` so the diagnostic can name
/// both the user-visible bound and the constraint that
/// could not be resolved. `bound` is threaded unchanged
/// through the recursion; only `remaining` decreases.
pub fn resolve_fuel_report(
  target: Ty,
  functors: List(Functor),
  fuel: Int,
) -> Result(List(String), FuelError) {
  go_report(target, functors, fuel, fuel)
}

fn go_report(
  target: Ty,
  functors: List(Functor),
  remaining: Int,
  bound: Int,
) -> Result(List(String), FuelError) {
  case remaining <= 0 {
    True -> Error(Exhausted(fuel: bound, target:))
    False ->
      case target {
        Int -> Ok(["base_int"])
        List(_) -> {
          let candidates =
            list.filter_map(functors, fn(functor) {
              case strip(functor, target) {
                Ok(residual) -> Ok(#(functor, residual))
                Error(_) -> Error(Nil)
              }
            })
          case candidates {
            [] -> Error(NoCandidateFor(target))
            _ -> {
              let results =
                list.filter_map(candidates, fn(pair) {
                  let #(functor, residual) = pair
                  case go_report(residual, functors, remaining - 1, bound) {
                    Ok(rest) -> Ok([functor_name(functor), ..rest])
                    Error(_) -> Error(Nil)
                  }
                })
              case results {
                [] -> Error(Exhausted(fuel: bound, target:))
                [first, ..] -> Ok(first)
              }
            }
          }
        }
      }
  }
}

fn strip(functor: Functor, ty: Ty) -> Result(Ty, Nil) {
  case functor, ty {
    StripList(_), List(inner) -> Ok(inner)
    Identity(_), _ -> Ok(ty)
    _, _ -> Error(Nil)
  }
}

fn functor_name(functor: Functor) -> String {
  case functor {
    StripList(name) -> name
    Identity(name) -> name
  }
}
