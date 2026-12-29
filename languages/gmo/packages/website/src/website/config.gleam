import gleam/list
import gleam/result
import gleam/string
import ogre/origin
import plinth/browser/location
import plinth/browser/window
import website/routes/documentation/language

pub type Config {
  Config(origin: origin.Origin, language: language.Language)
}

/// The documentation SPA's language is carried by the URL:
/// /documentation/<lang>/... with <lang> in eyg, gmo, seq.
/// Anything else (including the bare /documentation/) is EYG.
pub fn load() {
  let pathname =
    location.pathname(window.location(window.self()))
    |> string.split("/")
  let language =
    pathname
    |> list.drop_while(fn(segment) { segment != "documentation" })
    |> list.drop(1)
    |> list.first
    |> result.map(language.from_segment)
    |> result.unwrap(language.Eyg)
  case origin.from_string(location.origin(window.location(window.self()))) {
    Ok(origin) -> Config(origin:, language:)

    _ -> panic as "No apps configured"
  }
}
