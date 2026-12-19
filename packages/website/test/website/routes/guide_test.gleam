import gleam/list
import gleam/string
import mysig/asset
import simplifile
import website/routes/guides

pub fn render_route_test() {
  guides.route()
}

/// Every guide discovered from the repo must appear in the index
/// grouping. Regression gate: a `group:` value missing from a
/// hardcoded list used to drop its guides from /guides while their
/// routes kept working (see the Semantics group).
pub fn index_covers_every_guide_test() {
  let all = guides.from_repo()
  let indexed =
    guides.grouped_pairs()
    |> list.flat_map(fn(pair) { pair.1 })
  assert list.length(indexed) == list.length(all)
  assert list.all(all, fn(guide) { list.contains(indexed, guide) })
}

/// The sticky index nav must link to every group heading, and each
/// heading must carry the matching anchor id, or the nav links
/// jump nowhere.
/// Interpret an asset effect in the test: resolve `Load`s by
/// checking the file exists and continuing with its reference.
fn render(effect: asset.Effect(String)) -> Result(String, Nil) {
  case effect {
    asset.Done(html) -> Ok(html)
    asset.Load(file, resume) ->
      case simplifile.is_file(file) {
        Ok(True) -> render(resume(Ok(asset.Ref(file))))
        _ -> Error(Nil)
      }
    asset.Abort(_) -> Error(Nil)
    asset.Bundle(_, _, _) -> Error(Nil)
  }
}

pub fn index_nav_links_every_group_test() {
  let assert Ok(html) = render(guides.index_page())
  let anchors =
    guides.grouped_pairs()
    |> list.map(fn(pair) {
      pair.0
      |> string.lowercase
      |> string.replace(" ", "-")
      |> string.replace("_", "-")
      |> string.trim
    })
  assert list.all(anchors, fn(id) {
    string.contains(html, "href=\"#" <> id <> "\"")
  })
  assert list.all(anchors, fn(id) {
    string.contains(html, "id=\"" <> id <> "\"")
  })
}
