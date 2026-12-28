import eyg/cli/internal/client
import eyg/cli/internal/file_config
import eyg/cli/internal/terminal
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import loam/os
import loam/system
import ogre/origin
import touch_grass/source

/// The dialect a run asked for. `--classes <table>` is the only switch that changes
/// what the program means: it turns on both experiments at once, the class-dictionary
/// pass and the `"""` string blocks the lexer reads only while the pass is on.
///
/// `contract`, `ffi` and `certificates` do not change the meaning of a program. They
/// say what the host is: which file declares the builtin set, which modules the host
/// is willing to run, and where each host's declaration is written. A name is callable
/// only when the declaration says it is and the host registered it, so all three are
/// collected together.
pub type OptIn {
  OptIn(
    classes: Option(source.Input),
    // `--macros` turns on the single expansion phase (parse →
    // expand → class-dictionary pass → infer.check). Off by
    // default, mirroring `--classes`: no flag means the parsed
    // tree flows on untouched.
    macros: Bool,
    macros_tier2: Bool,
    contract: Option(String),
    ffi: List(String),
    certificates: List(String),
  )
}

pub const off: OptIn =
  OptIn(
    classes: None,
    macros: False,
    macros_tier2: False,
    contract: None,
    ffi: [],
    certificates: [],
  )

pub type Config {
  Config(
    client: client.Client,
    dirs: os.Directories,
    styled: Bool,
    // `config.load` cannot know the dialect - the command line does - so the dispatcher
    // stamps it onto the config before a command runs.
    opt_in: OptIn,
  )
}

/// The tool's configuration, from the environment above the config file
/// above the built-in defaults. Explicit CLI flags are parsed in
/// `args.gleam` and bypass this loader entirely, so they always win.
///
/// `EYG_ORIGIN` is the hub: the origin writes go to and reads try first.
/// `EYG_ORIGINS` is a semicolon-separated list of fallbacks, tried in order
/// when the primary does not serve a CID. Neither ships a default list of
/// gateways: the hub below is this project's own, and a mirror is a choice
/// the operator makes. The same two settings may be saved in the config
/// file (`eyg config set origin ...`) under the keys `origin` and
/// `origins`; the environment wins over the file.
///
/// An origin that is not an origin is a failure, not a silent fallback: a
/// typo that quietly meant the default hub is the failure mode this rule is
/// about. A malformed config file is the same kind of failure.
pub fn load() -> system.Effect(Result(Config, String)) {
  use file_values <- system.then(file_config.load())
  use file_values <- system.try(file_values)
  use configured_origin <- system.then(system.env("EYG_ORIGIN"))
  use configured_mirrors <- system.then(system.env("EYG_ORIGINS"))
  use origin <- system.try(parse_origin(
    configured_origin,
    file_config.lookup(file_values, file_config.origin_key),
  ))
  use mirrors <- system.try(parse_mirrors(
    configured_mirrors,
    file_config.lookup(file_values, file_config.origins_key),
  ))
  use dirs <- system.then(os.directories())
  use dirs <- system.try(
    dirs
    |> result.map_error(fn(_) { "the platform directories could not be read" }),
  )
  let client = client.Client(origin:, mirrors:)
  // TODO move interactive check to system
  system.Done(
    Ok(Config(client:, dirs:, styled: terminal.styled(), opt_in: off)),
  )
}

/// A copy of the config with the macro-expansion flag set, as
/// the command line asked for it. `False` is the default and
/// leaves expansion off.
pub fn with_macros(config: Config, macros: Bool) -> Config {
  Config(
    client: config.client,
    dirs: config.dirs,
    styled: config.styled,
    opt_in: OptIn(..config.opt_in, macros: macros),
  )
}

/// A copy of the config with the tier-2 macro expansion opt-in set.
pub fn with_macros_tier2(config: Config, macros_tier2: Bool) -> Config {
  Config(
    client: config.client,
    dirs: config.dirs,
    styled: config.styled,
    opt_in: OptIn(..config.opt_in, macros_tier2: macros_tier2),
  )
}

/// A copy of the config with the dialect only, the boundary left undeclared.
pub fn with_classes(config: Config, classes: Option(source.Input)) -> Config {
  with_dialect(config, classes, None, [], [])
}

/// A copy of the config with this run's dialect and its declared boundary on it.
pub fn with_dialect(
  config: Config,
  classes: Option(source.Input),
  contract: Option(String),
  ffi: List(String),
  certificates: List(String),
) -> Config {
  Config(
    client: config.client,
    dirs: config.dirs,
    styled: config.styled,
    opt_in: OptIn(
      classes: classes,
      macros: False,
      macros_tier2: False,
      contract: contract,
      ffi: ffi,
      certificates: certificates,
    ),
  )
}

fn parse_origin(configured: Option(String), from_file: Option(String)) {
  case configured {
    Some(text) ->
      case origin.from_string(text) {
        Ok(parsed) -> Ok(parsed)
        Error(_) -> Error("EYG_ORIGIN '" <> text <> "' is not an origin")
      }
    None ->
      case from_file {
        Some(text) ->
          case origin.from_string(text) {
            Ok(parsed) -> Ok(parsed)
            Error(_) ->
              Error("config file origin '" <> text <> "' is not an origin")
          }
        None -> Ok(origin.https("eyg.run"))
      }
  }
}

fn parse_mirrors(configured: Option(String), from_file: Option(String)) {
  let effective = case configured {
    Some(text) if text != "" -> Some(text)
    _ -> from_file
  }
  case effective {
    None -> Ok([])
    Some("") -> Ok([])
    Some(text) ->
      list.try_map(string.split(text, ";"), fn(entry) {
        case origin.from_string(entry) {
          Ok(parsed) -> Ok(parsed)
          Error(_) -> Error("origins entry '" <> entry <> "' is not an origin")
        }
      })
  }
}
