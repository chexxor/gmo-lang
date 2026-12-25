//// F5/F4: least-depth coherence (paper §2) and fuel visibility.
//// `Γ ⊩ τ ↝ τ'` is ambiguous: `lookup` and `m-all` choose
//// freely. Unambiguity is defined by taking derivations of
//// least depth; multiple minimal derivations are an ambiguity
//// error. Depth of a derivation is 1 for a requirement-free
//// given, else 1 + max depth of its sub-derivations. The
//// bounded variant reports `FuelExhausted` distinctly from
//// `NoDerivation` when a derivation exists but needs more
//// depth than the bound allows.

import gleam/int
import gleam/list

pub type Given {
  Given(name: String, provides: String, requires: List(String))
}

pub type LeastDepthError {
  Ambiguous(String)
  FuelExhausted(String)
  NoDerivation(String)
}

const safety_cap = 10

/// All derivations of `target` within `budget`, as
/// #(depth, chain of given names, outermost first).
fn derivations(
  target: String,
  givens: List(Given),
  budget: Int,
) -> List(#(Int, List(String))) {
  case budget < 1 {
    True -> []
    False -> {
      list.filter(givens, fn(given) { given.provides == target })
      |> list.flat_map(fn(given) {
        case given.requires {
          [] -> [#(1, [given.name])]
          requires -> {
            let subs =
              requires
              |> list.map(fn(req) { derivations(req, givens, budget - 1) })
            case list.all(subs, fn(sub) { sub != [] }) {
              False -> []
              True -> {
                let depth =
                  subs
                  |> list.map(fn(sub) {
                    list.fold(sub, 0, fn(acc, pair) { int.max(acc, pair.0) })
                  })
                  |> list.fold(0, fn(acc, d) { int.max(acc, d) })
                  |> fn(d) { d + 1 }
                let chain =
                  subs
                  |> list.flat_map(fn(sub) {
                    case sub {
                      [first, ..] -> first.1
                      [] -> []
                    }
                  })
                [#(depth, [given.name, ..chain])]
              }
            }
          }
        }
      })
    }
  }
}

pub fn resolve(
  target: String,
  givens: List(Given),
  max_depth: Int,
) -> Result(List(String), LeastDepthError) {
  let all = derivations(target, givens, safety_cap)
  case all {
    [] -> Error(NoDerivation(target))
    _ -> {
      let min_depth =
        list.fold(all, safety_cap, fn(acc, pair) { int.min(acc, pair.0) })
      case min_depth > max_depth {
        True -> Error(FuelExhausted(target))
        False -> {
          let minimal = list.filter(all, fn(pair) { pair.0 == min_depth })
          case minimal {
            [#(_, chain)] -> Ok(chain)
            _ -> Error(Ambiguous(target))
          }
        }
      }
    }
  }
}
