import gleam/bit_array
import gleam/dict.{type Dict}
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
    tier: String,
    order: Int,
    /// Repo-relative source path, e.g. `guides/use/cli.md`. The link
    /// rewrite resolves relative file links against this directory.
    path: String,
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
    use tier <- result.try(tier_of(path))
    let order =
      list.key_find(front, "order")
      |> result.unwrap("")
      |> to_int
    Ok(Guide(
      slug:,
      name:,
      description:,
      tier:,
      order:,
      path: repo_path(path),
      document:,
    ))
  })
  |> list.sort(fn(a, b) { int.compare(a.order, b.order) })
}

/// The tier directory a guide lives in: the path segment right after
/// `guides/`. The tier directories are the access layer of the docs
/// (notes/guides-tier-classification.md) and the index mirrors them.
/// A file outside a tier directory - PURPOSE at the root, for one - is
/// not a guide: it has no tier and drops out of the surface.
fn tier_of(path: String) -> Result(String, Nil) {
  tier_loop(string.split(path, "/"))
}

/// Walks the path segments to the `guides/` directory and takes the
/// segment after it as the tier. A file directly in guides/ (no tier
/// segment between `guides/` and the file name) is not a guide.
fn tier_loop(parts: List(String)) -> Result(String, Nil) {
  case parts {
    [] -> Error(Nil)
    ["guides", tier, _file, ..] if tier != "" -> Ok(tier)
    [_, ..remaining] -> tier_loop(remaining)
  }
}

pub fn from_repo() {
  all("../../guides")
}

/// Strip the `../../` walk-up prefix `simplifile` returns, leaving the
/// repo-relative path the link rewrite resolves against.
fn repo_path(path: String) -> String {
  case string.split(path, "/") {
    ["..", "..", ..rest] -> string.join(rest, "/")
    ["..", ..rest] -> string.join(rest, "/")
    _ -> path
  }
}

/// The tiers in reading order. The index mirrors the tier directories of
/// guides/ (the access layer): a first-time reader starts in Learn, a
/// user wields Use, an extender builds with Build, and a language-changer
/// studies Internals. Within a tier, guides follow their `order:`
/// frontmatter.
const tiers = [
  #("learn", "Learn", "Start here: install EYG and write your first program."),
  #("use", "Use", "How-tos, references and integrations for writing with EYG."),
  #("build", "Build", "Embed EYG in your programs and extend the toolchain."),
  #(
    "internals",
    "Internals",
    "How EYG works inside: the IR, the pipeline and the type system.",
  ),
]

fn grouped() {
  let by_tier = from_repo() |> list.group(fn(guide) { guide.tier })
  list.flat_map(tiers, fn(entry) {
    let #(dir, heading, blurb) = entry
    case dict.get(by_tier, dir) {
      // list.group reverses each tier's list, so sort again to honour
      // the `order:` frontmatter.
      Ok(guides) ->
        case guides {
          [] -> []
          _ -> [
            tier_section(#(
              heading,
              blurb,
              list.sort(guides, fn(a, b) { int.compare(a.order, b.order) }),
            )),
          ]
        }
      Error(Nil) -> []
    }
  })
  |> list.flatten
}

pub fn route() {
  let guides = from_repo()
  let slug_by_path =
    guides
    |> list.fold(dict.new(), fn(acc, guide) {
      let Guide(slug:, path:, ..) = guide
      dict.insert(acc, path, slug)
    })
  route_builder.Route(
    index: route_builder.Page(index_page()),
    items: list.flat_map(guides, fn(guide) {
      let Guide(slug:, document:, ..) = guide
      let md_content = to_markup(document)
      [
        #(
          slug,
          route_builder.Route(
            index: route_builder.Page(guide_page(guide, slug_by_path)),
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

/// Render a document in bounded chunks. `djot.to_markup` is
/// continuation-passing (`midas/continuation.each` over the top-level
/// containers), so invoking it recurses once per container and a long
/// guide overflows Node's default stack. Each chunk renders with the
/// same separator `each` joins with, so the output is unchanged.
fn to_markup(document: jot.Document) -> BitArray {
  document.content
  |> chunks_of(16)
  |> list.map(fn(chunk) {
    djot.to_markup(jot.Document(..document, content: chunk), djot.default())(
      bit_array.from_string,
    )
    |> bit_array.to_string
    |> result.unwrap("")
  })
  |> string.join("\n")
  |> bit_array.from_string
}

fn chunks_of(list: List(a), size: Int) -> List(List(a)) {
  case list {
    [] -> []
    _ -> [list.take(list, size), ..chunks_of(list.drop(list, size), size)]
  }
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
  [
    components.header(),
    h.main([a.class("mx-auto w-full max-w-5xl px-4 pt-20 pb-16")], [
      h.h1([a.class("text-4xl font-bold leading-tight")], [
        element.text("Guides"),
      ]),
      h.p([a.class("mt-3 max-w-2xl text-lg leading-7 text-gray-700")], [
        element.text(
          "Static references for installing EYG, writing programs, using effects, and embedding the runtime.",
        ),
      ]),
      ..grouped()
    ]),
    components.footer(),
  ]
}

fn tier_section(pair) {
  let #(heading, blurb, guides) = pair
  [
    h.h2([a.class("mt-10 text-2xl font-bold")], [element.text(heading)]),
    h.p([a.class("mt-1 leading-6 text-gray-600")], [element.text(blurb)]),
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

fn guide_body(guide, slug_by_path) {
  let Guide(document:, path:, ..) = guide
  let content =
    document.content
    |> chunks_of(16)
    |> list.map(fn(chunk) {
      lustre.to_lustre(
        jot.Document(..document, content: chunk),
        guide_highlight.renderer(path, slug_by_path),
      )(fn(x) { x })
    })
  [
    components.header(),
    h.main([a.class("mx-auto w-full max-w-4xl px-4 pt-20 pb-16")], [
      h.a([a.href("/guides"), a.class("font-bold underline")], [
        element.text("Guides"),
      ]),
      h.article([a.class("pamphlet mt-4")], content),
    ]),
    components.footer(),
  ]
}

pub fn guide_page(guide: Guide, slug_by_path: Dict(String, String)) {
  let Guide(slug:, name:, description:, ..) = guide
  use content <- asset.do(layout(
    "/guides/" <> slug,
    name,
    description,
    guide_body(guide, slug_by_path),
  ))
  asset.done(element.to_document_string(content))
}
