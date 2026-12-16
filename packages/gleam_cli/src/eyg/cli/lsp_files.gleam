//// The weave M3 file tier (W3.9): the one place the LSP server asks the
//// disk a question (docs/plan/structured-editors/weave.md).
////
//// The protocol core (lsp.gleam) is pure by design - every request there
//// is a function of the documents the server holds. The file tier breaks
//// that purity exactly once, and records it: an import resolves against
//// the filesystem, and whether the target exists is a fact only the disk
//// knows. The deviation is deliberate and scoped - `file_exists` is the
//// only effectful function here; every uri and path helper is pure string
//// work, testable without a filesystem.
////
//// The uri rule: `file://` is the only scheme with a file tier. A
//// published module (a hub uri, a content address) has no path to resolve
//// against, and `resolve` answers None - the caller reports that, never
//// guesses a path (the D3 diagnostic's second case).
////
//// The recorded boundary: no percent-encoding at prototype depth. A path
//// carrying a space or a non-ASCII byte rides through as-is, the same
//// boundary the utf-16 position rule in lsp.gleam records.

import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import simplifile

/// The `file://` scheme's prefix - the only scheme this tier resolves.
const file_scheme = "file://"

/// A `file://` uri's filesystem path, or None for any other scheme. Pure.
pub fn path_of_uri(uri: String) -> Option(String) {
  case string.starts_with(uri, file_scheme) {
    True -> Some(string.drop_start(uri, string.byte_size(file_scheme)))
    False -> None
  }
}

/// A filesystem path's `file://` uri. Pure.
pub fn uri_of_path(path: String) -> String {
  file_scheme <> path
}

/// Resolve a relative import's location against the document it is written
/// in. Pure: the candidate path is computed here; whether it exists is
/// `file_exists`'s question. None when the document is not a file:// uri -
/// a published module's relative imports have no file tier (D3's second
/// case), and the caller says so instead of guessing.
pub fn resolve(document_uri: String, location: String) -> Option(String) {
  case path_of_uri(document_uri) {
    None -> None
    Some(doc_path) ->
      case directory_of(doc_path) {
        None -> Some(normalize(location))
        Some(directory) -> Some(normalize(directory <> "/" <> location))
      }
  }
}

/// The directory part of an absolute path: everything before the last `/`.
/// None for a bare name - a file:// uri is absolute by construction, so
/// this is the defensive case, and `resolve` treats a bare location as its
/// own candidate rather than guessing a directory.
fn directory_of(path: String) -> Option(String) {
  case string.split(path, "/") {
    [] -> None
    segments ->
      case list.reverse(segments) {
        [_last, ..rest] -> Some(string.join(list.reverse(rest), "/"))
        _ -> None
      }
  }
}

/// Collapse `.` and `..` segments - the resolution a `cd` would do, in
/// string form. A `..` at the root stays at the root: the filesystem's own
/// rule, said here so the candidate never escapes upward.
fn normalize(path: String) -> String {
  let absolute = string.starts_with(path, "/")
  let walked =
    list.fold(string.split(path, "/"), [], fn(stack, segment) {
      case segment {
        "" | "." -> stack
        ".." ->
          case stack {
            [] -> []
            [_top, ..rest] -> rest
          }
        _ -> [segment, ..stack]
      }
    })
  case absolute {
    True -> "/" <> string.join(list.reverse(walked), "/")
    False -> string.join(list.reverse(walked), "/")
  }
}

/// Does the path name a file on disk? The file tier's one effectful
/// function - the recorded deviation from the pure protocol core. A path
/// that is a directory, that does not exist, or that the filesystem refuses
/// to stat, all answer False: an import resolves only to a file.
pub fn file_exists(path: String) -> Bool {
  case simplifile.is_file(path) {
    Ok(True) -> True
    _ -> False
  }
}
