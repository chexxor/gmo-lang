import eyg/cli/internal/bundle
import eyg/cli/internal/client
import eyg/cli/internal/config
import eyg/hub/cache
import eyg/hub/schema
import eyg/ir/attachment
import eyg/ir/car
import eyg/ir/cid
import eyg/ir/dag_json
import eyg/ir/tree as ir
import gleam/bit_array
import gleam/crypto
import gleam/http
import gleam/http/response
import gleam/int
import gleam/json
import gleam/option.{None}
import loam/execute
import loam/os
import loam/sandbox
import midas/continuation
import multiformats/cid/v1
import ogre/origin

const eyg_origin = origin.Origin(http.Https, "eyg.run", None)

const eyg_client: client.Client = client.Client(origin: eyg_origin, mirrors: [])

pub const config: config.Config =
  config.Config(
    client: eyg_client,
    dirs: os.Directories(config_dir: "", cache_dir: "", data_dir: ""),
    styled: False,
    opt_in: config.off,
  )

pub fn state() {
  execute.State(
    eyg_origin,
    cache.empty(),
    store: None,
    records: None,
    offline: False,
    lock: None,
  )
}

pub fn vacant_cid_response() {
  response.new(200)
  |> response.set_body(
    schema.share_response_encode(dag_json.vacant_cid)
    |> json.to_string
    |> bit_array.from_string,
  )
}

pub fn share_server(sandbox: sandbox.Sandbox(_)) {
  sandbox.with_network(
    sandbox,
    fn(request, acc) {
      let assert Ok(archive) = car.decode(request.body)
      let assert [root] = archive.header.roots
      let response =
        response.new(200)
        |> response.set_body(
          schema.share_response_encode(root)
          |> json.to_string
          |> bit_array.from_string,
        )
      #(Ok(response), [request, ..acc])
    },
    [],
  )
}

fn code(i) {
  let source = ir.integer(i)
  // |> ir.map_annotation(fn(_) { [] })
  #(cid_from_tree(source), source)
}

pub fn random_code() {
  code(int.random(1_000_000))
}

fn hash_sha256(bytes) {
  continuation.return(crypto.hash(crypto.Sha256, bytes))
}

pub fn cid_from_tree(source: ir.Node(_)) -> v1.Cid {
  cid.from_tree(source, hash_sha256)(fn(x) { x })
}

/// The descriptor CID for a release, hashed under the release codec.
/// Tests build bundles with this so the manifest's `release` field and
/// the descriptor block always agree.
pub fn release_for(roots: List(v1.Cid)) -> bundle.Release {
  release_with(roots, [])
}

pub fn release_with(
  roots: List(v1.Cid),
  attachments: List(bundle.Attachment),
) -> bundle.Release {
  let bytes = bundle.descriptor_bytes("", "", 0, roots, attachments)
  let release_cid =
    cid.from_block_with(attachment.release_code, bytes, hash_sha256)(fn(x) { x })
  bundle.Release(name: "", version: "", seq: 0, cid: release_cid, bytes:)
}

/// The CID of bytes hashed under an attachment codec code (e.g.
/// `attachment.source_code`), so tests can name attachment blocks.
pub fn attachment_cid(code: Int, bytes: BitArray) -> v1.Cid {
  cid.from_block_with(code, bytes, hash_sha256)(fn(x) { x })
}
