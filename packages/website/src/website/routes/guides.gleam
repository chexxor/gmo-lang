import gleam/bit_array
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import jot
import lustre/attribute as a
import lustre/element
import lustre/element/html as h
import mysig/asset
import mysig/html
import mysig/route as route_builder
import pamphlet
import pamphlet/djot
import pamphlet/lustre
import simplifile
import website/components
import website/guide_highlight
import website/routes/common
import website/routes/home

pub type Guide {
  Guide(
    slug: String,
    name: String,
    description: String,
    group: String,
    order: Int,
    document: jot.Document,
  )
}

// Guides without an explicit order read last, after the curated path.
const unlisted_order = 1000

fn to_int(text) {
  case int.parse(text) {
    Ok(value) -> value
    Error(Nil) -> unlisted_order
  }
}

fn all(root) -> List(Guide) {
  let assert Ok(paths) = simplifile.get_files(root)
  list.filter_map(paths, fn(path) {
    let assert Ok(raw) = simplifile.read(path)
    let #(front, document) = pamphlet.parse(raw)

    use name <- result.try(list.key_find(front, "name"))
    use description <- result.try(list.key_find(front, "description"))
    let slug =
      list.key_find(front, "slug")
      |> result.unwrap(
        name
        |> string.replace(" ", "-")
        |> string.replace("_", "-")
        |> string.lowercase
        |> string.trim,
      )
    let group = list.key_find(front, "group") |> result.unwrap("Guides")
    let order =
      list.key_find(front, "order")
      |> result.unwrap("")
      |> to_int
    Ok(Guide(slug:, name:, description:, group:, order:, document:))
  })
  |> list.sort(fn(a, b) { int.compare(a.order, b.order) })
}

pub fn from_repo() {
  all("../../guides")
}

/// Guides grouped for the index, in order of their `order:` frontmatter.
/// Groups are derived from the frontmatter itself: a group appears
/// (in order of its first guide) as soon as any guide names it, so a
/// new `group:` value can never silently drop its guides from the
/// index. Within a group guides are sorted by `order:`.
pub fn grouped_pairs() -> List(#(String, List(Guide))) {
  let sorted =
    from_repo()
    |> list.sort(fn(a, b) { int.compare(a.order, b.order) })
  list.fold(sorted, [], insert_into_group)
}

fn insert_into_group(
  groups: List(#(String, List(Guide))),
  guide: Guide,
) -> List(#(String, List(Guide))) {
  case groups {
    [] -> [#(guide.group, [guide])]
    [#(name, guides), ..rest] ->
      case name == guide.group {
        True -> [#(name, list.append(guides, [guide])), ..rest]
        False -> [#(name, guides), ..insert_into_group(rest, guide)]
      }
  }
}

pub fn route() {
  route_builder.Route(
    index: route_builder.Page(index_page()),
    items: list.flat_map(from_repo(), fn(guide) {
      let Guide(slug:, document:, ..) = guide
      let md_content =
        djot.to_markup(document, djot.default())(bit_array.from_string)
      [
        #(
          slug,
          route_builder.Route(
            index: route_builder.Page(guide_page(guide)),
            items: [],
          ),
        ),
        #(
          slug <> ".md",
          route_builder.Route(
            index: route_builder.Static(md_content),
            items: [],
          ),
        ),
      ]
    }),
  )
}

fn layout(path, title, description, body) {
  use layout <- asset.do(asset.load(home.layout_path))
  use neo <- asset.do(asset.load("src/website/routes/neo.css"))
  use pamphlet_style <- asset.do(asset.load("src/website/routes/pamphlet.css"))
  html.doc(
    list.flatten([
      [
        html.stylesheet(html.tailwind_2_2_11),
        html.stylesheet(asset.src(layout)),
        html.stylesheet(asset.src(neo)),
        html.stylesheet(asset.src(pamphlet_style)),
      ],
      common.page_meta(path, title, description),
      common.diagnostics(),
    ]),
    body,
  )
  |> asset.done()
}

fn index_body() {
  let pairs = grouped_pairs()
  [
    components.header(),
    h.main([a.class("mx-auto w-full max-w-5xl px-4 pt-20 pb-16")], [
      h.h1([a.class("text-4xl font-bold leading-tight")], [
        element.text("Guides"),
      ]),
      h.p([a.class("mt-3 max-w-2xl text-lg leading-7 text-gray-700")], [
        element.text(
          "Static references for installing EYG, writing programs, using effects, embedding the runtime, and the language semantics.",
        ),
      ]),
      h.div([a.class("mt-8 flex gap-10")], [
        index_nav(pairs),
        h.div(
          [a.class("min-w-0 flex-1")],
          list.map(pairs, group_section) |> list.flatten,
        ),
      ]),
    ]),
    components.footer(),
  ]
}

/// Sticky index of the guide groups: a sidebar on wide screens,
/// a horizontally scrolling chip row on narrow ones. Links jump to
/// the matching group heading (see `group_section`).
fn index_nav(pairs: List(#(String, List(Guide)))) {
  let links =
    list.map(pairs, fn(pair) {
      let #(group, guides) = pair
      h.a(
        [
          a.href("#" <> group_id(group)),
          a.class(
            "block whitespace-nowrap rounded border border-black bg-white px-3 py-1.5 text-sm font-bold hover:bg-green-100 lg:whitespace-normal",
          ),
        ],
        [
          element.text(
            group <> " (" <> int.to_string(list.length(guides)) <> ")",
          ),
        ],
      )
    })
  h.nav(
    [
      a.class("shrink-0"),
      a.attribute("aria-label", "Guide groups"),
    ],
    [
      h.div(
        [
          a.class(
            "sticky top-20 flex gap-2 overflow-x-auto pb-2 lg:flex-col lg:overflow-visible lg:pb-0",
          ),
        ],
        links,
      ),
    ],
  )
}

fn group_id(group: String) {
  group
  |> string.lowercase
  |> string.replace(" ", "-")
  |> string.replace("_", "-")
  |> string.trim
}

fn group_section(pair) {
  let #(group, guides) = pair
  [
    h.h2(
      [
        a.id(group_id(group)),
        a.class("mt-10 scroll-mt-28 text-2xl font-bold"),
      ],
      [element.text(group)],
    ),
    h.div([a.class("mt-4 grid gap-4 md:grid-cols-2")], list.map(guides, card)),
  ]
}

fn card(guide) {
  let Guide(slug:, name:, description:, ..) = guide
  h.a(
    [
      a.href("/guides/" <> slug),
      a.class(
        "block border-2 border-black bg-white p-4 shadow-md hover:bg-green-100",
      ),
    ],
    [
      h.h2([a.class("text-xl font-bold")], [element.text(name)]),
      h.p([a.class("mt-2 leading-6 text-gray-700")], [element.text(description)]),
    ],
  )
}

pub fn index_page() {
  use content <- asset.do(layout(
    "/guides",
    "EYG guides",
    "Guides for installing, writing and embedding EYG.",
    index_body(),
  ))
  asset.done(element.to_document_string(content))
}

fn guide_body(guide) {
  let Guide(document:, ..) = guide
  let content =
    lustre.to_lustre(document, guide_highlight.renderer())(fn(x) { x })
  [
    components.header(),
    h.main([a.class("mx-auto w-full max-w-4xl px-4 pt-20 pb-16")], [
      h.a([a.href("/guides"), a.class("font-bold underline")], [
        element.text("Guides"),
      ]),
      h.article([a.class("pamphlet mt-4")], [content]),
    ]),
    components.footer(),
  ]
}

pub fn guide_page(guide: Guide) {
  let Guide(slug:, name:, description:, ..) = guide
  use content <- asset.do(layout(
    "/guides/" <> slug,
    name,
    description,
    guide_body(guide),
  ))
  asset.done(element.to_document_string(content))
}
