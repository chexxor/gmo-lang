//// `eyg rebuild <cid>`: the independent rebuilder - the first attestation
//// producer (P2).
////
//// The gap analysis's EYG-specific bonus: deterministic IR means the reader
//// can BE the rebuilder. "You are the issuer you trust" is the only trust
//// anchor a registry-free system can bootstrap: the verifier verifies,
//// locally, and records it. The record is the `repro/v1` attestation, and
//// the verification is byte-level - the artifact a CID addresses is the
//// module's IR block, so the rebuild decodes the block from the store and
//// re-emits it through the toolchain's canonical encoder
//// (`eyg/ir/dag_json`). The emitted bytes must hash back to the CID.
////
//// A match is the claim the attestation records: these bytes are what the
//// toolchain writes for this module. A mismatch refuses loudly: the stored
//// bytes are not the toolchain's - whether doctored in the store, or landed
//// from a publisher that did not build with this toolchain. The store's own
//// read-back catches the first case before the encoder ever runs (a block
//// that does not hash to its name is `Corrupt`, and the refusal names it);
//// the re-emission comparison catches the second, a block that is valid IR
//// but not canonically encoded - bytes the toolchain would never write.
////
//// The pins the predicate carries (response 9 item 3: otherwise
//// "bit-for-bit" proves nothing about behaviour) fill from the run's own
//// premises, each by the address the repo already gives the artifact it
//// names:
////
//// - **contract**: the resolved contract's CID. `Default` - no contract file
////   reachable - refuses the attestation: the checker's default table has no
////   address, and an attestation against an unnamed premise is the hole the
////   contract's address closes. The byte verdict still runs; only the
////   emission is refused, and the refusal names `--contract`.
//// - **host declaration**: exactly one `--certificate <file>` names it, by
////   the CID its bytes hash to - the same addressing the contract uses. With
////   no certificate, the declaration in force is the module's own: it travels
////   inside the module's bytes, so the subject CID IS its address. Two or
////   more certificates refuse - the pin is one CID.
//// - **analysis version and backend**: the toolchain-era constants
////   `eyg/compiler/version` carries - `version.version` and `version.target`.
////   A dedicated analysis version constant does not exist at runtime; when
////   analysis grows one, it fills this field (the trigger is named in
////   `notes/rebuild-design-decisions.md`).
////
//// Signing is NOT here. The shipped container carries subject, predicateType
//// and predicate, and no signature slot; the issuer keying, `issued` and the
//// signed record ride with P3's attestation layer (response 9 item 5 keeps
//// the publisher's signature separate from the attestation). The verify
//// contract's "before anything is signed" reads as "before anything is
//// produced": a refusal happens before the attestation exists.
////
//// The attestation lands where the caller asks: `--out <file>` writes its
//// canonical bytes, and the statement CID goes to stdout either way. Storing
//// attestations in a store namespace is P3's; P2 is the producer.
////
//// Known reach, shared with `eyg diff` and `eyg show`: a block whose bytes
//// hash to its CID but are not a valid IR document decodes through
//// `dag_json`'s decoder, which has the recorded malformed-input hang
//// (`notes/dag-json-recursive-decoder-hang.md`). Blocks landed by the
//// toolchain are canonical; an adversarial block is the escalated bug's
//// territory, not this command's.

import eyg/cli/internal/config
import eyg/cli/internal/contract
import eyg/compiler/version
import eyg/ir/dag_json
import eyg/ir/tree as ir
import filepath
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import loam/attestation
import loam/store
import loam/system
import multiformats/cid/v1

/// One `eyg rebuild` invocation: the CID whose block is rebuilt, and the
/// optional path the attestation's canonical bytes are written to.
pub type Request {
  Request(cid: String, out: Option(String))
}

pub fn execute(
  request: Request,
  config: config.Config,
) -> system.Effect(Result(Int, String)) {
  use cid <- system.then(target_cid(request.cid))
  use cid <- system.try(cid)
  let the_store = store.open(config.dirs)
  // The block, verified by the store's own read-back: a doctored block is
  // Corrupt here, and the rebuild refuses before anything is produced.
  use contents <- system.then(store.get(the_store, cid))
  use bytes <- system.then(found_or_refuse(contents, cid))
  use bytes <- system.try(bytes)
  // The block as a term.
  use tree <- system.then(decoded(bytes, cid))
  use tree <- system.try(tree)
  // Re-emit through the canonical encoder and compare addresses: the stored
  // bytes must be what the toolchain writes for this module.
  use reemission <- system.then(re_emitted(tree, cid))
  use Nil <- system.try(reemission)
  // The premises, each by the address the repo gives the artifact it names.
  use premises <- system.then(pins(cid, config, the_store))
  use #(contract_cid, host_cid) <- system.try(premises)
  // The attestation: the subject is the CID, the digest carries the algorithm
  // name, and the predicate pins the run's premises.
  use now <- system.then(system.now())
  let statement =
    attestation.repro_statement(
      cid,
      contract_cid,
      host_cid,
      version.version,
      version.target,
      // The container's field is documented in Unix seconds; the host clock
      // reports milliseconds.
      now / 1000,
    )
  use canonical <- system.try(attestation.canonical(statement))
  use statement_cid <- system.then(attestation.statement_cid(statement))
  use statement_cid <- system.try(statement_cid)
  use written_out <- system.then(write_out(request.out, canonical))
  use Nil <- system.try(written_out)
  use Nil <- system.then(system.stdout(v1.to_string(statement_cid)))
  system.Done(Ok(0))
}

/// The argument as a CID: the whole word, no leftover - an address is a whole
/// word, not a prefix.
fn target_cid(text: String) -> system.Effect(Result(v1.Cid, String)) {
  case v1.from_string(text) {
    Ok(#(cid, <<>>)) -> system.Done(Ok(cid))
    _ -> system.Done(Error("the argument '" <> text <> "' is not a CID"))
  }
}

/// What the store's read found: the bytes, or the named refusal. `Missing`
/// names the store; `Corrupt` already names the CID and the reason, and the
/// refusal passes through unchanged - a doctored block fails the rebuild
/// before anything is produced.
fn found_or_refuse(
  contents: store.Read,
  cid: v1.Cid,
) -> system.Effect(Result(BitArray, String)) {
  case contents {
    store.Found(bytes) -> system.Done(Ok(bytes))
    store.Missing ->
      system.Done(Error(
        "the block "
        <> v1.to_string(cid)
        <> " is not in the store; blocks land only with `eyg add`, and a rebuild verifies bytes the store carries",
      ))
    store.Corrupt(reason) ->
      system.Done(Error("the rebuild refuses: " <> reason))
  }
}

/// The bytes as a term. A block that is not a valid IR document cannot be
/// re-emitted, and the refusal names the CID.
fn decoded(
  bytes: BitArray,
  cid: v1.Cid,
) -> system.Effect(Result(ir.Node(Nil), String)) {
  case json.parse_bits(bytes, dag_json.decoder(Nil)) {
    Ok(tree) -> system.Done(Ok(tree))
    Error(_) ->
      system.Done(Error(
        "the block "
        <> v1.to_string(cid)
        <> " is not a valid IR document; the rebuild cannot re-emit it",
      ))
  }
}

/// Re-emit the term through the canonical encoder and compare addresses. The
/// emitted bytes are the toolchain's answer to "what are this module's
/// bytes"; a different answer is a refusal that names both addresses.
fn re_emitted(
  tree: ir.Node(Nil),
  cid: v1.Cid,
) -> system.Effect(Result(Nil, String)) {
  let bytes = dag_json.to_block(tree)
  use calculated <- system.then(store.cid_of_bytes(bytes))
  use calculated <- system.try(calculated)
  case v1.to_string(calculated) == v1.to_string(cid) {
    True -> system.Done(Ok(Nil))
    False ->
      system.Done(Error(
        "the rebuild does not reproduce the same bytes: re-emitting this block's IR yields a block whose address is "
        <> v1.to_string(calculated)
        <> ", not "
        <> v1.to_string(cid)
        <> " - the stored bytes are not what the toolchain writes for this module",
      ))
  }
}

/// The premises the predicate pins: the contract's address, and the host
/// declaration's. Both refusals name what is missing; neither runs after a
/// byte mismatch (the caller has already refused by then).
fn pins(
  cid: v1.Cid,
  config: config.Config,
  the_store: store.Store,
) -> system.Effect(Result(#(v1.Cid, v1.Cid), String)) {
  use cwd <- system.then(system.cwd())
  use cwd <- system.try(cwd)
  use resolution <- system.then(contract.resolve(
    cwd,
    config.opt_in.contract,
    the_store,
  ))
  use resolution <- system.try(resolution)
  case resolution {
    contract.Resolution(_, contract_cid) -> host_pin(cid, config, contract_cid)
    contract.Default ->
      system.Done(Error(
        "the rebuild matches, but no attestation is produced: no contract is reachable - the attestation pins premises by address, and the checker's default table has no address; name one with --contract <file|cid>",
      ))
  }
}

/// The host declaration's address: the module's own when no certificate is
/// named (the declaration travels inside the module's bytes, so the subject
/// CID is its address), the certificate file's bytes' CID when exactly one is
/// named, and a refusal when more than one is - the pin is one CID.
fn host_pin(
  cid: v1.Cid,
  config: config.Config,
  contract_cid: v1.Cid,
) -> system.Effect(Result(#(v1.Cid, v1.Cid), String)) {
  case config.opt_in.certificates {
    [] -> system.Done(Ok(#(contract_cid, cid)))
    [certificate] -> {
      use host_cid <- system.then(contract.cid_of_file(certificate))
      case host_cid {
        Ok(address) -> system.Done(Ok(#(contract_cid, address)))
        Error(_) ->
          system.Done(Error(
            "the host declaration could not be read for its address: "
            <> certificate,
          ))
      }
    }
    [_many, ..] ->
      system.Done(Error(
        "the run named "
        <> int.to_string(list.length(config.opt_in.certificates))
        <> " host declarations; the attestation pins one host declaration - name exactly one --certificate <file>",
      ))
  }
}

/// The attestation's bytes at `--out`, when the caller asked for one. The
/// write happens before the CID is printed: a refusal is a refusal, and a CID
/// on stdout without its bytes nowhere to live is a record nobody holds.
fn write_out(
  out: Option(String),
  bytes: BitArray,
) -> system.Effect(Result(Nil, String)) {
  case out {
    None -> system.Done(Ok(Nil))
    Some(path) -> {
      use out_dir <- system.then(create_parent(path))
      use Nil <- system.try(out_dir)
      use written <- system.then(system.write_file_bits(path, bytes))
      use Nil <- system.try(result.replace_error(
        written,
        "the attestation could not be written",
      ))
      system.Done(Ok(Nil))
    }
  }
}

fn create_parent(path: String) -> system.Effect(Result(Nil, String)) {
  let dir = filepath.directory_name(path)
  case dir {
    "" -> system.Done(Ok(Nil))
    _ -> {
      use created <- system.then(system.create_directory(dir))
      case created {
        Ok(_) -> system.Done(Ok(Nil))
        Error(_) ->
          system.Done(Error(
            "the output directory could not be created: " <> dir,
          ))
      }
    }
  }
}
