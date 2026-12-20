//// The record tier's key naming: one derivation, two users.
////
//// `eyg cultivar` names the key a record signs with, and `eyg trust` names
//// the key a name's records must be signed by; both must arrive at the same
//// id for the same key, or a pin never matches a record. The derivation
//// lives here so the two commands cannot drift.

import gleam/bit_array
import gleam/crypto
import kryptos/eddsa

/// The key id the record tier names a signing key with: the hex SHA-256 of
/// the ed25519 public key bytes. spec/ns_format.md does not freeze the keyid
/// encoding; what it needs is that the id names the same key wherever it
/// appears - the record's `keys.active`, the anchor's pointer, the trust
/// pin - and a hash of the key does that without a registry.
pub fn of_public_key(public_key: eddsa.PublicKey) -> String {
  crypto.hash(crypto.Sha256, eddsa.public_key_to_bytes(public_key))
  |> bit_array.base16_encode
}
