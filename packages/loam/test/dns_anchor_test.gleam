//// DNS anchor version A (M2 chunk e1): the DoH track over a mocked
//// network - the TXT answer, the mirrors for the record bytes, and the
//// taxonomy's classes at each step. One test per class the module maps,
//// plus the chunk join and the aliasing defence through the shared
//// ladder.

import gleam/bit_array
import gleam/dict
import gleam/http/request
import gleam/http/response
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{None}
import gleam/string
import gleeunit/should
import kryptos/eddsa
import loam/anchor
import loam/dns_anchor
import loam/ns
import loam/ns_errors
import loam/ns_record
import loam/sandbox
import loam/system
import midas/effect
import multiformats/cid/v1
import multiformats/hashes
import ogre/origin

fn cid(n: Int) -> v1.Cid {
  v1.Cid(
    content_type: 113,
    content: hashes.Multihash(algorithm: hashes.Sha256, digest: <<n:8>>),
  )
}

fn record(seq: Int) -> ns.Record {
  ns.Record(
    spec: ns.spec,
    name: "math",
    seq: seq,
    prev: None,
    issued: 1000,
    expires: None,
    releases: dict.from_list([
      #("1.0.0", ns.ReleaseEntry(cid: cid(1), accepts: [])),
      #("2.0.0", ns.ReleaseEntry(cid: cid(2), accepts: [])),
    ]),
    latest: "2.0.0",
    keys: ns.Keys(active: "key-a", threshold: 1, next: None),
    gateways: [],
    domain: None,
  )
}

fn run_cid(record: ns.Record) -> v1.Cid {
  let workflow = {
    use calculated <- system.then(ns_record.record_cid(record))
    system.Done(calculated)
  }
  let assert #(sandbox.Returned(Ok(calculated)), _) =
    sandbox.run(workflow, sandbox.sandbox())
  calculated
}

/// The route table: host + path -> (status, body). An unmapped path is a
/// 404 - the Absent class.
fn responder(routes: List(#(String, #(Int, BitArray)))) {
  fn(req: request.Request(BitArray), _) {
    case list.key_find(routes, req.host <> req.path) {
      Ok(#(status, body)) -> #(
        Ok(response.Response(status: status, headers: [], body: body)),
        Nil,
      )
      Error(Nil) -> #(
        Ok(response.Response(status: 404, headers: [], body: <<>>)),
        Nil,
      )
    }
  }
}

fn refusing_network(_req: request.Request(BitArray), state: Nil) {
  #(Error(effect.NetworkError("the resolver is down")), state)
}

fn doh_host() {
  origin.https("doh.example")
}

fn mirror_host() {
  origin.https("mirror.example")
}

/// The TXT RDATA a zone publishes for a pointer: the pointer JSON quoted,
/// its own quotes and backslashes escaped the way TXT RDATA escapes them.
fn txt_value(pointer_json: String) -> String {
  let escaped = string.replace(in: pointer_json, each: "\\", with: "\\\\")
  let escaped = string.replace(in: escaped, each: "\"", with: "\\\"")
  "\"" <> escaped <> "\""
}

/// The DoH JSON body: a NOERROR answer carrying one TXT record.
fn doh_body(txt: String) -> BitArray {
  bit_array.from_string(
    json_string_(
      json_object([
        #("Status", json_int(0)),
        #(
          "Answer",
          json_array([
            json_object([
              #("name", json_string("_eyg.math.")),
              #("type", json_int(16)),
              #("TTL", json_int(300)),
              #("data", json_string(txt)),
            ]),
          ]),
        ),
      ]),
    ),
  )
}

// The json module's builders, aliased so the body above reads flat.
fn json_string(text: String) -> json.Json {
  json.string(text)
}

fn json_int(number: Int) -> json.Json {
  json.int(number)
}

fn json_object(entries: List(#(String, json.Json))) -> json.Json {
  json.object(entries)
}

fn json_array(entries: List(json.Json)) -> json.Json {
  json.array(from: entries, of: fn(entry) { entry })
}

fn json_string_(json_doc: json.Json) -> String {
  json.to_string(json_doc)
}

fn run_resolve(
  name: String,
  keys: List(#(String, eddsa.PublicKey)),
  routes: List(#(String, #(Int, BitArray))),
) -> Result(anchor.Resolved, ns_errors.Class) {
  run_resolve_with_mirrors(name, keys, routes, [mirror_host()])
}

fn run_resolve_with_mirrors(
  name: String,
  keys: List(#(String, eddsa.PublicKey)),
  routes: List(#(String, #(Int, BitArray))),
  mirrors: List(origin.Origin),
) -> Result(anchor.Resolved, ns_errors.Class) {
  let workflow = {
    use resolved <- system.then(dns_anchor.resolve(
      doh_host(),
      name,
      keys,
      mirrors,
    ))
    system.Done(resolved)
  }
  let assert #(sandbox.Returned(resolved), _) =
    sandbox.run(
      workflow,
      sandbox.with_network(sandbox.sandbox(), responder(routes), Nil),
    )
  resolved
}

fn run_resolve_on_a_dead_resolver(
  name: String,
) -> Result(anchor.Resolved, ns_errors.Class) {
  let workflow = {
    use resolved <- system.then(dns_anchor.resolve(doh_host(), name, [], []))
    system.Done(resolved)
  }
  let assert #(sandbox.Returned(resolved), _) =
    sandbox.run(
      workflow,
      sandbox.with_network(sandbox.sandbox(), refusing_network, Nil),
    )
  resolved
}

pub fn the_query_names_the_underscore_label_test() {
  should.equal(dns_anchor.query_name("math"), "_eyg.math")
  should.equal(
    dns_anchor.query_path("math"),
    "/dns-query?name=_eyg.math&type=TXT",
  )
}

pub fn a_txt_answer_resolves_test() {
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let signed = record(1)
  let assert Ok(signature) = ns_record.sign(signed, private_key)
  let assert Ok(envelope) = ns_record.envelope(signed, [signature])
  let record_cid = run_cid(signed)
  let pointer = anchor.Pointer(rec: record_cid, key: "key-a")
  let routes = [
    #(
      doh_host().host <> dns_anchor.query_path("math"),
      #(200, doh_body(txt_value(anchor.pointer_to_json(pointer)))),
    ),
    #(mirror_host().host <> anchor.record_path(record_cid), #(200, envelope)),
  ]
  let resolved = run_resolve("math", [#("key-a", public_key)], routes)
  let assert Ok(result) = resolved
  should.equal(result.record, signed)
  should.equal(result.cid, record_cid)
  should.equal(result.envelope, envelope)
}

pub fn nxdomain_is_absent_test() {
  // Status 3: the name has no TXT record - the taxonomy's Absent.
  let body =
    bit_array.from_string(json_string_(json_object([#("Status", json_int(3))])))
  let routes = [
    #(doh_host().host <> dns_anchor.query_path("math"), #(200, body)),
  ]
  should.equal(run_resolve("math", [], routes), Error(ns_errors.Absent))
}

pub fn noerror_without_a_txt_answer_is_absent_test() {
  // NOERROR with no answer at all, and NOERROR with an empty answer list:
  // both are NODATA - the name exists, the TXT record does not.
  let no_answer =
    bit_array.from_string(json_string_(json_object([#("Status", json_int(0))])))
  let empty_answer =
    bit_array.from_string(
      json_string_(
        json_object([
          #("Status", json_int(0)),
          #("Answer", json_array([])),
        ]),
      ),
    )
  let routes = [
    #(doh_host().host <> dns_anchor.query_path("math"), #(200, no_answer)),
  ]
  should.equal(run_resolve("math", [], routes), Error(ns_errors.Absent))
  let routes = [
    #(doh_host().host <> dns_anchor.query_path("math"), #(200, empty_answer)),
  ]
  should.equal(run_resolve("math", [], routes), Error(ns_errors.Absent))
}

pub fn a_servfail_status_is_transient_test() {
  // The resolver answered, but it could not complete the query: a transport
  // fact, never a name fact.
  let body =
    bit_array.from_string(json_string_(json_object([#("Status", json_int(2))])))
  let routes = [
    #(doh_host().host <> dns_anchor.query_path("math"), #(200, body)),
  ]
  should.equal(run_resolve("math", [], routes), Error(ns_errors.Transient))
}

pub fn a_dead_resolver_is_transient_test() {
  should.equal(
    run_resolve_on_a_dead_resolver("math"),
    Error(ns_errors.Transient),
  )
}

pub fn an_http_error_status_is_transient_test() {
  let routes = [
    #(doh_host().host <> dns_anchor.query_path("math"), #(500, <<>>)),
  ]
  should.equal(run_resolve("math", [], routes), Error(ns_errors.Transient))
}

pub fn txt_that_is_not_a_pointer_is_corrupt_test() {
  // The zone published a TXT record; it is just not the pointer format.
  // Corrupt falls through to the next mirror - here the last one.
  let routes = [
    #(
      doh_host().host <> dns_anchor.query_path("math"),
      #(200, doh_body("\"not a pointer\"")),
    ),
  ]
  should.equal(run_resolve("math", [], routes), Error(ns_errors.Corrupt))
}

pub fn txt_chunks_join_before_parsing_test() {
  // A TXT answer split into two quoted chunks: the pointer is joined and
  // unescaped before the shared parser sees it, so the resolution does not
  // notice the split.
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let signed = record(1)
  let assert Ok(signature) = ns_record.sign(signed, private_key)
  let assert Ok(envelope) = ns_record.envelope(signed, [signature])
  let record_cid = run_cid(signed)
  let pointer = anchor.Pointer(rec: record_cid, key: "key-a")
  let pointer_json = anchor.pointer_to_json(pointer)
  let assert Ok(cut) = int.divide(string.length(pointer_json), 2)
  let first_half = string.slice(from: pointer_json, at_index: 0, length: cut)
  let second_half =
    string.slice(
      from: pointer_json,
      at_index: cut,
      length: string.length(pointer_json) - cut,
    )
  let txt = txt_value(first_half) <> " " <> txt_value(second_half)
  let routes = [
    #(doh_host().host <> dns_anchor.query_path("math"), #(200, doh_body(txt))),
    #(mirror_host().host <> anchor.record_path(record_cid), #(200, envelope)),
  ]
  let resolved = run_resolve("math", [#("key-a", public_key)], routes)
  let assert Ok(result) = resolved
  should.equal(result.record, signed)
}

pub fn a_pointer_the_mirrors_cannot_serve_is_absent_test() {
  // The DNS track serves the pointer only: with no mirror, the bytes the
  // pointer names are nowhere - the Absent class, not a Corrupt one.
  let #(private_key, _public) = eddsa.generate_key_pair(eddsa.Ed25519)
  let signed = record(1)
  let assert Ok(_signature) = ns_record.sign(signed, private_key)
  let record_cid = run_cid(signed)
  let pointer = anchor.Pointer(rec: record_cid, key: "key-a")
  let routes = [
    #(
      doh_host().host <> dns_anchor.query_path("math"),
      #(200, doh_body(txt_value(anchor.pointer_to_json(pointer)))),
    ),
  ]
  let resolved = run_resolve_with_mirrors("math", [], routes, [])
  should.equal(resolved, Error(ns_errors.Absent))
}

pub fn a_record_for_another_name_is_unauthorized_test() {
  // The aliasing defence runs through the DNS track's shared ladder: the
  // bytes are sound, they answer a different question.
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let signed = ns.Record(..record(1), name: "other")
  let assert Ok(signature) = ns_record.sign(signed, private_key)
  let assert Ok(envelope) = ns_record.envelope(signed, [signature])
  let record_cid = run_cid(signed)
  let pointer = anchor.Pointer(rec: record_cid, key: "key-a")
  let routes = [
    #(
      doh_host().host <> dns_anchor.query_path("math"),
      #(200, doh_body(txt_value(anchor.pointer_to_json(pointer)))),
    ),
    #(mirror_host().host <> anchor.record_path(record_cid), #(200, envelope)),
  ]
  let resolved = run_resolve("math", [#("key-a", public_key)], routes)
  should.equal(resolved, Error(ns_errors.Unauthorized))
}

// -- T17: multiplicity ------------------------------------------------------
//
// EVERY TXT entry is read, never the first alone. Entries that parse to the
// same binding collapse (answer order cannot change the answer); two
// DISTINCT bindings claiming the name refuse and show both. The
// rough-cases layer's other rules ride the same answer: CNAMEs refused,
// foreign-named answers refused, names normalised and gated to DNS hostnames
// (the v1 A-label shape), TTLs clamped, DNSSEC reporting carried never gated.

fn txt_entry(name: String, data: String) -> #(String, Int, Int, String) {
  #(name, 16, 300, data)
}

fn cname_entry(name: String, data: String) -> #(String, Int, Int, String) {
  #(name, 5, 300, data)
}

/// A NOERROR body with one answer per entry, and optionally the resolver's
/// DNSSEC signal in the optional `ad` field.
fn doh_body_entries(
  entries: List(#(String, Int, Int, String)),
  dnssec: Bool,
) -> BitArray {
  let answer =
    list.map(entries, fn(entry) {
      let #(name, rtype, ttl, data) = entry
      json_object([
        #("name", json_string(name)),
        #("type", json_int(rtype)),
        #("TTL", json_int(ttl)),
        #("data", json_string(data)),
      ])
    })
  let fields = [
    #("Status", json_int(0)),
    #("Answer", json_array(answer)),
  ]
  let fields = case dnssec {
    True -> [#("ad", json_bool(True)), ..fields]
    False -> fields
  }
  bit_array.from_string(json_string_(json_object(fields)))
}

fn json_bool(value: Bool) -> json.Json {
  json.bool(value)
}

fn run_fetch_pointer(
  name: String,
  routes: List(#(String, #(Int, BitArray))),
) -> Result(dns_anchor.ZoneVerdict, ns_errors.Class) {
  let workflow = {
    use verdict <- system.then(dns_anchor.fetch_pointer(doh_host(), name))
    system.Done(verdict)
  }
  let assert #(sandbox.Returned(verdict), _) =
    sandbox.run(
      workflow,
      sandbox.with_network(sandbox.sandbox(), responder(routes), Nil),
    )
  verdict
}

fn cp(value: Int) {
  let assert Ok(cp) = string.utf_codepoint(value)
  cp
}

pub fn two_txt_entries_with_the_same_binding_collapse_test() {
  // The same binding spelled twice is one binding: a duplicate is not a
  // conflict, and the answer does not depend on answer order.
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let signed = record(1)
  let assert Ok(signature) = ns_record.sign(signed, private_key)
  let assert Ok(envelope) = ns_record.envelope(signed, [signature])
  let record_cid = run_cid(signed)
  let pointer = anchor.Pointer(rec: record_cid, key: "key-a")
  let same = txt_value(anchor.pointer_to_json(pointer))
  let routes = [
    #(
      doh_host().host <> dns_anchor.query_path("math"),
      #(
        200,
        doh_body_entries(
          [txt_entry("_eyg.math.", same), txt_entry("_eyg.math.", same)],
          False,
        ),
      ),
    ),
    #(mirror_host().host <> anchor.record_path(record_cid), #(200, envelope)),
  ]
  let resolved = run_resolve("math", [#("key-a", public_key)], routes)
  let assert Ok(result) = resolved
  should.equal(result.record, signed)
}

pub fn two_txt_entries_naming_different_bindings_refuse_and_show_both_test() {
  // AT Protocol's live rule: multiple valid records with different values
  // refuse resolution. The class is Unauthorized - an authority failure, so
  // the ladder never falls through - and the verdict shows every distinct
  // binding, in first-seen order.
  let pointer_a = anchor.Pointer(rec: cid(1), key: "key-a")
  let pointer_b = anchor.Pointer(rec: cid(2), key: "key-a")
  let routes = [
    #(
      doh_host().host <> dns_anchor.query_path("math"),
      #(
        200,
        doh_body_entries(
          [
            txt_entry(
              "_eyg.math.",
              txt_value(anchor.pointer_to_json(pointer_a)),
            ),
            txt_entry(
              "_eyg.math.",
              txt_value(anchor.pointer_to_json(pointer_b)),
            ),
          ],
          False,
        ),
      ),
    ),
  ]
  should.equal(run_resolve("math", [], routes), Error(ns_errors.Unauthorized))
  let assert Ok(dns_anchor.Conflict(bindings, _)) =
    run_fetch_pointer("math", routes)
  should.equal(bindings, [pointer_a, pointer_b])
}

pub fn a_cname_answer_is_refused_test() {
  // RFC 1034 3.6.2: a CNAME moves authority to a domain the reader never
  // checked; v1 refuses it, even beside a TXT entry that would parse.
  let routes = [
    #(
      doh_host().host <> dns_anchor.query_path("math"),
      #(
        200,
        doh_body_entries(
          [
            cname_entry("_eyg.math.", "target.example."),
            txt_entry("_eyg.math.", "\"not-a-pointer\""),
          ],
          False,
        ),
      ),
    ),
  ]
  should.equal(run_fetch_pointer("math", routes), Error(ns_errors.Corrupt))
}

pub fn an_answer_for_another_name_is_refused_test() {
  // An answer whose owner name is not the queried name answers a different
  // question - refused. Corrupt: no authority decision was made, so the
  // ladder may fall through.
  let routes = [
    #(
      doh_host().host <> dns_anchor.query_path("math"),
      #(
        200,
        doh_body_entries([txt_entry("_eyg.other.", "\"not-a-pointer\"")], False),
      ),
    ),
  ]
  should.equal(run_fetch_pointer("math", routes), Error(ns_errors.Corrupt))
}

pub fn an_unparseable_entry_beside_a_pointer_is_skipped_test() {
  // A TXT record claiming no binding (garbage) cannot be the aliasing
  // vector the name checks stop: garbage names nothing, so it is skipped,
  // not fatal. (Zero parseable entries is Corrupt - the single-entry case
  // already covers that.)
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let signed = record(1)
  let assert Ok(signature) = ns_record.sign(signed, private_key)
  let assert Ok(envelope) = ns_record.envelope(signed, [signature])
  let record_cid = run_cid(signed)
  let pointer = anchor.Pointer(rec: record_cid, key: "key-a")
  let routes = [
    #(
      doh_host().host <> dns_anchor.query_path("math"),
      #(
        200,
        doh_body_entries(
          [
            txt_entry("_eyg.math.", "\"not-a-pointer-garbage\""),
            txt_entry("_eyg.math.", txt_value(anchor.pointer_to_json(pointer))),
          ],
          False,
        ),
      ),
    ),
    #(mirror_host().host <> anchor.record_path(record_cid), #(200, envelope)),
  ]
  let resolved = run_resolve("math", [#("key-a", public_key)], routes)
  let assert Ok(result) = resolved
  should.equal(result.record, signed)
}

pub fn ttls_are_clamped_to_the_roadmap_window_test() {
  // Respect the TTL, but a 10-minute key rotation must not take a week to
  // become visible, and a 1-hour TTL must not be trusted as fresh.
  should.equal(dns_anchor.clamp_ttl(0), 300)
  should.equal(dns_anchor.clamp_ttl(60), 300)
  should.equal(dns_anchor.clamp_ttl(600), 600)
  should.equal(dns_anchor.clamp_ttl(3600), 3600)
  should.equal(dns_anchor.clamp_ttl(99_999), 3600)
}

pub fn a_non_ascii_anchor_name_is_refused_test() {
  // The Cyrillic homograph of "math" (U+0430 in place of the first "a"):
  // outside the v1 ASCII gate, so the track refuses before querying - no
  // punycode conversion exists in v1. The refusal happens before any query:
  // with no routes mapped, a queried name would come back Transient.
  let homograph =
    string.from_utf_codepoints([cp(109), cp(1072), cp(116), cp(104)])
  should.equal(dns_anchor.checked_name(homograph), Error(ns_errors.Corrupt))
  should.equal(run_fetch_pointer(homograph, []), Error(ns_errors.Corrupt))
  // The ASCII shape passes and normalises; an empty name is a bad input.
  should.equal(dns_anchor.checked_name("MATH."), Ok("math"))
  should.equal(dns_anchor.checked_name(""), Error(ns_errors.Unauthorized))
}

pub fn dnssec_reporting_is_carried_never_gated_test() {
  // The resolver's DNSSEC signal rides in the verdict; resolution 2 does
  // not demand it, so a signed answer still resolves.
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let signed = record(1)
  let assert Ok(signature) = ns_record.sign(signed, private_key)
  let assert Ok(envelope) = ns_record.envelope(signed, [signature])
  let record_cid = run_cid(signed)
  let pointer = anchor.Pointer(rec: record_cid, key: "key-a")
  let routes = [
    #(
      doh_host().host <> dns_anchor.query_path("math"),
      #(
        200,
        doh_body_entries(
          [
            txt_entry("_eyg.math.", txt_value(anchor.pointer_to_json(pointer))),
          ],
          True,
        ),
      ),
    ),
    #(mirror_host().host <> anchor.record_path(record_cid), #(200, envelope)),
  ]
  let assert Ok(dns_anchor.ZoneVerdict(_, True)) =
    run_fetch_pointer("math", routes)
  let resolved = run_resolve("math", [#("key-a", public_key)], routes)
  let assert Ok(result) = resolved
  should.equal(result.record, signed)
}

pub fn the_anchor_name_is_normalised_test() {
  // Lowercase and one trailing dot are stripped before the query and before
  // an answer's name is compared, so "MATH" and an answer for "_eyg.MATH."
  // resolve the same anchor.
  should.equal(dns_anchor.query_name("MATH."), "_eyg.math")
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let signed = record(1)
  let assert Ok(signature) = ns_record.sign(signed, private_key)
  let assert Ok(envelope) = ns_record.envelope(signed, [signature])
  let record_cid = run_cid(signed)
  let pointer = anchor.Pointer(rec: record_cid, key: "key-a")
  let routes = [
    #(
      doh_host().host <> dns_anchor.query_path("MATH"),
      #(
        200,
        doh_body_entries(
          [
            txt_entry("_eyg.MATH.", txt_value(anchor.pointer_to_json(pointer))),
          ],
          False,
        ),
      ),
    ),
    #(mirror_host().host <> anchor.record_path(record_cid), #(200, envelope)),
  ]
  let resolved = run_resolve("MATH", [#("key-a", public_key)], routes)
  let assert Ok(result) = resolved
  should.equal(result.record, signed)
}
