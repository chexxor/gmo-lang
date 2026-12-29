import gleam/list
import gleam/string
import gleeunit/should
import jot
import website/routes/guides

fn guide(languages) {
  guides.Guide(
    slug: "x",
    name: "x",
    description: "x",
    group: "Start here",
    order: 1,
    languages:,
    document: jot.parse(""),
  )
}

pub fn every_guide_appears_in_index_groups_test() {
  let indexed =
    guides.index_groups()
    |> list.flat_map(fn(pair) { pair.1 })
    |> list.map(fn(g) { g.slug })
    |> list.sort(string.compare)
  guides.from_repo()
  |> list.map(fn(g) { g.slug })
  |> list.sort(string.compare)
  |> should.equal(indexed)
}

pub fn seq_docs_are_indexed_from_repo_test() {
  let slugs = guides.from_repo() |> list.map(fn(g) { g.slug })
  ["getting-started-with-seq", "seq-syntax", "next:-a-real-world-app-in-seq"]
  |> list.each(fn(slug) { list.contains(slugs, slug) |> should.be_true() })
}

pub fn parse_languages_accepts_known_values_test() {
  guides.parse_languages([#("languages", "EYG, GMO")])
  |> should.equal(Ok(["EYG", "GMO"]))
  guides.parse_languages([#("languages", "SEQ")])
  |> should.equal(Ok(["SEQ"]))
}

pub fn parse_languages_rejects_missing_and_unknown_test() {
  guides.parse_languages([]) |> should.equal(Error(Nil))
  guides.parse_languages([#("languages", "EYG, LISP")])
  |> should.equal(Error(Nil))
  guides.parse_languages([#("languages", "")]) |> should.equal(Error(Nil))
}

pub fn for_language_filters_test() {
  let all = [
    guide(["EYG", "GMO"]),
    guide(["GMO"]),
    guide(["SEQ"]),
  ]
  list.map(guides.for_language(all, "GMO"), fn(g) { g.languages })
  |> should.equal([["EYG", "GMO"], ["GMO"]])
  list.length(guides.for_language(all, "All")) |> should.equal(3)
  list.length(guides.for_language(all, "SEQ")) |> should.equal(1)
}
