//// Every `guides/use/` page that carries ```eyg fences is claimed by a fence suite.
////
//// The fence suites in this directory each enumerate one guide's fences: every fence
//// either runs (its recorded behaviour is asserted) or is Recorded with the reason it
//// cannot run. A guide no suite names is a guide whose examples run nowhere - new
//// fences on it would drift silently. This test closes that hole: it walks
//// `guides/use/`, and every page with at least one ```eyg fence must be named in some
//// test source here.
////
//// A new cookbook page with fences fails this test until a suite claims it - and the
//// suite fails until every fence on it is accounted for. A page that loses its fences
//// needs no claim. The check is "named in a test source": a guide already covered
//// elsewhere in this directory keeps its claim without this file knowing about it.
////
//// `guides/use/errors.md` is exempt by name: it is generated from the error corpus
//// ("do not edit by hand"), and its fences are corpus pins claimed by the error_corpus
//// snapshot tests. The rejected alternative - in-guide `// non-executable:` markers -
//// would collide with the suites' first-line matching, which is where the reasons
//// live.

import gleam/list
import gleam/string
import simplifile

const guides_dir: String = "../../../../guides/use"

// The runtime cwd is the package root (the guides' `../../guides/...` paths
// say so), so the test sources live here:
const tests_dir: String = "test/eyg/cli"

/// Pages exempt because they are generated; their fences are claimed by the
/// corpus snapshot tests, not by a guide-fence suite.
const generated_pages: List(String) = ["errors.md"]

pub fn every_use_page_with_fences_is_claimed_test() {
  let assert Ok(pages) = simplifile.read_directory(guides_dir)
  let assert Ok(tests) = simplifile.read_directory(tests_dir)
  let claimed =
    tests
    |> list.filter(fn(name) { string.ends_with(name, ".gleam") })
    |> list.filter_map(fn(name) {
      case simplifile.read(tests_dir <> "/" <> name) {
        Ok(source) -> Ok(source)
        Error(_) -> Error(Nil)
      }
    })
    |> string.join("\n")
  let failures =
    pages
    |> list.filter(fn(name) { string.ends_with(name, ".md") })
    |> list.filter(fn(name) { !list.contains(generated_pages, name) })
    |> list.filter_map(fn(name) {
      case simplifile.read(guides_dir <> "/" <> name) {
        Error(_) -> Error(Nil)
        Ok(text) -> {
          case has_eyg_fence(text) {
            False -> Error(Nil)
            True -> {
              case string.contains(claimed, guides_dir <> "/" <> name) {
                True -> Error(Nil)
                False ->
                  Ok(
                    "guides/use/"
                    <> name
                    <> " carries ```eyg fences but no test names it: claim it in a fence suite (run them, or Record them with a reason)",
                  )
              }
            }
          }
        }
      }
    })
  assert failures == []
}

fn has_eyg_fence(text: String) -> Bool {
  text
  |> string.split("\n")
  |> list.any(fn(line) { string.starts_with(string.trim(line), "```eyg") })
}
