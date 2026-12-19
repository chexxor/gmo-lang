import gleam/list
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
