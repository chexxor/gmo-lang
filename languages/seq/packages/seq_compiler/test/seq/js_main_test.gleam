//// Content-reference resolution for the JavaScript `run` path
//// (`seq_compiler/js_main`): a `#<cid>` lowered to an IR reference
//// is spliced from the local block store, hash-verified first, so a
//// SEQ program importing a flux packet by CID evaluates under
//// node/bun exactly as `eyg run` does. JavaScript target only: the
//// resolver reads files and hashes through host FFI.

@target(javascript)
import eyg/interpreter/expression
@target(javascript)
import eyg/interpreter/simple_debug
@target(javascript)
import eyg/ir/dag_json
@target(javascript)
import eyg/ir/tree as ir
@target(javascript)
import gleam/io
@target(javascript)
import gleam/string
@target(javascript)
import gleeunit/should
@target(javascript)
import multiformats/cid/v1
@target(javascript)
import seq_compiler/js_main

@target(javascript)
@external(javascript, "../seq_compiler/ffi.mjs", "makeDir")
fn make_dir(path: String) -> Result(Nil, String)

@target(javascript)
@external(javascript, "../seq_compiler/ffi.mjs", "writeFileBytes")
fn write_file_bytes(path: String, bytes: BitArray) -> Result(Nil, String)

@target(javascript)
@external(javascript, "../seq_compiler/ffi.mjs", "cidOfBytes")
fn cid_of_bytes(code: Int, bytes: BitArray) -> Result(String, String)

@target(javascript)
@external(javascript, "../seq_compiler/ffi.mjs", "env")
fn env_var(name: String) -> Result(String, String)

@target(javascript)
/// A packet shaped like a flux consumer's: a record with a `query`
/// function returning one road pair.
fn packet() -> ir.Node(Nil) {
  ir.record([
    #(
      "query",
      ir.func(
        ["_pred"],
        ir.list([
          ir.record([
            #("_0", ir.string("Oslo")),
            #("_1", ir.string("Bergen")),
          ]),
        ]),
      ),
    ),
  ])
}

@target(javascript)
/// `let g = #<cid>; g.query("Path")`
fn consumer(cid: v1.Cid) -> ir.Node(Nil) {
  ir.let_(
    "g",
    ir.reference(cid),
    ir.apply(ir.get(ir.variable("g"), "query"), ir.string("Path")),
  )
}

@target(javascript)
fn tmp_root() -> String {
  case env_var("TMPDIR") {
    Ok(dir) -> dir
    Error(_) -> "/tmp"
  }
  <> "/seqc_store_test"
}

@target(javascript)
/// Seed `packet()` under its own CID in a throwaway block store and
/// return the store root. The CID is computed through the same
/// hashing FFI the resolver verifies with, so a passing resolve
/// proves the recompute-on-read rule end to end.
fn seed_store() -> #(v1.Cid, String) {
  let root = tmp_root()
  let blocks = root <> "/eyg/blocks"
  make_dir(blocks) |> should.be_ok()
  let bytes = dag_json.to_block(packet())
  let text = cid_of_bytes(dag_json.code(), bytes) |> should.be_ok()
  let cid = case v1.from_string(text) {
    Ok(#(cid, <<>>)) -> cid
    _ -> {
      io.println("malformed CID: " <> text)
      panic as "cidOfBytes returned a malformed CID"
    }
  }
  write_file_bytes(blocks <> "/" <> text, bytes) |> should.be_ok()
  #(cid, root)
}

@target(javascript)
pub fn resolves_seeded_content_reference_test() {
  let #(cid, root) = seed_store()
  let resolved = js_main.resolve_content_refs_with_root(consumer(cid), root)
  let resolved = resolved |> should.be_ok()
  let value = expression.execute(resolved, []) |> should.be_ok()
  let inspected = simple_debug.inspect(value)
  io.println("resolved value: " <> inspected)
  string.contains(inspected, "Oslo") |> should.be_true()
  string.contains(inspected, "Bergen") |> should.be_true()
}

@target(javascript)
pub fn missing_block_is_named_test() {
  let #(cid, _root) = seed_store()
  // A root with no store at all: the error names the CID and path.
  let result =
    js_main.resolve_content_refs_with_root(
      consumer(cid),
      tmp_root() <> "/empty",
    )
  case result {
    Error(reason) -> {
      string.contains(reason, "there is no block for #") |> should.be_true()
      string.contains(reason, "land it first") |> should.be_true()
    }
    Ok(_) -> panic as "expected a missing-block error"
  }
}

@target(javascript)
pub fn corrupt_block_is_refused_test() {
  let #(cid, root) = seed_store()
  let text = v1.to_string(cid)
  // Same name, wrong bytes: the hash check must refuse, not decode.
  let wrong = dag_json.to_block(ir.integer(42))
  write_file_bytes(root <> "/eyg/blocks/" <> text, wrong) |> should.be_ok()
  case js_main.resolve_content_refs_with_root(consumer(cid), root) {
    Error(reason) ->
      string.contains(reason, "does not hash to its name") |> should.be_true()
    Ok(_) -> panic as "expected a hash-mismatch error"
  }
}
