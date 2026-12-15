import eyg/cli/internal/tar
import gleam/bit_array
import gleam/list
import gleam/string

/// The reader is the security boundary of a bundle someone else made, so the
/// tests patch bytes of a bundle the writer produced and check the reader
/// refuses exactly the shape it promises to refuse. Integrity of the payload
/// is the manifest's job (every block is named by its CID); the reader does
/// not verify the tar checksum, and a tampered header is caught by the name,
/// typeflag or size rules here.
fn entry(name: String, contents: String) -> tar.Entry {
  tar.Entry(name, bit_array.from_string(contents))
}

fn raw_entry(name: String, contents: BitArray) -> tar.Entry {
  tar.Entry(name, contents)
}

fn replace_at(bytes: BitArray, at: Int, replacement: BitArray) -> BitArray {
  let assert Ok(head) = bit_array.slice(bytes, at: 0, take: at)
  let tail_at = at + bit_array.byte_size(replacement)
  let assert Ok(tail) =
    bit_array.slice(
      bytes,
      at: tail_at,
      take: bit_array.byte_size(bytes) - tail_at,
    )
  bit_array.concat([head, replacement, tail])
}

pub fn round_trip_preserves_names_and_contents_test() {
  let entries = [
    entry("manifest.json", "{}"),
    raw_entry("blocks/baguqeera", <<1, 2, 3>>),
    entry(
      "blocks/a-longer-payload",
      "more bytes than fit in one block? no - but more than a handful",
    ),
  ]
  let assert Ok(bytes) = tar.write(entries)
  let assert Ok(read) = tar.read(bytes, tar.default_limits)
  assert read == entries
}

pub fn empty_bundle_round_trips_test() {
  let assert Ok(bytes) = tar.write([])
  let assert Ok([]) = tar.read(bytes, tar.default_limits)
}

pub fn writer_refuses_names_the_reader_refuses_test() {
  list.each(["/etc/passwd", "a/../../b", "back\\slash", ""], fn(name) {
    let assert Error(_) = tar.write([entry(name, "x")])
  })
}

pub fn reader_refuses_symlink_entries_test() {
  let assert Ok(bytes) = tar.write([entry("blocks/a", "payload")])
  // The typeflag byte, offset 156, becomes "1" (symlink).
  let tampered = replace_at(bytes, 156, <<49>>)
  let assert Error(reason) = tar.read(tampered, tar.default_limits)
  assert string.contains(reason, "symlink")
}

pub fn reader_refuses_absolute_paths_test() {
  let assert Ok(bytes) = tar.write([entry("blocks/a", "payload")])
  // The first name byte becomes "/": "/locks/a".
  let tampered = replace_at(bytes, 0, <<47>>)
  let assert Error(reason) = tar.read(tampered, tar.default_limits)
  assert string.contains(reason, "absolute")
}

pub fn reader_refuses_escaping_names_test() {
  let assert Ok(bytes) = tar.write([entry("blocks/a", "payload")])
  // The first two name bytes become "..": "..ocks/a".
  let tampered = replace_at(bytes, 0, bit_array.from_string(".."))
  let assert Error(reason) = tar.read(tampered, tar.default_limits)
  assert string.contains(reason, "escapes")
}

pub fn reader_refuses_names_that_are_not_utf8_test() {
  let assert Ok(bytes) = tar.write([entry("blocks/a", "payload")])
  let tampered = replace_at(bytes, 0, <<255>>)
  let assert Error(reason) = tar.read(tampered, tar.default_limits)
  assert string.contains(reason, "UTF-8")
}

pub fn reader_refuses_truncated_bundles_test() {
  let assert Ok(bytes) = tar.write([entry("blocks/a", "payload")])
  let truncated =
    bit_array.slice(bytes, at: 0, take: bit_array.byte_size(bytes) - 10)
  let assert Ok(truncated) = truncated
  let assert Error(_) = tar.read(truncated, tar.default_limits)
}

pub fn reader_refuses_a_bare_header_test() {
  // Not a whole number of 512 byte blocks.
  let assert Error(reason) = tar.read(<<1, 2, 3>>, tar.default_limits)
  assert string.contains(reason, "512 byte blocks")
}

pub fn reader_refuses_a_corrupt_end_marker_test() {
  let assert Ok(bytes) = tar.write([entry("blocks/a", "x")])
  // header + padded data + zero block + zero block: the second zero block
  // starts at 1536. Corrupting it must not read as the end of the archive.
  let tampered = replace_at(bytes, 1536, <<1>>)
  let assert Error(reason) = tar.read(tampered, tar.default_limits)
  assert string.contains(reason, "end marker")
}

pub fn reader_enforces_the_per_entry_cap_test() {
  let assert Ok(bytes) = tar.write([entry("blocks/a", "0123456789")])
  let limits = tar.Limits(max_entries: 16, max_entry: 4, max_total: 1024)
  let assert Error(reason) = tar.read(bytes, limits)
  assert string.contains(reason, "per-entry cap")
}

pub fn reader_enforces_the_total_cap_test() {
  let assert Ok(bytes) = tar.write([entry("blocks/a", "0123456789")])
  let limits = tar.Limits(max_entries: 16, max_entry: 1024, max_total: 4)
  let assert Error(reason) = tar.read(bytes, limits)
  assert string.contains(reason, "total cap")
}

pub fn reader_enforces_the_entry_count_cap_test() {
  let entries = [entry("blocks/a", "x"), entry("blocks/b", "y")]
  let assert Ok(bytes) = tar.write(entries)
  let limits = tar.Limits(max_entries: 1, max_entry: 1024, max_total: 4096)
  let assert Error(reason) = tar.read(bytes, limits)
  assert string.contains(reason, "entries")
}

pub fn reader_refuses_a_size_field_that_is_not_octal_test() {
  let assert Ok(bytes) = tar.write([entry("blocks/a", "payload")])
  // The 12 byte size field at offset 124 becomes text, not octal.
  let tampered = replace_at(bytes, 124, bit_array.from_string("xxxxxxxxxxxx"))
  let assert Error(reason) = tar.read(tampered, tar.default_limits)
  assert string.contains(reason, "not octal")
}
