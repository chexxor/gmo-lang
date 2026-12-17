//// A minimal ustar reader and writer: uncompressed tar, regular files only.
////
//// `.eygpkg` is a tar, and the security rules around extracting an archive
//// someone else made are the point of this file being small and strict. The
//// reader accepts regular-file entries whose names are relative and contain
//// no `..`, caps the entry count, the per-entry size and the total size, and
//// refuses every other typeflag - symlinks, hardlinks, devices, fifos and
//// directories are not entries of a bundle. The writer emits the same shape
//// it accepts, so a bundle written by `eyg bundle` is a bundle `eyg add` reads.
////
//// Byte arithmetic stays in bit syntax: block bytes are not text, and a
//// checksum is a sum of bytes, not of characters.

import gleam/bit_array
import gleam/int
import gleam/list
import gleam/result
import gleam/string

pub type Entry {
  Entry(name: String, contents: BitArray)
}

pub type Limits {
  Limits(max_entries: Int, max_entry: Int, max_total: Int)
}

/// Conservative caps: a bundle is a handful of modules, not a filesystem
/// image. A zip bomb meets the total cap first.
pub const default_limits =
  Limits(max_entries: 4096, max_entry: 16_777_216, max_total: 67_108_864)

const block_size = 512

// ---------------------------------------------------------------- writing

/// The tar bytes for `entries`. A name that does not fit the ustar name field
/// is refused rather than silently split: a bundle entry's name is an address,
/// and an address that spans two fields is not one.
pub fn write(entries: List(Entry)) -> Result(BitArray, String) {
  case
    list.try_map(entries, fn(entry) {
      case string.byte_size(entry.name) <= 100 {
        False ->
          Error(
            "a bundle entry name is too long for the tar header: every name must fit 100 bytes",
          )
        True -> name_allowed(entry.name)
      }
    })
  {
    Error(reason) -> Error(reason)
    Ok(_) -> {
      let parts =
        list.map(entries, fn(entry) {
          let contents = entry.contents
          let size = bit_array.byte_size(contents)
          bit_array.concat([
            header(entry.name, size),
            contents,
            zeros(pad_to(size)),
          ])
        })
      Ok(bit_array.concat(list.append(parts, [zeros(2 * block_size)])))
    }
  }
}

fn header(name: String, size: Int) -> BitArray {
  // The checksum is computed with its own field as eight spaces, then the
  // field is replaced. Everything else is fixed: mode 0644, zero ids, zero
  // mtime, regular file, empty linkname, ustar 00.
  let with_spaces =
    bit_array.concat([
      field(name, 100),
      field("0000644", 8),
      field("0000000", 8),
      field("0000000", 8),
      field(octal(size, 11), 12),
      field(octal(0, 11), 12),
      bit_array.from_string("        "),
      bit_array.from_string("0"),
      field("", 100),
      bit_array.from_string("ustar"),
      <<0>>,
      bit_array.from_string("00"),
      field("root", 32),
      field("root", 32),
      field("0000000", 8),
      field("0000000", 8),
      field("", 155),
      field("", 12),
    ])
  let checksum = octal(sum_bytes(with_spaces), 6)
  bit_array.concat([
    take(with_spaces, 0, 148),
    bit_array.from_string(checksum <> "\u{0000} "),
    take(with_spaces, 156, block_size - 156),
  ])
}

fn field(value: String, width: Int) -> BitArray {
  let bytes = bit_array.from_string(value)
  let size = bit_array.byte_size(bytes)
  case size >= width {
    True -> bytes
    False -> bit_array.concat([bytes, zeros(width - size)])
  }
}

fn take(bits: BitArray, at: Int, length: Int) -> BitArray {
  case bit_array.slice(bits, at: at, take: length) {
    Ok(slice) -> slice
    Error(Nil) -> panic as "the header slice is out of range"
  }
}

fn sum_bytes(bits: BitArray) -> Int {
  sum_bytes_loop(bits, 0)
}

fn sum_bytes_loop(bits: BitArray, acc: Int) -> Int {
  case bits {
    <<byte:8, rest:bits>> -> sum_bytes_loop(rest, acc + byte)
    <<>> -> acc
    _ -> panic as "the checksum sees whole bytes only"
  }
}

fn pad_to(size: Int) -> Int {
  case size % block_size {
    0 -> 0
    remainder -> block_size - remainder
  }
}

fn zeros(count: Int) -> BitArray {
  list.repeat(<<0>>, count)
  |> bit_array.concat
}

fn octal(value: Int, width: Int) -> String {
  let digits = octal_digits(value)
  let size = bit_array.byte_size(digits)
  // The pad is the character '0', not NUL bytes: a field of NULs reads
  // back as the empty string, and the empty string is size 0.
  let padded = case size >= width {
    True -> digits
    False ->
      bit_array.concat([
        list.repeat(<<48>>, width - size) |> bit_array.concat,
        digits,
      ])
  }
  case bit_array.to_string(padded) {
    Ok(text) -> text
    Error(Nil) -> panic as "octal digits are ascii"
  }
}

fn octal_digits(value: Int) -> BitArray {
  case value {
    0 -> <<48>>
    _ -> bit_array.append(octal_digits(value / 8), <<{ 48 + value % 8 }>>)
  }
}

// ---------------------------------------------------------------- reading

/// Read a tar into entries, applying the limits. Every rejection names itself:
/// a bundle that fails here fails `eyg add`, and the reason is the report.
pub fn read(bytes: BitArray, limits: Limits) -> Result(List(Entry), String) {
  read_loop(bytes, limits, [], 0, 0)
}

fn read_loop(
  bytes: BitArray,
  limits: Limits,
  acc: List(Entry),
  total: Int,
  entries: Int,
) -> Result(List(Entry), String) {
  case bytes {
    <<header:bytes-size(block_size), rest:bits>> ->
      case parse_header(header) {
        Error(reason) -> Error(reason)
        Ok(#("", "", 0)) ->
          // The first of the two zero blocks that end the archive.
          case end_of_archive(rest) {
            Ok(_) -> Ok(list.reverse(acc))
            Error(reason) -> Error(reason)
          }
        Ok(#(name, typeflag, size)) ->
          entry(limits, acc, total, entries, name, typeflag, size, rest)
      }
    _ ->
      Error(
        "the bundle ends mid-header: a tar file is a whole number of 512 byte blocks",
      )
  }
}

fn end_of_archive(rest: BitArray) -> Result(List(Entry), String) {
  case rest {
    <<second:bytes-size(block_size), _rest:bits>> ->
      case parse_header(second) {
        Ok(#("", "", 0)) -> Ok([])
        _ -> Error("the bundle's end marker is not a second zero block")
      }
    _ -> Error("the bundle ends before the second zero block")
  }
}

fn entry(
  limits: Limits,
  acc: List(Entry),
  total: Int,
  entries: Int,
  name: String,
  typeflag: String,
  size: Int,
  rest: BitArray,
) -> Result(List(Entry), String) {
  case entry_allowed(name, typeflag) {
    Error(reason) -> Error(reason)
    Ok(_) -> check_caps(limits, acc, total, entries, name, size, rest)
  }
}

/// The structural rules: a bundle entry is a regular file with a relative,
/// non-escaping name. Symlinks, hardlinks, devices, fifos, directories and
/// absolute or `..` paths are refused here, before any bytes are read -
/// extraction into a CID-named store makes path traversal inexpressible, and
/// this is the other half of that fix.
fn entry_allowed(name: String, typeflag: String) -> Result(Nil, String) {
  case typeflag {
    "0" -> name_allowed(name)
    "1" ->
      Error(
        "the bundle contains a symlink entry ("
        <> name
        <> "): bundles carry regular files only",
      )
    "2" ->
      Error(
        "the bundle contains a hardlink entry ("
        <> name
        <> "): bundles carry regular files only",
      )
    "3" | "4" | "5" | "6" ->
      Error(
        "the bundle contains a device, directory or fifo entry ("
        <> name
        <> "): bundles carry regular files only",
      )
    other ->
      Error(
        "the bundle contains an entry of unknown type ("
        <> name
        <> ", typeflag "
        <> other
        <> ")",
      )
  }
}

fn name_allowed(name: String) -> Result(Nil, String) {
  let has_parent = string.contains(name, "..")
  let has_backslash = string.contains(name, "\\")
  case name, string.starts_with(name, "/"), has_parent, has_backslash {
    "", _, _, _ -> Error("the bundle contains an entry with an empty name")
    _, True, _, _ ->
      Error(
        "the bundle contains an entry with an absolute path (" <> name <> ")",
      )
    _, _, True, _ ->
      Error(
        "the bundle contains an entry that escapes its directory ("
        <> name
        <> ")",
      )
    _, _, _, True ->
      Error(
        "the bundle contains an entry with a backslash in its name ("
        <> name
        <> ")",
      )
    _, _, _, _ -> Ok(Nil)
  }
}

fn check_caps(
  limits: Limits,
  acc: List(Entry),
  total: Int,
  entries: Int,
  name: String,
  size: Int,
  rest: BitArray,
) -> Result(List(Entry), String) {
  case entries + 1 > limits.max_entries {
    True ->
      Error(
        "the bundle has more than "
        <> int.to_string(limits.max_entries)
        <> " entries",
      )
    False ->
      case size > limits.max_entry {
        True ->
          Error(
            "the entry "
            <> name
            <> " is larger than the per-entry cap of "
            <> int.to_string(limits.max_entry)
            <> " bytes",
          )
        False ->
          case total + size > limits.max_total {
            True ->
              Error(
                "the bundle would decompress past the total cap of "
                <> int.to_string(limits.max_total)
                <> " bytes",
              )
            False ->
              case read_entry(name, size, rest) {
                Error(reason) -> Error(reason)
                Ok(#(contents, after)) ->
                  read_loop(
                    after,
                    limits,
                    [Entry(name, contents), ..acc],
                    total + size,
                    entries + 1,
                  )
              }
          }
      }
  }
}

// The entry's contents, and the bytes after the entry's padding: the reader
// continues with what is left, so one truncated tail cannot hide the entries
// before it.
fn read_entry(
  name: String,
  size: Int,
  rest: BitArray,
) -> Result(#(BitArray, BitArray), String) {
  // Data, then its padding to the next block boundary.
  let padded = size + pad_to(size)
  case bit_array.slice(rest, at: 0, take: padded) {
    Error(Nil) ->
      Error(
        "the entry " <> name <> " is truncated: the bundle ends inside its data",
      )
    Ok(chunk) ->
      case bit_array.slice(chunk, at: 0, take: size) {
        Error(Nil) -> Error("the entry " <> name <> " is truncated")
        Ok(contents) ->
          case
            bit_array.slice(
              rest,
              at: padded,
              take: bit_array.byte_size(rest) - padded,
            )
          {
            Error(Nil) ->
              Error(
                "the entry "
                <> name
                <> " is truncated: the bundle ends inside its padding",
              )
            Ok(after) -> Ok(#(contents, after))
          }
      }
  }
}

fn parse_header(header: BitArray) -> Result(#(String, String, Int), String) {
  case bit_array.slice(header, at: 0, take: 100) {
    Error(Nil) -> Error("a tar header is 512 bytes")
    Ok(name_field) ->
      case strip_nuls(name_field) {
        Error(reason) -> Error(reason)
        Ok(name) ->
          case bit_array.slice(header, at: 156, take: 1) {
            Error(Nil) -> Error("a tar header is 512 bytes")
            Ok(typeflag_field) ->
              case strip_nuls(typeflag_field) {
                Error(reason) -> Error(reason)
                Ok(typeflag) ->
                  case bit_array.slice(header, at: 124, take: 12) {
                    Error(Nil) -> Error("a tar header is 512 bytes")
                    Ok(size_field) ->
                      parse_size(name, size_field)
                      |> result.map(fn(size) { #(name, typeflag, size) })
                  }
              }
          }
      }
  }
}

fn parse_size(name: String, field: BitArray) -> Result(Int, String) {
  strip_nuls(field)
  |> result.try(fn(text) {
    let text = string.trim(text)
    case text {
      "" -> Ok(0)
      _ ->
        case octal_value(text) {
          Ok(value) -> Ok(value)
          Error(_) ->
            Error(
              "the entry "
              <> name
              <> " has a size field that is not octal: "
              <> text,
            )
        }
    }
  })
}

fn strip_nuls(field: BitArray) -> Result(String, String) {
  case bit_array.to_string(field) {
    Ok(text) ->
      Ok(case string.split(text, on: "\u{0000}") {
        [first, ..] -> first
        [] -> ""
      })
    Error(Nil) -> Error("a tar header field is not valid UTF-8")
  }
}

fn octal_value(text: String) -> Result(Int, String) {
  case string.is_empty(text) {
    True -> Error("empty octal field")
    False -> octal_loop(text, 0, 0)
  }
}

// Left to right: acc * 8 + digit only accumulates the right value when the
// most significant digit arrives first. Right to left it reverses the field.
fn octal_loop(text: String, at: Int, acc: Int) -> Result(Int, String) {
  case string.slice(text, at, 1) {
    "" -> Ok(acc)
    digit ->
      case int.parse(digit_to_number(digit)) {
        Error(Nil) -> Error("not an octal digit: " <> digit)
        Ok(number) -> octal_loop(text, at + 1, acc * 8 + number)
      }
  }
}

fn digit_to_number(digit: String) -> String {
  case digit {
    "0" -> "0"
    "1" -> "1"
    "2" -> "2"
    "3" -> "3"
    "4" -> "4"
    "5" -> "5"
    "6" -> "6"
    "7" -> "7"
    _ -> ""
  }
}
