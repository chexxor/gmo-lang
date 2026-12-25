//// M4/M6: scope precedence and compositionality (paper §5.2,
//// §2.1). Models the precedence `elaborate.gleam` documents:
//// a name the program has in scope wins over a published entry,
//// and a nearer scope wins over a farther one. Two published
//// entries under one name in one table contradict each other
//// and are reported Ambiguous, mirroring `Failure.Ambiguous`.
//// `let implicit` is the lexical (Local) case; `open implicit`
//// would be a package-level import of Local entries — there is
//// no such scope in EYG today, so it is modelled only as the
//// Table case.

import gleam/list

pub type Source {
  Local
  Table
  Published
}

pub type Entry {
  Entry(source: Source, name: String)
}

pub type ScopeError {
  Missing(String)
  Ambiguous(String)
}

fn rank(source: Source) -> Int {
  case source {
    Local -> 0
    Table -> 1
    Published -> 2
  }
}

pub fn resolve(
  entries: List(Entry),
  name: String,
) -> Result(Entry, ScopeError) {
  let matches = list.filter(entries, fn(entry) { entry.name == name })
  case matches {
    [] -> Error(Missing(name))
    _ -> {
      let best = case list.first(matches) {
        Ok(first) ->
          list.fold(matches, first, fn(acc, entry) {
            case rank(entry.source) < rank(acc.source) {
              True -> entry
              False -> acc
            }
          })
        Error(_) ->
          // `matches` is non-empty in this branch.
          case list.first(entries) {
            Ok(first) -> first
            Error(_) -> Entry(Published, name)
          }
      }
      let top =
        list.filter(matches, fn(entry) {
          rank(entry.source) == rank(best.source)
        })
      case top {
        [_] -> Ok(best)
        _ -> Error(Ambiguous(name))
      }
    }
  }
}
