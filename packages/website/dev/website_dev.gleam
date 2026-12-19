import argv
import filepath
import gleam/bit_array
import gleam/int
import gleam/io
import gleam/javascript/promise
import gleam/list
import gleam/result
import gleam/string
import lustre/element
import midas/continuation
import midas/defunctionalise as d
import midas/node
import mysig/asset
import mysig/build
import mysig/dev
import mysig/route.{Route}
import simplifile
import snag
import website/routes/documentation
import website/routes/editor
import website/routes/guides
import website/routes/home
import website/routes/llms
import website/routes/news
import website/routes/news/archive
import website/routes/news/edition
import website/routes/roadmap
import website/routes/workspace

pub fn main() {
  do_main(argv.load().arguments)
}

fn do_main(args) {
  use result <- promise.map(case args {
    [] as args | ["develop", ..args] -> develop(args)
    ["build"] -> build()
    ["email"] -> email()

    _ ->
      promise.resolve(snag.error("no runner for: " <> args |> string.join(" ")))
  })
  case result {
    Ok(Nil) -> Nil
    Error(reason) -> io.println(snag.pretty_print(reason))
  }
}

fn develop(args) {
  let port = case args {
    ["--port", value, ..] ->
      case int.parse(value) {
        Ok(n) if n > 0 -> n
        _ -> 8081
      }
    _ -> 8081
  }
  dev.serve(routes(), port)
  promise.resolve(Ok(Nil))
}

fn build() {
  use files <- promise.try_await(build.to_files(routes()))
  list.try_each(files, fn(file) {
    let #(path, bytes) = file

    use Nil <- result.try(
      simplifile.create_directory_all(filepath.directory_name("./dist" <> path)),
    )
    simplifile.write_bits("./dist" <> path, bytes)
  })
  |> snag.map_error(simplifile.describe_error)
  |> promise.resolve
}

fn routes() {
  let assert Ok(share) = simplifile.read_bits("src/website/share.png")
  let assert Ok(pea) = simplifile.read_bits("src/website/images/pea.webp")

  Route(index: route.Page(home.page()), items: [
    #("llms.txt", Route(route.Static(<<llms.content():utf8>>), [])),
    #("share.png", Route(route.Static(share), [])),
    // Keep for old emails
    #("pea.webp", Route(route.Static(pea), [])),
    #(
      "documentation",
      Route(index: route.Page(documentation.page()), items: []),
    ),
    // This old editor was a shell only
    #("shell", Route(index: route.Page(editor.page()), items: [])),
    #("editor", Route(index: route.Page(workspace.page()), items: [])),
    #("guides", guides.route()),
    #("news", news.route()),
    #("roadmap", Route(index: route.Page(roadmap.page()), items: [])),
    // grout: the structured editor as a teaching tool. The index is a
    // static teaching page; the shell it iframes lives under
    // ../grout (built with `gleam build --target javascript`), served
    // as static bytes walked from disk at build time.
    #("grout", grout_route()),
  ])
}

/// The grout subtree: teaching page at the index, then the shell's
/// files (index.html, web/, and the whole javascript build) as static
/// routes, nested by directory.
fn grout_route() -> route.Route {
  // The teaching page is a Page (writes "grout/index.html"); the
  // shell entry lives under "editor" so the two do not overwrite each
  // other. The shell's own relative imports still resolve: its
  // index.html loads ./web/app.mjs and the modules load ../build/...,
  // with web/ and build/ kept as siblings under grout/.
  let teaching =
    simplifile.read_bits("src/website/routes/grout.html")
    |> result.unwrap(<<>>)
    |> bit_array.to_string
    |> result.unwrap("")
  Route(index: route.Page(asset.done(teaching)), items: [
    #("editor.html", static_leaf("../grout/index.html")),
    #("web", static_dir("../grout/web")),
    #("build", static_dir("../grout/build")),
  ])
}

fn static_leaf(path: String) -> route.Route {
  let bytes = simplifile.read_bits(path) |> result.unwrap(<<>>)
  Route(index: route.Static(bytes), items: [])
}

fn static_dir(path: String) -> route.Route {
  let entries = simplifile.read_directory(path) |> result.unwrap([])
  let items =
    list.filter_map(entries, fn(name) {
      let child = filepath.join(path, name)
      case simplifile.is_directory(child) {
        Ok(True) -> Ok(#(name, static_dir(child)))
        Ok(False) -> Ok(#(name, static_leaf(child)))
        Error(_) -> Error(Nil)
      }
    })
    |> list.sort(fn(a, b) { string.compare(a.0, b.0) })
  // Directory indexes must be Pages: a Static index is written at the
  // directory's own path, colliding with the children below it. A Page
  // writes path <> "/index.html" instead.
  let index = case simplifile.read_bits(filepath.join(path, "index.html")) {
    Ok(bytes) ->
      route.Page(asset.done(bit_array.to_string(bytes) |> result.unwrap("")))
    Error(_) -> route.Page(asset.done("<!doctype html><title>grout</title>"))
  }
  Route(index: index, items: items)
}

const replace_string = "!CONTENT!"

fn email() {
  let task =
    {
      use template <- continuation.try_then(d.read_file(
        "src/website/routes/news/edition/email.html",
      ))
      use template <- continuation.try(
        bit_array.to_string(template)
        |> result.replace_error("not a utf8 string"),
      )
      let assert [latest, ..] = archive.published
      let content =
        element.to_string(edition.render(
          latest,
          list.length(archive.published),
          "https://eyg.run/pea.webp",
        ))
      let output = string.replace(template, replace_string, content)
      d.write_file("email.html", <<output:utf8>>)
    }(fn(result) { d.Done(result.map_error(result, snag.new)) })

  node.run(task, ".")
}
