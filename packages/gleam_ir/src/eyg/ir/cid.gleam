import dag_json
import eyg/ir/dag_json as djson
import eyg/ir/tree as ir
import midas/continuation.{type Continuation as K}
import multiformats/cid/v1
import multiformats/hashes

pub fn from_tree(
  source: ir.Node(a),
  hash_sha256: fn(BitArray) -> K(t, BitArray),
) -> K(t, v1.Cid) {
  let bytes = djson.to_block(source)
  from_block(bytes, hash_sha256)
}

pub fn from_block(
  bytes: BitArray,
  hash_sha256: fn(BitArray) -> K(t, BitArray),
) -> K(t, v1.Cid) {
  from_block_with(dag_json.code(), bytes, hash_sha256)
}

/// The same hash, under a caller-named codec. A module block is always
/// `dag_json`, but an attachment block (§6.1) is named under one of the
/// private-use codes in `eyg/ir/attachment`: the bytes are hashed exactly
/// as they are, and only the codec differs. Hashing under the wrong code
/// names different bytes, so a caller must pass the code the tag claims.
pub fn from_block_with(
  code: Int,
  bytes: BitArray,
  hash_sha256: fn(BitArray) -> K(t, BitArray),
) -> K(t, v1.Cid) {
  use digest <- continuation.then(hash_sha256(bytes))
  let multihash = hashes.Multihash(hashes.Sha256, digest)
  continuation.return(v1.Cid(code, multihash))
}
