//// The contract's address (research response 10, Change 2): a contract is
//// named by the CID its bytes hash to, `--contract` takes a file path or a
//// CID, and a CID the store does not carry is a refusal - never a silent
//// fall-through to a different premise. The store side is tested over
//// sandbox files; the file ladder over real fixture files, because the
//// contract is read through the host's own filesystem - it is the host's
//// declaration, not the program's to touch.

import eyg/cli/internal/contract
import eyg/ir/cid
import gleam/bit_array
import gleam/crypto
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import gleeunit/should
import loam/sandbox
import loam/store
import loam/system
import midas/continuation
import multiformats/cid/v1
import simplifile

fn test_store() -> store.Store {
  store.Store("/home/test/eyg/blocks")
}

/// A minimal contract: one builtin, `equal`, over the integer type.
const contract_json: String =
  "{\"builtins\": [{\"name\": \"equal\", \"arity\": 2, \"total\": true, \"kind\": \"pure\", \"callbacks\": [], \"type\": {\"t\": \"integer\"}}]}"

/// The shipped contract with `list_fold` narrowed - a real fixture file.
const fixture_contract = "test/fixtures/ffi/reentrant_contract.json"

fn contract_bytes() -> BitArray {
  bit_array.from_string(contract_json)
}

fn cid_of(bytes: BitArray) -> v1.Cid {
  cid.from_block(bytes, fn(b) {
    continuation.return(crypto.hash(crypto.Sha256, b))
  })(fn(x) { x })
}

fn run_resolve(
  override: Option(String),
  files: List(#(String, BitArray)),
) -> Result(contract.Resolution, String) {
  let sandbox =
    list.fold(files, sandbox.sandbox(), fn(sandbox, file) {
      sandbox |> sandbox.with_file_bits(file.0, file.1)
    })
  let workflow = {
    use resolved <- system.then(contract.resolve(
      "/home/test",
      override,
      test_store(),
    ))
    system.Done(resolved)
  }
  let assert #(sandbox.Returned(resolved), _) = workflow |> sandbox.run(sandbox)
  resolved
}

pub fn a_cid_override_resolves_from_the_store_test() {
  let bytes = contract_bytes()
  let address = cid_of(bytes)
  let resolved =
    run_resolve(Some(v1.to_string(address)), [
      #(store.path_for(test_store(), address), bytes),
    ])
  let assert Ok(contract.Resolution(contract: found, cid: named)) = resolved
  should.equal(v1.to_string(named), v1.to_string(address))
  // The CID form's path IS its address.
  should.equal(found.path, v1.to_string(address))
  let assert [first, ..] = found.entries
  should.equal(first.name, "equal")
}

pub fn a_cid_the_store_does_not_carry_is_a_named_refusal_test() {
  // A valid CID with nothing behind it. The refusal names the address and
  // points at the form that works today - it never falls through to another
  // premise, which is the hole the contract's address closes.
  let absent = cid_of(bit_array.from_string("a contract nobody landed"))
  let resolved = run_resolve(Some(v1.to_string(absent)), [])
  let assert Error(reason) = resolved
  should.be_true(string.contains(reason, v1.to_string(absent)))
  should.be_true(string.contains(reason, "not in the store"))
  // The guidance must name a form that works: `eyg fetch` prints a block
  // but does not land it - `eyg add` is the only `store.put` caller - so
  // the refusal points at `--contract <path>`, not at fetch.
  should.be_true(string.contains(reason, "--contract <path>"))
  should.be_false(string.contains(reason, "eyg fetch"))
}

pub fn a_corrupt_store_block_is_a_refusal_test() {
  // The block under the CID carries different bytes: the store's read-back
  // rule refuses it before the contract decoder ever sees it.
  let address = cid_of(contract_bytes())
  let resolved =
    run_resolve(Some(v1.to_string(address)), [
      #(
        store.path_for(test_store(), address),
        bit_array.from_string("wrong bytes"),
      ),
    ])
  let assert Error(reason) = resolved
  should.be_true(string.contains(reason, "corrupt"))
}

pub fn a_store_block_that_is_not_a_contract_is_a_refusal_test() {
  // Bytes the store is happy with (they hash to their name) but that are
  // not a contract: the decoder's refusal, named with the address.
  let bytes = bit_array.from_string("{\"not\": \"a contract\"}")
  let address = cid_of(bytes)
  let resolved =
    run_resolve(Some(v1.to_string(address)), [
      #(store.path_for(test_store(), address), bytes),
    ])
  let assert Error(reason) = resolved
  should.be_true(string.contains(reason, v1.to_string(address)))
  should.be_true(string.contains(reason, "not shaped like spec/builtins.json"))
}

pub fn a_path_override_resolves_and_carries_its_address_test() {
  // The file ladder: a path that reads and decodes wins, and its address is
  // the CID its bytes hash to - the same addressing as the store's blocks.
  let resolved = run_resolve(Some(fixture_contract), [])
  let assert Ok(contract.Resolution(contract: found, cid: named)) = resolved
  should.equal(found.path, fixture_contract)
  let workflow = {
    use calculated <- system.then(contract.cid_of_file(fixture_contract))
    system.Done(calculated)
  }
  let assert #(sandbox.Returned(Ok(file_cid)), _) =
    workflow |> sandbox.run(sandbox.sandbox())
  should.equal(v1.to_string(named), v1.to_string(file_cid))
  let assert [first, ..] = found.entries
  should.equal(first.name, "list_fold")
}

pub fn nothing_reachable_is_the_default_table_test() {
  // No override, no fixture, no repository contract in the sandbox: the
  // checker's default table carries the names, and the report will say so.
  should.equal(run_resolve(None, []), Ok(contract.Default))
}

pub fn the_address_of_a_file_is_the_cid_its_bytes_hash_to_test() {
  let workflow = {
    use calculated <- system.then(contract.cid_of_file(fixture_contract))
    system.Done(calculated)
  }
  let assert #(sandbox.Returned(Ok(cid)), _) =
    workflow |> sandbox.run(sandbox.sandbox())
  // The address is over the file's raw bytes.
  let assert Ok(raw) = loam_test_read(fixture_contract)
  should.equal(v1.to_string(cid), v1.to_string(cid_of(raw)))
}

/// The fixture's bytes, read the way the host reads them.
fn loam_test_read(path: String) -> Result(BitArray, String) {
  case simplifile.read_bits(from: path) {
    Ok(bytes) -> Ok(bytes)
    Error(_) -> Error("the fixture could not be read")
  }
}
