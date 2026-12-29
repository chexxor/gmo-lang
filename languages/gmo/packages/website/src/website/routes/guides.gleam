import gleam/bit_array
import gleam/dict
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
    languages: List(String),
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
    use languages <- result.try(parse_languages(front))
    Ok(Guide(slug:, name:, description:, group:, order:, languages:, document:))
  })
  |> list.sort(fn(a, b) { int.compare(a.order, b.order) })
}

/// Parse and validate the `languages:` frontmatter field: a comma-separated
/// list of EYG, GMO or SEQ. Missing or unknown values fail, so the guide
/// is dropped from the index rather than silently mistagged; the
/// `guide_languages_valid_test` gate reports the offending file.
pub fn parse_languages(
  front: List(#(String, String)),
) -> Result(List(String), Nil) {
  use raw <- result.try(list.key_find(front, "languages"))
  let languages =
    raw
    |> string.split(",")
    |> list.map(string.trim)
    |> list.filter(fn(l) { l != "" })
  case
    languages == []
    || list.any(languages, fn(l) { l != "EYG" && l != "GMO" && l != "SEQ" })
  {
    True -> Error(Nil)
    False -> Ok(list.unique(languages))
  }
}

pub fn from_repo() {
  list.flatten([
    all("../../../../guides"),
    all("../../../../languages/seq/packages/seq_compiler/docs"),
  ])
}

/// The curated group order for the index. Any group not listed here
/// (e.g. Semantics, Apps) still appears — after the curated ones, in
/// order of first appearance in the corpus — so a new `group:` value
/// can never silently drop guides from the index.
pub fn index_groups() -> List(#(String, List(Guide))) {
  let curated = [
    "Start here",
    "Language",
    "Effects",
    "Tooling",
    "Embedding",
    "Integrations",
    "Contributing",
  ]
  let guides = from_repo()
  let by_group = guides |> list.group(fn(guide) { guide.group })
  let sorted_guides = fn(guides: List(Guide)) {
    list.sort(guides, fn(a, b) { int.compare(a.order, b.order) })
  }
  let curated_groups =
    curated
    |> list.filter_map(fn(group) {
      case dict.get(by_group, group) {
        Ok(guides) ->
          case guides {
            [] -> Error(Nil)
            _ -> Ok(#(group, sorted_guides(guides)))
          }
        Error(Nil) -> Error(Nil)
      }
    })
  let extra_groups =
    guides
    |> list.map(fn(guide) { guide.group })
    |> list.unique
    |> list.filter(fn(group) { !list.contains(curated, group) })
    |> list.filter_map(fn(group) {
      case dict.get(by_group, group) {
        Ok(guides) -> Ok(#(group, sorted_guides(guides)))
        Error(Nil) -> Error(Nil)
      }
    })
  list.append(curated_groups, extra_groups)
}

/// Guides grouped for the index, in order of their `order:` frontmatter.
/// Group headings appear in the curated order, then any others; within a
/// group guides are sorted.
fn grouped() {
  index_groups()
  |> list.map(group_section)
  |> list.flatten
}

pub fn route() {
  route_builder.Route(
    index: route_builder.Page(index_page()),
    items: list.flat_map(from_repo(), fn(guide) {
      let Guide(slug:, document:, ..) = guide
      // Convert in chunks, as render_document does: to_markup's
      // continuation-based recursion overflows Node's default stack
      // on the longest guides (the formal-proof guide), while Bun
      // tolerates the whole document.
      let md_content =
        chunk_containers(document.content, chunk_size)
        |> list.map(fn(chunk) {
          djot.to_markup(
            jot.Document(..document, content: chunk),
            djot.default(),
          )(bit_array.from_string)
        })
        |> bit_array.concat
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

/// Guides that apply to one language, or every guide when the selection is
/// "All". Used by the language filter; the index also carries the same
/// decision in `data-languages` attributes for the client-side selector.
pub fn for_language(guides: List(Guide), language: String) -> List(Guide) {
  case language {
    "All" -> guides
    _ ->
      list.filter(guides, fn(guide) { list.contains(guide.languages, language) })
  }
}

/// Languages a guide actually uses: its frontmatter `languages:` unioned
/// with languages named by `> **LANG**` callouts in the body, in the
/// canonical EYG, GMO, SEQ order. A guide with no filterable content
/// beyond its frontmatter shows exactly those buttons.
pub fn guide_languages(guide: Guide) -> List(String) {
  let callouts = callout_languages(guide.document.content)
  ["EYG", "GMO", "SEQ"]
  |> list.filter(fn(lang) {
    list.contains(guide.languages, lang) || list.contains(callouts, lang)
  })
}

/// Collects languages named by callout blockquotes: a `> **GMO** ...`
/// blockquote (or `> **EYG + GMO** ...`) is a BlockQuote whose first
/// paragraph opens with a Strong of the language tag.
fn callout_languages(containers: List(jot.Container)) -> List(String) {
  list.flat_map(containers, fn(container) {
    case container {
      jot.BlockQuote(items:, ..) ->
        case items {
          [jot.Paragraph(content:, ..), ..] ->
            // jot leaves the ** delimiters as literal Text("*")
            // around the Strong, e.g. [Text("*"), Strong([Text("SEQ")]),
            // Text("* — note")].
            case content {
              [jot.Text("*"), jot.Strong(content: [jot.Text(tag)]), ..] ->
                tag
                |> string.split("+")
                |> list.map(string.trim)
                |> list.filter(fn(lang) {
                  lang == "EYG" || lang == "GMO" || lang == "SEQ"
                })
              _ -> []
            }
          _ -> []
        }
        |> list.append(callout_languages(items))
      jot.BulletList(items:, ..) -> list.flat_map(items, callout_languages)
      jot.OrderedList(items:, ..) -> list.flat_map(items, callout_languages)
      jot.Div(items:, ..) -> callout_languages(items)
      _ -> []
    }
  })
}

/// The language selector, shared by the index and guide pages. Buttons
/// drive `setLanguage`, which hides every `[data-languages]` element that
/// does not name the selected language and shows the rest. On the index
/// the elements are guide cards; inside a guide they are per-section
/// callouts (see `guides/use/writing_guides.md`).
fn language_selector(languages: List(String)) {
  let buttons =
    ["All", ..languages]
    |> list.map(fn(lang) {
      h.button(
        [
          a.id("lang-btn-" <> lang),
          a.attribute("data-lang", lang),
          a.class(case lang {
            "All" ->
              "border-2 border-black bg-black px-3 py-1 font-bold text-white"
            _ -> "border-2 border-black px-3 py-1 font-bold"
          }),
        ],
        [element.text(lang)],
      )
    })
  // Sticky so the filter stays reachable while scrolling a long guide;
  // the opaque background keeps text from showing through under it.
  // dock_script keeps the bar docked under the sticky site header while
  // the header is stuck, and follows it to top: 0 once it unsticks.
  h.nav(
    [
      a.id("lang-nav"),
      a.class(
        "sticky top-4 z-10 mb-6 flex items-center gap-2 bg-white px-2 py-2 shadow-sm",
      ),
    ],
    [
      element.text("Language: "),
      ..list.append(buttons, [
        h.script([], language_script),
        h.script([], dock_script),
      ])
    ],
  )
}

// Docks #lang-nav directly under #site-header-bar while the header is
// stuck, and at top: 0 when the header scrolls away. The header is
// sticky within <body>, so it normally stays stuck; the check is by
// bounding rect so the bar follows whatever the header actually does.
// Idempotent: re-rendered inline scripts must not stack listeners.
const dock_script =
  "(function(){if(window.__langNavDock)return;window.__langNavDock=true;"
  <> "function dock(){var nav=document.querySelector('#lang-nav'),hdr=document.querySelector('#site-header-bar');"
  <> "if(!nav||!hdr)return;nav.style.top=(hdr.getBoundingClientRect().top>=-1?hdr.offsetHeight:0)+'px';}"
  <> "var ticking=false;function onScroll(){if(ticking)return;ticking=true;requestAnimationFrame(function(){ticking=false;dock();});}"
  <> "window.addEventListener('scroll',onScroll,{passive:true});"
  <> "window.addEventListener('resize',onScroll);dock();})();"

const language_script =
  "function setLanguage(lang){var els=document.querySelectorAll('[data-languages]');for(var i=0;i<els.length;i++){var ok=lang==='All'||els[i].getAttribute('data-languages').split(',').indexOf(lang)>=0;els[i].classList.toggle('hidden',!ok);}var btns=document.querySelectorAll('[data-lang]');for(var j=0;j<btns.length;j++){var on=btns[j].getAttribute('data-lang')===lang;btns[j].classList.toggle('bg-black',on);btns[j].classList.toggle('text-white',on);}window.__eygLang=lang;}document.querySelectorAll('[data-lang]').forEach(function(b){b.addEventListener('click',function(){setLanguage(b.getAttribute('data-lang'));});});document.querySelectorAll('blockquote').forEach(function(bq){var first=bq.firstElementChild;bq.classList.remove('pamphlet-callout');var m=bq.textContent.match(/^\\s*(EYG|GMO|SEQ)(\\s*\\+\\s*(EYG|GMO|SEQ))*/);if(m){var wrap=document.createElement('div');wrap.setAttribute('data-languages',m[0].replace(/\\s/g,'').replace(/\\+/g,','));wrap.classList.add('language-callout');bq.parentNode.insertBefore(wrap,bq);wrap.appendChild(bq);}});"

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
      language_selector(["EYG", "GMO", "SEQ"]),
      ..grouped()
    ]),
    components.footer(),
  ]
}

fn group_section(pair) {
  let #(group, guides) = pair
  [
    h.h2([a.class("mt-10 text-2xl font-bold")], [element.text(group)]),
    h.div([a.class("mt-4 grid gap-4 md:grid-cols-2")], list.map(guides, card)),
  ]
}

fn card(guide) {
  let Guide(slug:, name:, description:, languages:, ..) = guide
  h.a(
    [
      a.href("/guides/" <> slug),
      a.attribute("data-languages", string.join(languages, ",")),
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

/// Top-level containers per render pass. Pamphlet's lustre renderer is
/// continuation-based, so its stack depth grows with the number of
/// containers and inlines; a very long guide (the formal-proof guide)
/// overflows Bun's stack when rendered in one pass. Chunking bounds
/// the depth. Each chunk keeps the document's references and footnotes,
/// so links resolve; footnote numbering restarts per chunk, which only
/// matters for a guide whose footnotes span a chunk boundary.
const chunk_size = 100

fn chunk_containers(containers, size) {
  case containers {
    [] -> []
    _ -> [
      list.take(containers, size),
      ..chunk_containers(list.drop(containers, size), size)
    ]
  }
}

fn render_document(document: jot.Document) {
  let renderer = guide_highlight.renderer()
  case list.length(document.content) > chunk_size {
    False -> lustre.to_lustre(document, renderer)(fn(x) { x })
    True ->
      chunk_containers(document.content, chunk_size)
      |> list.map(fn(chunk) {
        lustre.to_lustre(jot.Document(..document, content: chunk), renderer)(
          fn(x) { x },
        )
      })
      |> element.fragment
  }
}

fn guide_body(guide) {
  let Guide(document:, slug:, ..) = guide
  case slug {
    "from-text-to-a-running-program" -> pipeline_body(guide)
    _ -> {
      let content = render_document(document)
      [
        components.header(),
        h.main([a.class("mx-auto w-full max-w-4xl px-4 pt-20 pb-16")], [
          h.a([a.href("/guides"), a.class("font-bold underline")], [
            element.text("Guides"),
          ]),
          language_selector(guide_languages(guide)),
          h.article([a.class("pamphlet mt-4")], [content]),
        ]),
        components.footer(),
      ]
    }
  }
}

/// The compiler-pipeline guide is a per-dialect doc set: the upstream
/// pipeline, then a section marked `## The GMO variant`. Split the parsed
/// document at that heading and render the two halves under a dialect
/// selector (EYG upstream / GMO) that switches which half is shown.
fn pipeline_body(guide) {
  let Guide(document:, ..) = guide
  let #(upstream, gmo) = split_at_gmo_variant(document.content)
  let upstream_el = render_document(jot.Document(..document, content: upstream))
  let gmo_el = render_document(jot.Document(..document, content: gmo))
  [
    components.header(),
    h.main([a.class("mx-auto w-full max-w-4xl px-4 pt-20 pb-16")], [
      h.a([a.href("/guides"), a.class("font-bold underline")], [
        element.text("Guides"),
      ]),
      h.article([a.class("pamphlet mt-4")], [
        dialect_selector(),
        h.div([a.id("dialect-eyg")], [upstream_el]),
        h.div([a.id("dialect-gmo"), a.class("hidden")], [gmo_el]),
      ]),
    ]),
    components.footer(),
  ]
}

fn split_at_gmo_variant(containers) {
  case containers {
    [] -> #([], [])
    [jot.Heading(level: level, content: _, ..) as heading, ..rest] ->
      case jot.inner_text(heading) == "The GMO variant" && level == 2 {
        True -> #([], [heading, ..rest])
        False -> {
          let #(before, after) = split_at_gmo_variant(rest)
          #([heading, ..before], after)
        }
      }
    [container, ..rest] -> {
      let #(before, after) = split_at_gmo_variant(rest)
      #([container, ..before], after)
    }
  }
}

fn dialect_selector() {
  h.nav([a.class("mb-6 flex items-center gap-2")], [
    element.text("Dialect: "),
    h.button(
      [
        a.id("dialect-btn-eyg"),
        a.class("border-2 border-black bg-black px-3 py-1 font-bold text-white"),
      ],
      [element.text("EYG upstream")],
    ),
    h.button(
      [
        a.id("dialect-btn-gmo"),
        a.class("border-2 border-black px-3 py-1 font-bold"),
      ],
      [element.text("GMO")],
    ),
    h.script(
      [],
      "function setDialect(d){var e=document.getElementById('dialect-eyg'),g=document.getElementById('dialect-gmo');var be=document.getElementById('dialect-btn-eyg'),bg=document.getElementById('dialect-btn-gmo');if(d==='gmo'){g.classList.remove('hidden');e.classList.add('hidden');bg.classList.add('bg-black','text-white');be.classList.remove('bg-black','text-white');}else{e.classList.remove('hidden');g.classList.add('hidden');be.classList.add('bg-black','text-white');bg.classList.remove('bg-black','text-white');}}document.getElementById('dialect-btn-eyg').addEventListener('click',function(){setDialect('eyg')});document.getElementById('dialect-btn-gmo').addEventListener('click',function(){setDialect('gmo')});",
    ),
  ])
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
