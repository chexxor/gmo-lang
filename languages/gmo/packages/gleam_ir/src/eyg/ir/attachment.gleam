//// The attachment tag registry (proposal §6.1).
////
//// An attachment is a block whose CID is named under a multicodec
//// **private-use** code, never assigned a public meaning. Codes are
//// allocated append-only from `0x300000`–`0x3FFFFF` and never reused;
//// the tag is a function of the CID's code, so a reader derives it
//// from the address alone and no tag travels with the bytes.
////
//// Four tags are pre-allocated. A tag this toolchain does not know
//// (a private-use code outside the registry, or any code in the range
//// not listed here) is an *unknown* tag: it is retained on `add` and
//// by GC and verified by re-hash, but no consumer reads it (§6.1).
//// The range test is therefore not the registry test: `is_attachment_code`
//// says the code claims to be an attachment, `tag_of_code` says which
//// known tenant it is.

/// First code of the private-use range attachments are allocated from.
pub const range_start = 0x300_000

/// Last code of the private-use range attachments are allocated from.
pub const range_end = 0x3FF_FFF

/// `eyg/classes/1` — class definitions + instance entries.
pub const classes_code = 0x300_001

/// `eyg/source/1` — the user-written bytes of the block named by `for`.
pub const source_code = 0x300_002

/// `eyg/sourcemap/1` — occurrence-address → span entries.
pub const sourcemap_code = 0x300_003

/// `eyg/release/1` — the release descriptor binding roots + attachments.
pub const release_code = 0x300_004

/// The known tags, in allocation order.
pub const known = #(
  #("eyg/classes/1", classes_code),
  #("eyg/source/1", source_code),
  #("eyg/sourcemap/1", sourcemap_code),
  #("eyg/release/1", release_code),
)

/// The tag a known code names, or `Error(Nil)` for an unallocated code.
pub fn tag_of_code(code: Int) -> Result(String, Nil) {
  case code {
    0x300_001 -> Ok("eyg/classes/1")
    0x300_002 -> Ok("eyg/source/1")
    0x300_003 -> Ok("eyg/sourcemap/1")
    0x300_004 -> Ok("eyg/release/1")
    _ -> Error(Nil)
  }
}

/// The code a known tag name allocates, or `Error(Nil)` for a name this
/// toolchain does not know. A bundle naming an unknown tag is retained
/// as an unknown attachment; only a code can name an attachment CID.
pub fn code_of_tag(tag: String) -> Result(Int, Nil) {
  case tag {
    "eyg/classes/1" -> Ok(classes_code)
    "eyg/source/1" -> Ok(source_code)
    "eyg/sourcemap/1" -> Ok(sourcemap_code)
    "eyg/release/1" -> Ok(release_code)
    _ -> Error(Nil)
  }
}

/// True when `code` claims to be an attachment: inside the private-use
/// range, whether or not this toolchain knows the tag. A module block
/// (dag-json) is never in the range, so this separates attachments
/// from modules without consulting the registry.
pub fn is_attachment_code(code: Int) -> Bool {
  code >= range_start && code <= range_end
}
