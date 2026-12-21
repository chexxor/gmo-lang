import gleam/dict.{type Dict}
import gleam/javascript/array.{type Array}
import gleam/list
import gleam/option.{Some}
import gleam/string
import lustre/attribute as a
import lustre/element
import lustre/element/html as h
import midas/continuation
import pamphlet/lustre

/// Highlight supported code fences during static rendering, using Shiki's bundled
/// languages and the shared EYG VS Code grammar. Unknown and unlabelled languages
/// use Pamphlet's default code-block renderer.
/// Reference tables scroll independently so long signatures fit narrow screens.
/// Render a guide, rewriting its links from repo-relative file paths to
/// website-relative URLs: a link to another guide becomes `/guides/<slug>`,
/// a link to any other repo file becomes `/<path>`. Absolute URLs and
/// in-page anchors pass through untouched. Guides therefore carry no
/// domain names; the rewrite is the only place that knows the URL shape.
pub fn renderer(
  from_path: String,
  slug_by_path: Dict(String, String),
) -> lustre.Renderer(msg, t) {
  let default = lustre.default()
  lustre.Renderer(
    ..default,
    resolve_url: fn(href) {
      continuation.return(rewrite_link(href, from_path, slug_by_path))
    },
    render_table: fn(attrs, children) {
      fn(continue) {
        let render = default.render_table(attrs, children)
        use table <- render
        continue(
          h.div(
            [
              a.class("table-scroll"),
              a.tabindex(0),
              a.role("region"),
              a.attribute("aria-label", "Scrollable table"),
            ],
            [table],
          ),
        )
      }
    },
    render_code_block: fn(attrs, language, content) {
      let supported =
        language |> option.map(supports_language) |> option.unwrap(False)
      case language, supported {
        Some(language), True -> fn(continue) {
          let #(background, foreground, lines) = highlight(content, language)
          let attrs =
            attrs
            |> dict.upsert("class", fn(previous) {
              case previous {
                Some(previous) -> previous <> " language-" <> language
                _ -> "language-" <> language
              }
            })
            |> dict.to_list
            |> list.sort(fn(a, b) { string.compare(a.0, b.0) })
            |> list.map(fn(pair) { a.attribute(pair.0, pair.1) })
          let lines =
            lines
            |> array.to_list
            |> list.map(fn(line) {
              h.span(
                [a.class("line")],
                list.map(array.to_list(line), fn(token) {
                  h.span([a.style("color", token.1)], [element.text(token.0)])
                }),
              )
            })
            |> list.intersperse(element.text("\n"))
          continue(
            h.pre(
              [
                a.class("shiki"),
                a.style("background-color", background),
                a.style("color", foreground),
                a.tabindex(0),
              ],
              [h.code(attrs, lines)],
            ),
          )
        }
        _, _ -> default.render_code_block(attrs, language, content)
      }
    },
  )
}

fn rewrite_link(
  href: String,
  from_path: String,
  slug_by_path: Dict(String, String),
) -> String {
  case is_external(href) {
    True -> href
    False -> {
      let #(target, fragment) = split_fragment(href)
      let resolved = resolve_relative(from_path, target)
      let base = case dict.get(slug_by_path, resolved) {
        Ok(slug) -> "/guides/" <> slug
        Error(_) -> "/" <> resolved
      }
      case fragment {
        "" -> base
        _ -> base <> "#" <> fragment
      }
    }
  }
}

fn is_external(href: String) -> Bool {
  string.starts_with(href, "http://")
  || string.starts_with(href, "https://")
  || string.starts_with(href, "mailto:")
  || string.starts_with(href, "#")
  || href == ""
}

fn split_fragment(href: String) -> #(String, String) {
  case string.split(href, "#") {
    [target, ..rest] -> #(target, string.join(rest, "#"))
    [] -> #(href, "")
  }
}

/// Resolve `target` against the directory of `from_path` (a repo-relative
/// path such as `guides/use/cli.md`), collapsing `.` and `..` segments.
fn resolve_relative(from_path: String, target: String) -> String {
  let parts = string.split(from_path, "/")
  let segments = list.take(parts, list.length(parts) - 1)
  let resolved =
    list.fold(string.split(target, "/"), segments, fn(stack, seg) {
      case seg {
        "" | "." -> stack
        ".." -> drop_last(stack)
        _ -> list.append(stack, [seg])
      }
    })
  string.join(resolved, "/")
}

fn drop_last(stack: List(String)) -> List(String) {
  case stack {
    [] | [_only] -> []
    [head, ..rest] -> [head, ..drop_last(rest)]
  }
}

@external(javascript, "../guide_highlight_ffi.mjs", "supportsLanguage")
fn supports_language(language: String) -> Bool

@external(javascript, "../guide_highlight_ffi.mjs", "highlight")
fn highlight(
  source: String,
  language: String,
) -> #(String, String, Array(Array(#(String, String))))
