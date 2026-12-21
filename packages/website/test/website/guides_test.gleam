import gleam/int
import gleam/list
import gleam/string
import gleeunit/should
import pamphlet
import simplifile

// Regression gates over guides/*.md: every guide-to-guide link must resolve
// to a real slug, and every markdown table must stay well formed under the
// site's parser (jot). See the doc comments on the two `pub fn` tests.

/// Gate for guide markdown links.
///
/// Guide pages are served under /guides/<slug>/ (trailing slash in the
/// browser), so a relative link like `](eyg-syntax-guide)` resolves against
/// the page's own directory and 404s. This test fails when any markdown
/// link outside a code fence is relative rather than an absolute
/// `/guides/<slug>` path, an anchor (`#..`), or an external URL, or when a
/// `/guides/<slug>` target matches no guide — slugs derive from the
/// frontmatter `name` exactly as guides.gleam derives them. Merged after
/// docs/content-fixes, which rewrites the relative links still on main;
/// until then this gate fails on those nine links.
pub fn guide_links_resolve_test() {
  let assert Ok(paths) = simplifile.get_files("../../guides")
  let guides =
    paths
    |> list.filter(fn(path) { string.ends_with(path, ".md") })
  let slugs =
    guides
    |> list.filter_map(fn(path) {
      let assert Ok(text) = simplifile.read(path)
      let #(front, _) = pamphlet.parse(text)
      case list.key_find(front, "name") {
        Ok(name) ->
          Ok(
            name
            |> string.replace(" ", "-")
            |> string.replace("_", "-")
            |> string.lowercase
            |> string.trim,
          )
        Error(Nil) -> Error(Nil)
      }
    })
  let problems =
    guides
    |> list.map(fn(path) {
      let assert Ok(text) = simplifile.read(path)
      check_links(path, numbered(string.split(text, "\n")), slugs, guides)
    })
    |> list.flatten
  problems |> should.equal([])
}

/// Checks every link in one guide file, returning one problem string per
/// offending link (empty when the file is clean).
fn check_links(
  path: String,
  lines: List(#(Int, String)),
  slugs: List(String),
  guide_paths: List(String),
) -> List(String) {
  check_links_loop(lines, False, path, slugs, guide_paths, [])
}

/// Recurses through the file's numbered lines, skipping fenced code
/// blocks, accumulating one problem string per offending link.
fn check_links_loop(
  lines: List(#(Int, String)),
  in_fence: Bool,
  path: String,
  slugs: List(String),
  guide_paths: List(String),
  problems: List(String),
) -> List(String) {
  case lines {
    [] -> list.reverse(problems)
    [#(n, line), ..rest] -> {
      let in_fence = case string.starts_with(line, "```") {
        True -> !in_fence
        False -> in_fence
      }
      let problems = case in_fence {
        True -> problems
        False ->
          check_line_targets(
            path,
            n,
            string.to_graphemes(line),
            slugs,
            guide_paths,
            [],
          )
          |> list.append(problems)
      }
      check_links_loop(rest, in_fence, path, slugs, guide_paths, problems)
    }
  }
}

/// Finds every `](target)` in one line of markdown and classifies the target.
fn check_line_targets(
  path: String,
  n: Int,
  chars: List(String),
  slugs: List(String),
  guide_paths: List(String),
  problems: List(String),
) -> List(String) {
  case chars {
    [] -> problems
    ["]", "(", ..rest] -> {
      let #(target, rest) = take_until_close_paren(rest, [], "")
      let problems = case
        classify_link_target(target, slugs, path, guide_paths)
      {
        Ok(Nil) -> problems
        Error(reason) -> [
          problem(path, n, "link '" <> target <> "': " <> reason),
          ..problems
        ]
      }
      check_line_targets(path, n, rest, slugs, guide_paths, problems)
    }
    [_c, ..rest] ->
      check_line_targets(path, n, rest, slugs, guide_paths, problems)
  }
}

/// Consumes characters up to the closing `)` of a link target, returning
/// the target and the unconsumed remainder.
fn take_until_close_paren(
  chars: List(String),
  acc: List(String),
  target: String,
) -> #(String, List(String)) {
  case chars {
    [] -> #(target, [])
    [")", ..rest] -> #(target, rest)
    [c, ..rest] ->
      take_until_close_paren(rest, [c, ..acc], string.concat([target, c]))
  }
}

/// Classifies one link target: `Ok(Nil)` when it is external (`http`,
/// `mailto:`), an anchor (`#..`), the `/guides` index, a `/guides/<slug>`
/// path whose slug exists, or a relative file path that resolves (against
/// the guide's directory) to an existing repo file — the website's link
/// rewrite turns those into `/guides/<slug>` or `/<path>` URLs.
/// `Error(reason)` otherwise.
fn classify_link_target(
  target: String,
  slugs: List(String),
  path: String,
  guide_paths: List(String),
) -> Result(Nil, String) {
  case target {
    "http" <> _ -> Ok(Nil)
    "mailto:" <> _ -> Ok(Nil)
    "#" <> _ -> Ok(Nil)
    "/guides" -> Ok(Nil)
    "/guides/" <> slug ->
      case list.contains(slugs, slug) {
        True -> Ok(Nil)
        False ->
          Error(
            "unknown guide slug '" <> slug <> "' (no guide page derives it)",
          )
      }
    _ ->
      case resolve_file_link(path, target) {
        Ok(resolved) ->
          case list.contains(guide_paths, resolved) {
            True -> Ok(Nil)
            False ->
              case
                simplifile.is_file(resolved),
                simplifile.is_directory(resolved)
              {
                Ok(True), _ -> Ok(Nil)
                _, Ok(True) -> Ok(Nil)
                _, _ ->
                  Error(
                    "relative link '"
                    <> target
                    <> "' resolves to '"
                    <> resolved
                    <> "', which is not an existing file",
                  )
              }
          }
        Error(_) ->
          Error("relative link '" <> target <> "' has no file to resolve to")
      }
  }
}

/// Resolves a relative link target against the guide's directory, dropping
/// any `#fragment`, and returns the repo-relative path (the `../../` walk-up
/// prefix is kept, matching the `guide_paths` entries).
fn resolve_file_link(path: String, target: String) -> Result(String, Nil) {
  let file = case string.split(target, "#") {
    [head, ..] -> head
    [] -> ""
  }
  case file {
    "" -> Error(Nil)
    _ -> {
      let parts = string.split(path, "/")
      let dir = list.take(parts, list.length(parts) - 1)
      let resolved =
        list.fold(string.split(file, "/"), dir, fn(stack, seg) {
          case seg {
            "" | "." -> stack
            ".." -> drop_last(stack)
            _ -> list.append(stack, [seg])
          }
        })
      Ok(string.join(resolved, "/"))
    }
  }
}

fn drop_last(stack: List(String)) -> List(String) {
  case stack {
    [] | [_only] -> []
    [head, ..rest] -> [head, ..drop_last(rest)]
  }
}

/// Gate for guide markdown tables.
///
/// The site's parser (jot) consumes backtick-delimited code spans whole
/// when splitting table rows, so a literal `|` inside a code span is safe —
/// and escaping it (`\|`) puts a stray backslash on the rendered page. This
/// test fails a guide when:
///   1. a code span inside a table contains `\|`, or
///   2. rows of one table disagree on cell count (an unescaped pipe
///      splitting a cell, or a malformed row).
pub fn guide_tables_are_well_formed_test() {
  let assert Ok(paths) = simplifile.get_files("../../guides")
  let problems =
    paths
    |> list.filter(fn(path) { string.ends_with(path, ".md") })
    |> list.map(fn(path) {
      let assert Ok(text) = simplifile.read(path)
      scan_lines(path, numbered(string.split(text, "\n")))
    })
    |> list.flatten
  problems |> should.equal([])
}

/// Pairs each line with its 1-based line number, so problems can quote the
/// line they came from.
fn numbered(lines: List(String)) -> List(#(Int, String)) {
  number_loop(lines, 1, [])
}

/// Tail-recursive accumulator for `numbered`.
fn number_loop(
  lines: List(String),
  n: Int,
  acc: List(#(Int, String)),
) -> List(#(Int, String)) {
  case lines {
    [] -> list.reverse(acc)
    [line, ..rest] -> number_loop(rest, n + 1, [#(n, line), ..acc])
  }
}

/// Scans every numbered line of one file for table problems.
fn scan_lines(path: String, lines: List(#(Int, String))) -> List(String) {
  scan_loop(lines, False, False, 0, path, [])
}

/// Recurses through the lines tracking code-fence and table state. The
/// first row of a table fixes the expected cell count; any later row whose
/// count disagrees is reported.
fn scan_loop(
  lines: List(#(Int, String)),
  in_fence: Bool,
  in_table: Bool,
  expected: Int,
  path: String,
  problems: List(String),
) -> List(String) {
  case lines {
    [] -> list.reverse(problems)
    [#(n, line), ..rest] -> {
      let trimmed = string.trim(line)
      case string.starts_with(trimmed, "```") {
        True -> scan_loop(rest, !in_fence, False, 0, path, problems)
        False ->
          case in_fence {
            True -> scan_loop(rest, True, False, 0, path, problems)
            False ->
              case string.starts_with(trimmed, "|") {
                False -> scan_loop(rest, False, False, 0, path, problems)
                True ->
                  case scan_row(string.to_graphemes(line)) {
                    Error(reason) ->
                      scan_loop(rest, False, True, 0, path, [
                        problem(path, n, reason),
                        ..problems
                      ])
                    Ok(cells) -> {
                      let count = list.length(cells)
                      case in_table, count == expected {
                        False, _ ->
                          scan_loop(rest, False, True, count, path, problems)
                        True, True ->
                          scan_loop(rest, False, True, expected, path, problems)
                        True, False ->
                          scan_loop(rest, False, True, expected, path, [
                            problem(
                              path,
                              n,
                              "table row has "
                                <> int.to_string(count)
                                <> " cells, expected "
                                <> int.to_string(expected),
                            ),
                            ..problems
                          ])
                      }
                    }
                  }
              }
          }
      }
    }
  }
}

/// Formats one problem as `path:line: reason`.
fn problem(path: String, n: Int, reason: String) -> String {
  path <> ":" <> int.to_string(n) <> ": " <> reason
}

/// Splits one markdown table row into cells. Honours code spans (a pipe
/// inside them is content, not a separator) and flags `\|` inside a code
/// span, which renders a stray backslash on the page.
fn scan_row(chars: List(String)) -> Result(List(String), String) {
  scan_row_loop(chars, False, [], [])
}

/// Tail-recursive cell splitter: tracks code-span state, treats a literal
/// `|` inside a code span as content, errors on `\|` inside one, and
/// splits cells on `|` outside code spans.
fn scan_row_loop(
  chars: List(String),
  in_code: Bool,
  buffer: List(String),
  cells: List(String),
) -> Result(List(String), String) {
  case chars {
    [] -> Ok(list.reverse([string.concat(list.reverse(buffer)), ..cells]))
    ["`", ..rest] -> scan_row_loop(rest, !in_code, buffer, cells)
    ["\\", "|", ..rest] ->
      case in_code {
        True ->
          Error(
            "escaped pipe inside a code span: use a literal `|` instead "
            <> "(the backslash renders on the page)",
          )
        False -> scan_row_loop(rest, in_code, ["|", ..buffer], cells)
      }
    ["|", ..rest] ->
      case in_code {
        True -> scan_row_loop(rest, in_code, ["|", ..buffer], cells)
        False ->
          scan_row_loop(rest, in_code, [], [
            string.concat(list.reverse(buffer)),
            ..cells
          ])
      }
    [c, ..rest] -> scan_row_loop(rest, in_code, [c, ..buffer], cells)
  }
}
