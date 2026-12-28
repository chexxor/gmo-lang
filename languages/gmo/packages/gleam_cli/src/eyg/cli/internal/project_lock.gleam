//// The project lockfile load: the `eyg.lock` beside an entry source, as the
//// `lock` tier of `execute.State` (M1.75).
////
//// The lockfile lives beside the source it pins - a file's directory for a
//// file input, the working directory for an inline source - because v1
//// lookup is the entry file's directory only; there is no upward search to a
//// project root yet. A lockfile that is not a lockfile is a refusal, not a
//// miss: a typo must not silently drop pins.

import eyg/ir/tree as ir
import filepath
import gleam/option.{type Option, None, Some}
import loam/lock
import loam/system
import touch_grass/source as source_io

/// The lockfile beside the entry source, or `None` when there is none. The
/// directory comes from the parsed module's own origin - a file blames the
/// file's directory, an inline source the working directory - so every caller
/// reads the lock beside the bytes the reader actually opened.
pub fn load(
  module: ir.Node(source_io.Location),
  cwd: String,
) -> system.Effect(Result(Option(lock.Lockfile), String)) {
  let dir = case module.1.origin {
    source_io.Host(path:) -> filepath.directory_name(path)
    _ -> cwd
  }
  let path = filepath.join(dir, "eyg.lock")
  use info <- system.then(system.file_info(path))
  case info {
    // No lockfile beside the source: the ordinary `None`, and the run
    // resolves names through records and the hub as before.
    Error(_) -> system.Done(Ok(None))
    Ok(_) -> {
      use text <- system.then(system.read_file(path))
      case text {
        Error(_) -> system.Done(Ok(None))
        Ok(content) ->
          case lock.parse(content) {
            Ok(locked) -> system.Done(Ok(Some(locked)))
            Error(reason) -> system.Done(Error(reason))
          }
      }
    }
  }
}
