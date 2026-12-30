import gleam/bit_array
import gleam/dict
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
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
/// list of EYG, GMO, SEQ or FLUX. Missing or unknown values fail, so the guide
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
    || list.any(languages, fn(l) {
      l != "EYG" && l != "GMO" && l != "SEQ" && l != "FLUX"
    })
  {
    True -> Error(Nil)
    False -> Ok(list.unique(languages))
  }
}

pub fn from_repo() {
  list.flatten([
    all("../../../../guides"),
    all("../../../../languages/seq/packages/seq_compiler/docs"),
    all("../../../../languages/flux/packages/flux_compiler/docs"),
  ])
}

/// The curated group order for the index. Any group not listed here
/// (e.g. Semantics, Apps) still appears — after the curated ones, in
/// order of first appearance in the corpus — so a new `group:` value
/// can never silently drop guides from the index.
pub fn index_groups() -> List(#(String, List(Guide))) {
  let curated = [
    "Start here",
    "Hosts",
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
/// group guides are sorted. `base` is the URL prefix cards link to
/// ("/guides" for the legacy index, "/docs" for the docs home).
fn grouped(base) {
  index_groups()
  |> list.map(fn(pair) { group_section(pair, base) })
  |> list.flatten
}

/// The /guides/ route, retired at the M5 cutover: the index redirects
/// to /docs/ and each slug redirects to its /docs/ page. The .md
/// statics keep serving raw markdown for tooling.
pub fn route() {
  route_builder.Route(
    index: route_builder.Page(redirect_page("/docs")),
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
            index: route_builder.Page(redirect_page("/docs/" <> slug)),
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

/// The /docs/ route: home page plus every guide rendered under the
/// docs shell (sidebar, no language filter). The .md statics keep
/// serving raw markdown under /docs/ too.
pub fn docs_route() {
  route_builder.Route(
    index: route_builder.Page(docs_index_page()),
    items: list.flat_map(from_repo(), fn(guide) {
      let Guide(slug:, document:, ..) = guide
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
            index: route_builder.Page(docs_guide_page(guide)),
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

/// Client-side redirect page: mysig has no server redirect endpoint,
/// so the page refreshes itself (meta + JS) to the target. The build
/// writes it as index.html, so it resolves at the bare path.
fn redirect_page(target) {
  asset.done(
    element.to_document_string(
      html.doc(
        [
          h.title([], "Redirecting to " <> target),
          h.meta([
            a.attribute("http-equiv", "refresh"),
            a.attribute("content", "0; url=" <> target),
          ]),
        ],
        [
          h.script([], "window.location.replace(\"" <> target <> "\");"),
          h.p([], [
            element.text("This guide has moved to "),
            h.a([a.href(target)], [element.text(target)]),
            element.text("."),
          ]),
        ],
      ),
    ),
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
/// canonical EYG, GMO, SEQ, FLUX order. A guide with no filterable content
/// beyond its frontmatter shows exactly those buttons.
pub fn guide_languages(guide: Guide) -> List(String) {
  let callouts = callout_languages(guide.document.content)
  ["EYG", "GMO", "SEQ", "FLUX"]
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
                  lang == "EYG"
                  || lang == "GMO"
                  || lang == "SEQ"
                  || lang == "FLUX"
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
  // Sticky at top: 0 so the filter stays reachable while scrolling a
  // long guide; the opaque background keeps text from showing through
  // under it. The site header is not sticky, so the bar never has to
  // dock under it (see notes/documentation-site.md section 5).
  h.nav(
    [
      a.class(
        "sticky top-0 z-10 mb-6 flex items-center gap-2 bg-white px-2 py-2 shadow-sm",
      ),
    ],
    [
      element.text("Language: "),
      ..list.append(buttons, [h.script([], language_script)])
    ],
  )
}

const language_script =
  "function setLanguage(lang){var els=document.querySelectorAll('[data-languages]');for(var i=0;i<els.length;i++){var ok=lang==='All'||els[i].getAttribute('data-languages').split(',').indexOf(lang)>=0;els[i].classList.toggle('hidden',!ok);}var btns=document.querySelectorAll('[data-lang]');for(var j=0;j<btns.length;j++){var on=btns[j].getAttribute('data-lang')===lang;btns[j].classList.toggle('bg-black',on);btns[j].classList.toggle('text-white',on);}window.__eygLang=lang;}document.querySelectorAll('[data-lang]').forEach(function(b){b.addEventListener('click',function(){setLanguage(b.getAttribute('data-lang'));});});document.querySelectorAll('blockquote').forEach(function(bq){var first=bq.firstElementChild;bq.classList.remove('pamphlet-callout');var m=bq.textContent.match(/^\\s*(EYG|GMO|SEQ|FLUX)(\\s*\\+\\s*(EYG|GMO|SEQ|FLUX))*/);if(m){var wrap=document.createElement('div');wrap.setAttribute('data-languages',m[0].replace(/\\s/g,'').replace(/\\+/g,','));wrap.classList.add('language-callout');bq.parentNode.insertBefore(wrap,bq);wrap.appendChild(bq);}});"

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
      language_selector(["EYG", "GMO", "SEQ", "FLUX"]),
      ..grouped("/guides")
    ]),
    components.footer(),
  ]
}

fn group_section(pair, base) {
  let #(group, guides) = pair
  [
    h.h2([a.class("mt-10 text-2xl font-bold")], [element.text(group)]),
    h.div(
      [a.class("mt-4 grid gap-4 md:grid-cols-2")],
      list.map(guides, fn(guide) { card(guide, base) }),
    ),
  ]
}

fn card(guide, base) {
  let Guide(slug:, name:, description:, languages:, ..) = guide
  h.a(
    [
      a.href(base <> "/" <> slug),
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

/// The article element for a guide, shared by the /guides/ page and
/// the /docs/ shell. The pipeline guide keeps its dialect selector;
/// every other guide renders its document once.
fn article_content(guide) {
  let Guide(document:, slug:, ..) = guide
  case slug {
    "from-text-to-a-running-program" -> pipeline_content(guide)
    _ -> render_document(document)
  }
}

fn guide_body(guide) {
  [
    components.header(),
    h.main([a.class("mx-auto w-full max-w-4xl px-4 pt-20 pb-16")], [
      h.a([a.href("/guides"), a.class("font-bold underline")], [
        element.text("Guides"),
      ]),
      language_selector(guide_languages(guide)),
      h.article([a.class("pamphlet mt-4")], [article_content(guide)]),
    ]),
    components.footer(),
  ]
}

/// The compiler-pipeline guide is a per-dialect doc set: the upstream
/// pipeline, then a section marked `## The GMO variant`. Split the parsed
/// document at that heading and render the two halves under a dialect
/// selector (EYG upstream / GMO) that switches which half is shown.
fn pipeline_content(guide) {
  let Guide(document:, ..) = guide
  let #(upstream, gmo) = split_at_gmo_variant(document.content)
  let upstream_el = render_document(jot.Document(..document, content: upstream))
  let gmo_el = render_document(jot.Document(..document, content: gmo))
  element.fragment([
    dialect_selector(),
    h.div([a.id("dialect-eyg")], [upstream_el]),
    h.div([a.id("dialect-gmo"), a.class("hidden")], [gmo_el]),
  ])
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

// ---------------------------------------------------------------------------
// /docs/ shell (M1 + M2)
//
// One left sidebar generated from index_groups(), so it can never drift
// from the corpus, plus an ecosystem intro. Guide pages under /docs/
// carry no language filter: the sidebar is the navigation (see
// notes/documentation-site.md section 2).

fn docs_shell(active: Option(String), content) {
  [
    components.header(),
    h.main([a.class("mx-auto w-full max-w-6xl px-4 pt-10 pb-16")], [
      h.div([a.class("flex flex-col gap-10 md:flex-row md:gap-8")], [
        h.aside(
          [
            a.class(
              "md:w-64 md:shrink-0 md:sticky md:top-0 md:max-h-screen md:overflow-y-auto md:pt-8 md:pb-2",
            ),
            a.attribute("aria-label", "Documentation navigation"),
          ],
          [
            lang_filter_menu(),
            h.div([a.id("pinned-slot")], []),
            sidebar(active),
          ],
        ),
        h.div([a.class("min-w-0 flex-1")], content),
      ]),
      h.script([], pin_script(known_slugs_json())),
      h.script([], filter_script()),
    ]),
    components.footer(),
  ]
}

/// Language filter menu at the top of the sidebar. Buttons filter
/// every [data-languages] element (sidebar links and home cards);
/// the choice persists in localStorage under eyg.docs.langfilter.
fn lang_filter_menu() {
  h.div([a.class("mb-8")], [
    h.h2(
      [
        a.class("text-sm font-bold uppercase tracking-wide text-gray-500"),
      ],
      [element.text("Filters")],
    ),
    h.div(
      [a.class("mt-2 flex flex-wrap gap-3")],
      list.map(
        [
          #("All", "every language"),
          #("EYG", "upstream language"),
          #("GMO", "macros & classes"),
          #("SEQ", "staged compiler"),
          #("FLUX", "constrained IR"),
        ],
        fn(pair) {
          let #(lang, label) = pair
          h.div([a.class("flex flex-col items-start gap-0.5")], [
            h.button(
              [
                a.attribute("data-lang-filter", lang),
                a.class("border-2 border-black px-2 py-0.5 text-sm font-bold"),
              ],
              [element.text(lang)],
            ),
            h.span([a.class("text-xs text-gray-500")], [
              element.text(label),
            ]),
          ])
        },
      ),
    ),
  ])
}

fn filter_script() {
  "var FKEY='eyg.docs.langfilter';"
  <> "function readFilter(){try{var v=localStorage.getItem(FKEY);return ['All','EYG','GMO','SEQ','FLUX'].indexOf(v)>=0?v:'All';}catch(e){return 'All';}}"
  <> "function applyFilter(f){document.querySelectorAll('[data-languages]').forEach(function(el){var langs=el.getAttribute('data-languages').split(',');el.classList.toggle('hidden',f!=='All'&&langs.indexOf(f)<0);});document.querySelectorAll('[data-lang-filter]').forEach(function(b){var on=b.getAttribute('data-lang-filter')===f;b.classList.toggle('bg-black',on);b.classList.toggle('text-white',on);});}"
  <> "document.querySelectorAll('[data-lang-filter]').forEach(function(b){b.addEventListener('click',function(){var f=b.getAttribute('data-lang-filter');try{localStorage.setItem(FKEY,f);}catch(e){}applyFilter(f);});});applyFilter(readFilter());"
}

fn sidebar(active: Option(String)) {
  h.nav(
    [],
    list.flatten([
      [
        h.a([a.href("/docs"), a.class("font-bold")], [
          element.text("Documentation"),
        ]),
      ],
      list.flat_map(index_groups(), fn(pair) {
        let #(group, guides) = pair
        [
          h.h2(
            [
              a.class(
                "mt-6 text-sm font-bold uppercase tracking-wide text-gray-500",
              ),
            ],
            [
              element.text(group),
            ],
          ),
          ..list.map(guides, fn(guide) { sidebar_link(guide, active) })
        ]
      }),
    ]),
  )
}

fn sidebar_link(guide: Guide, active: Option(String)) {
  let Guide(slug:, name:, languages:, ..) = guide
  let is_active = case active {
    Some(value) -> value == slug
    None -> False
  }
  h.a(
    [
      a.href("/docs/" <> slug),
      a.attribute("data-languages", string.join(languages, ",")),
      a.class(case is_active {
        True ->
          "mt-1 block border-l-2 border-black bg-black px-2 py-1 font-bold text-white"
        False ->
          "mt-1 block border-l-2 border-transparent px-2 py-1 hover:bg-green-100"
      }),
    ],
    [element.text(name)],
  )
}

/// A Start-here guide for `language`: prefer one whose name mentions
/// the language ("GMO and EYG", "Getting started with seq"), else the
/// first Start-here guide naming it in frontmatter. Keeps the intro
/// blocks pointed at real corpus entries without hardcoding slugs.
fn start_here_guide(language: String) -> Result(Guide, Nil) {
  let start_here =
    index_groups()
    |> list.find_map(fn(pair) {
      let #(group, guides) = pair
      case group == "Start here" {
        True -> list.first(guides) |> result.map(fn(_) { guides })
        False -> Error(Nil)
      }
    })
    |> result.unwrap([])
  let needle = string.lowercase(language)
  list.find(start_here, fn(guide) {
    string.contains(string.lowercase(guide.name), needle)
  })
  |> result.or(
    list.find(start_here, fn(guide) { list.contains(guide.languages, language) }),
  )
  |> result.or(list.first(start_here))
}

fn language_block(language, blurb) {
  let start =
    start_here_guide(language)
    |> result.map(fn(guide) {
      h.a([a.href("/docs/" <> guide.slug), a.class("font-bold underline")], [
        element.text("Start here: " <> guide.name),
      ])
    })
    |> result.unwrap(element.text(""))
  h.div([a.class("border-2 border-black bg-white p-4 shadow-md")], [
    h.h2([a.class("text-xl font-bold")], [element.text(language)]),
    h.p([a.class("mt-2 leading-6 text-gray-700")], [element.text(blurb)]),
    h.div([a.class("mt-3 flex flex-col gap-1")], [
      start,
      h.a([a.href("/documentation"), a.class("font-bold underline")], [
        element.text("Interactive examples"),
      ]),
    ]),
  ])
}

/// The EYG-IR page, featured above the language cards: it is the
/// interface every language and tool shares, so it leads the index.
/// Looked up by slug so the card tracks the corpus entry.
fn featured_ir_block() {
  case
    from_repo()
    |> list.find(fn(guide) { guide.slug == "eyg-ir" })
  {
    Ok(guide) ->
      h.a(
        [
          a.href("/docs/" <> guide.slug),
          a.class(
            "mt-6 block border-2 border-black bg-black p-6 text-white shadow-md",
          ),
        ],
        [
          h.h2([a.class("text-2xl font-bold")], [
            element.text("EYG-IR: the interface for the whole ecosystem"),
          ]),
          h.p([a.class("mt-2 leading-6")], [
            element.text(guide.description),
          ]),
          h.p([a.class("mt-3 font-bold underline")], [
            element.text("Read the EYG-IR introduction"),
          ]),
        ],
      )
    Error(_) -> element.text("")
  }
}

fn docs_index_body() {
  docs_shell(option.None, [
    h.h1([a.class("text-4xl font-bold leading-tight")], [
      element.text("Documentation"),
    ]),
    h.p([a.class("mt-3 max-w-2xl text-lg leading-7 text-gray-700")], [
      element.text(
        "EYG-IR is the stable interface of the ecosystem: one intermediate representation, shared by every language and tool. EYG is intended to have semantics as close to the IR as practical, so what you write behaves like what the IR says; GMO and SEQ build on the same IR.",
      ),
    ]),
    featured_ir_block(),
    h.h2([a.class("mt-12 text-2xl font-bold")], [
      element.text("Choose a language"),
    ]),
    h.p([a.class("mt-3 max-w-2xl leading-7 text-gray-700")], [
      element.text(
        "Every language below writes the same EYG-IR, so the choice is about the text you like writing, not about what the program can do. EYG is the upstream language, with semantics as close to the IR as practical. GMO is a shallow surface syntax over the IR that adds macros and class dictionaries. SEQ is a staged front end: write in seq and compile down through stages to EYG-IR. Pick the one whose examples read most naturally, learn it, and the others will feel like dialects of the same program.",
      ),
    ]),
    h.p([a.class("mt-3 max-w-2xl leading-7 text-gray-700")], [
      element.text(
        "Most people start with EYG: it is the reference implementation for higher-level languages to build on and the reference language for the structured editor experience. If you want macros and class dictionaries, start with GMO. If you need a compiler pipeline that lands on JavaScript, start with SEQ.",
      ),
    ]),
    h.div([a.class("mt-6 grid gap-4 md:grid-cols-3")], [
      language_block(
        "EYG",
        "A minimal, effects-only language: everything is an expression, side effects are explicit and statically inferred, packages are content-addressed, and the type system checks soundness without annotations. Closest popular relative: Gleam (or Elm) — typed, functional, no hidden runtime behaviour.",
      ),
      language_block(
        "GMO",
        "A shallow surface syntax over EYG-IR with macros and class dictionaries: write Haskell-style type classes and generate code at compile time, while still compiling to the same IR and running on the same hosts. Closest popular relative: Haskell's type classes plus Rust-style macros.",
      ),
      language_block(
        "SEQ",
        "A staged compiler front end: write in seq, compile through stages down to EYG-IR, with macros and classes in the pipeline. Closest popular relative: a compiler front end such as Clang over LLVM — the language you write is not the language that runs.",
      ),
    ]),
    h.h2([a.class("mt-12 text-2xl font-bold")], [
      element.text("Choose a host"),
    ]),
    h.p([a.class("mt-3 max-w-2xl leading-7 text-gray-700")], [
      element.text(
        "Once you have a language, choose where the program runs. A host is anything that runs EYG-IR and answers its effects, so the experience is deliberately the same whichever you pick: the same IR, the same effect model, the same builtins. The CLI is the default host and the one every guide starts from; embedding puts EYG inside a running Gleam or Erlang application; SEQ compiles down to JavaScript. Start on the CLI, and everything you learn there transfers.",
      ),
    ]),
    h.p([a.class("mt-3 max-w-2xl leading-7 text-gray-700")], [
      element.text(
        "Every host page below starts from zero on that host, and each language also has a page on how it interacts with its hosts and how to extend the connection when the standard library does not provide enough — new effects, externs and the foreign boundary are the same extension points everywhere.",
      ),
    ]),
    h.div([a.class("mt-6 grid gap-4 md:grid-cols-2 xl:grid-cols-4")], [
      host_block(
        "The EYG CLI",
        "Run programs and scripts from a terminal. Effects gated by a policy module; the default host for EYG and GMO.",
        "running-on-the-cli",
      ),
      host_block(
        "Embedded in Gleam",
        "Host EYG inside a running Gleam application, exchanging values and effects across the boundary.",
        "embedding-in-gleam",
      ),
      host_block(
        "Embedded in Erlang",
        "Host EYG inside a running Erlang application, exchanging values and effects across the boundary.",
        "embedding-in-erlang",
      ),
      host_block(
        "SEQ on JavaScript",
        "Compile seq down through stages to EYG-IR and then to JavaScript, for browsers and Node.",
        "seq-on-its-hosts",
      ),
    ]),
    h.h2([a.class("mt-12 text-2xl font-bold")], [
      element.text("All guides"),
    ]),
    ..grouped("/docs")
  ])
}

/// A host card on the docs home: title, blurb, and a link to the
/// host's getting-started guide, looked up by slug.
fn host_block(name, blurb, slug) {
  let start =
    from_repo()
    |> list.find(fn(guide) { guide.slug == slug })
    |> result.map(fn(guide) {
      h.a([a.href("/docs/" <> guide.slug), a.class("font-bold underline")], [
        element.text("Start here: " <> guide.name),
      ])
    })
    |> result.unwrap(element.text(""))
  h.div([a.class("border-2 border-black bg-white p-4 shadow-md")], [
    h.h2([a.class("text-xl font-bold")], [element.text(name)]),
    h.p([a.class("mt-2 leading-6 text-gray-700")], [element.text(blurb)]),
    h.div([a.class("mt-3 flex flex-col gap-1")], [start]),
  ])
}

fn docs_guide_body(guide: Guide) {
  let Guide(slug:, ..) = guide
  docs_shell(option.Some(slug), [
    h.div([a.class("mb-4 flex items-center justify-between")], [
      h.a([a.href("/docs"), a.class("font-bold underline")], [
        element.text("All guides"),
      ]),
      pin_button(slug),
    ]),
    h.article([a.class("pamphlet mt-4")], [article_content(guide)]),
  ])
}

/// Pin/unpin control at the top of the article. State lives in
/// localStorage (key eyg.docs.pinned); pin_script wires the button
/// and renders the sidebar's Pinned section.
fn pin_button(slug) {
  h.button(
    [
      a.id("pin-btn"),
      a.attribute("data-pin-slug", slug),
      a.class("border-2 border-black px-3 py-1 font-bold"),
    ],
    [element.text("Pin")],
  )
}

/// slug -> name map for the current corpus, as JSON. The client script
/// resolves pinned slugs against it and silently drops stale entries.
fn known_slugs_json() {
  from_repo()
  |> list.map(fn(guide) { #(guide.slug, json.string(guide.name)) })
  |> json.object
  |> json.to_string
  |> js_string_escape
}

fn js_string_escape(text) {
  text
  |> string.replace("\\", "\\\\")
  |> string.replace("\"", "\\\"")
}

/// Reads/writes eyg.docs.pinned (JSON array of slugs, in pin order),
/// renders the Pinned section into #pinned-slot (hidden when empty),
/// and toggles pin buttons. Purely client-side: docs pages are
/// static HTML with no SPA runtime.
fn pin_script(known_json) {
  "var KNOWN = JSON.parse(\""
  <> known_json
  <> "\");"
  <> "var KEY = 'eyg.docs.pinned';"
  <> "function readPins(){try{var v=JSON.parse(localStorage.getItem(KEY)||'[]');return Array.isArray(v)?v.filter(function(s){return typeof s==='string'&&KNOWN[s]}):[];}catch(e){return [];}}"
  <> "function writePins(p){localStorage.setItem(KEY,JSON.stringify(p));}"
  <> "function renderPins(){var pins=readPins();document.querySelectorAll('[data-pin-slug]').forEach(function(b){var on=pins.indexOf(b.getAttribute('data-pin-slug'))>=0;b.textContent=on?'Pinned':'Pin';b.classList.toggle('bg-black',on);b.classList.toggle('text-white',on);});var slot=document.getElementById('pinned-slot');if(!slot)return;if(!pins.length){slot.innerHTML='';return;}var html='<h2 class=\\\"mt-2 text-sm font-bold uppercase tracking-wide text-gray-500\\\">Pinned</h2>';pins.forEach(function(s){html+='<a class=\\\"mt-1 block border-l-2 border-transparent px-2 py-1 hover:bg-green-100\\\" href=\\\"/docs/'+s+'\\\">'+KNOWN[s]+'</a>';});slot.innerHTML=html;}"
  <> "document.querySelectorAll('[data-pin-slug]').forEach(function(b){b.addEventListener('click',function(){var s=b.getAttribute('data-pin-slug');var p=readPins();var i=p.indexOf(s);if(i>=0){p.splice(i,1);}else{p.push(s);}writePins(p);renderPins();});});renderPins();"
}

pub fn docs_index_page() {
  use content <- asset.do(layout(
    "/docs",
    "EYG documentation",
    "The EYG ecosystem: EYG, GMO and SEQ on one shared EYG-IR.",
    docs_index_body(),
  ))
  asset.done(element.to_document_string(content))
}

pub fn docs_guide_page(guide: Guide) {
  let Guide(slug:, name:, description:, ..) = guide
  use content <- asset.do(layout(
    "/docs/" <> slug,
    name,
    description,
    docs_guide_body(guide),
  ))
  asset.done(element.to_document_string(content))
}
