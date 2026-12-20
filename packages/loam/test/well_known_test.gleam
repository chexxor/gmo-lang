//// The well-known anchor track (T15): the `/.well-known/eyg/` files on a
//// plain static host. One test per rule the rough-cases layer sets - the
//// content-type gate, the 64 KB cap, the redirect walk - plus the
//// verification ladder over the pair and the cache discipline (freshness
//// for the hint, backoff for the failure).

import gleam/bit_array
import gleam/dict
import gleam/http/request
import gleam/http/response
import gleam/list
import gleam/option.{None}
import gleam/string
import gleeunit/should
import kryptos/eddsa
import loam/anchor
import loam/ns
import loam/ns_errors
import loam/ns_record
import loam/sandbox
import loam/system
import loam/well_known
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
    ]),
    latest: "1.0.0",
    keys: ns.Keys(active: "key-a", threshold: 1, next: None),
    gateways: [],
    domain: None,
  )
}

fn anchor_origin() -> origin.Origin {
  origin.https("anchor.example")
}

/// A route key: the host and the path, spelled together. The redirect walk
/// moves between hosts, so a route table keyed by path alone could not
/// name which host answered what.
fn at(host: String, path: String) -> String {
  host <> path
}

const anchor_host = "anchor.example"

type Route =
  #(Int, List(#(String, String)), BitArray)

/// The route table: host+path -> (status, headers, body). An unmapped path
/// is a 404 - the Absent class - and every request's host+path is recorded,
/// newest first, so a test can name what was walked.
fn responder(
  routes: List(#(String, Route)),
) -> fn(request.Request(BitArray), List(String)) ->
  #(Result(response.Response(BitArray), effect.FetchError), List(String)) {
  fn(req: request.Request(BitArray), state: List(String)) {
    let state = [at(req.host, req.path), ..state]
    case list.key_find(routes, at(req.host, req.path)) {
      Ok(#(status, headers, body)) -> #(
        Ok(response.Response(status: status, headers: headers, body: body)),
        state,
      )
      Error(Nil) -> #(
        Ok(response.Response(status: 404, headers: [], body: <<>>)),
        state,
      )
    }
  }
}

fn refusing_network(req: request.Request(BitArray), state: List(String)) {
  #(Error(effect.NetworkError("the anchor is down")), [req.path, ..state])
}

fn json_response(status: Int, body: BitArray) -> Route {
  #(status, [#("content-type", "application/json")], body)
}

fn pointer_route(pointer: anchor.Pointer) -> Route {
  json_response(200, bit_array.from_string(anchor.pointer_to_json(pointer)))
}

fn run_fetch_pointer(
  name: String,
  routes: List(#(String, Route)),
) -> #(Result(anchor.Pointer, ns_errors.Class), List(String)) {
  let workflow = {
    use pointer <- system.then(well_known.fetch_pointer(anchor_origin(), name))
    system.Done(pointer)
  }
  let assert #(sandbox.Returned(pointer), sb) =
    sandbox.run(
      workflow,
      sandbox.with_network(sandbox.sandbox(), responder(routes), []),
    )
  #(pointer, sb.network_state)
}

fn run_resolve(
  name: String,
  keys: List(#(String, eddsa.PublicKey)),
  routes: List(#(String, Route)),
) -> Result(anchor.Resolved, ns_errors.Class) {
  let workflow = {
    use resolved <- system.then(well_known.resolve(anchor_origin(), name, keys))
    system.Done(resolved)
  }
  let assert #(sandbox.Returned(resolved), _) =
    sandbox.run(
      workflow,
      sandbox.with_network(sandbox.sandbox(), responder(routes), []),
    )
  resolved
}

/// The signed envelope of a record, and the CID its canonical bytes hash
/// to - the pair every successful test serves.
fn signed_pair(
  signed: ns.Record,
  private_key: eddsa.PrivateKey,
) -> #(BitArray, v1.Cid) {
  let assert Ok(signature) = ns_record.sign(signed, private_key)
  let assert Ok(envelope) = ns_record.envelope(signed, [signature])
  let workflow = {
    use calculated <- system.then(ns_record.record_cid(signed))
    system.Done(calculated)
  }
  let assert #(sandbox.Returned(Ok(calculated)), _) =
    sandbox.run(workflow, sandbox.sandbox())
  #(envelope, calculated)
}

fn well_known_routes(
  name: String,
  pointer: anchor.Pointer,
  envelope: BitArray,
  rec: v1.Cid,
) -> List(#(String, Route)) {
  [
    #(at(anchor_host, well_known.pointer_path(name)), pointer_route(pointer)),
    #(at(anchor_host, well_known.record_path(rec)), #(200, [], envelope)),
  ]
}

// -- the verification ladder over the well-known pair ----------------------

pub fn a_signed_record_resolves_at_a_well_known_anchor_test() {
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let signed = record(1)
  let #(envelope, rec) = signed_pair(signed, private_key)
  let pointer = anchor.Pointer(rec: rec, key: "key-a")
  let resolved =
    run_resolve(
      "math",
      [#("key-a", public_key)],
      well_known_routes("math", pointer, envelope, rec),
    )
  let assert Ok(result) = resolved
  should.equal(result.record, signed)
  should.equal(result.cid, rec)
}

pub fn a_bytes_swap_under_the_same_pointer_is_corrupt_test() {
  // The CID is the address: bytes whose canonical hash is not the pointer's
  // `rec` never become a record, whatever their signatures say.
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let #(envelope, _) = signed_pair(record(2), private_key)
  let pointer = anchor.Pointer(rec: cid(9), key: "key-a")
  let resolved =
    run_resolve("math", [#("key-a", public_key)], [
      #(
        at(anchor_host, well_known.pointer_path("math")),
        pointer_route(pointer),
      ),
      #(at(anchor_host, well_known.record_path(cid(9))), #(200, [], envelope)),
    ])
  should.equal(resolved, Error(ns_errors.Corrupt))
}

// -- the binding document's rules -------------------------------------------

pub fn a_missing_content_type_is_refused_test() {
  // No sniffing: a pointer JSON served with no content-type at all is
  // refused - the host answered, and what it answered is not the format.
  let #(private_key, _) = eddsa.generate_key_pair(eddsa.Ed25519)
  let signed = record(1)
  let #(envelope, rec) = signed_pair(signed, private_key)
  let pointer = anchor.Pointer(rec: rec, key: "key-a")
  let routes = [
    #(
      at(anchor_host, well_known.pointer_path("math")),
      #(200, [], bit_array.from_string(anchor.pointer_to_json(pointer))),
    ),
    #(at(anchor_host, well_known.record_path(rec)), #(200, [], envelope)),
  ]
  let #(result, _) = run_fetch_pointer("math", routes)
  should.equal(result, Error(ns_errors.Corrupt))
}

pub fn a_foreign_content_type_is_refused_test() {
  let #(private_key, _) = eddsa.generate_key_pair(eddsa.Ed25519)
  let signed = record(1)
  let #(envelope, rec) = signed_pair(signed, private_key)
  let pointer = anchor.Pointer(rec: rec, key: "key-a")
  let routes = [
    #(
      at(anchor_host, well_known.pointer_path("math")),
      #(
        200,
        [#("content-type", "text/plain")],
        bit_array.from_string(anchor.pointer_to_json(pointer)),
      ),
    ),
    #(at(anchor_host, well_known.record_path(rec)), #(200, [], envelope)),
  ]
  let #(result, _) = run_fetch_pointer("math", routes)
  should.equal(result, Error(ns_errors.Corrupt))
}

pub fn a_charset_parameter_is_still_json_test() {
  let #(private_key, _) = eddsa.generate_key_pair(eddsa.Ed25519)
  let signed = record(1)
  let #(envelope, rec) = signed_pair(signed, private_key)
  let pointer = anchor.Pointer(rec: rec, key: "key-a")
  let routes = [
    #(
      at(anchor_host, well_known.pointer_path("math")),
      #(
        200,
        [#("content-type", "application/json; charset=utf-8")],
        bit_array.from_string(anchor.pointer_to_json(pointer)),
      ),
    ),
    #(at(anchor_host, well_known.record_path(rec)), #(200, [], envelope)),
  ]
  let #(result, _) = run_fetch_pointer("math", routes)
  should.equal(result, Ok(pointer))
}

pub fn a_body_over_the_cap_is_refused_before_parsing_test() {
  // 70 KB of garbage under a JSON content-type: the cap refuses it before
  // the parser ever sees it - Corrupt, not a parse error and not a body.
  let big = string.repeat("x", 70 * 1024)
  let routes = [
    #(
      at(anchor_host, well_known.pointer_path("math")),
      #(
        200,
        [#("content-type", "application/json")],
        bit_array.from_string(big),
      ),
    ),
  ]
  let #(result, _) = run_fetch_pointer("math", routes)
  should.equal(result, Error(ns_errors.Corrupt))
}

pub fn a_body_at_exactly_the_cap_parses_test() {
  // The boundary belongs to the accepted side: a pointer JSON padded to
  // exactly 65536 bytes parses. The padding rides the key string - a huge
  // key names a key, and fetch_pointer's job ends at parsing.
  let base =
    string.length(anchor.pointer_to_json(anchor.Pointer(rec: cid(1), key: "")))
  let huge_key = string.repeat("k", well_known.max_document_bytes - base)
  let pointer = anchor.Pointer(rec: cid(1), key: huge_key)
  should.equal(
    string.length(anchor.pointer_to_json(pointer)),
    well_known.max_document_bytes,
  )
  let routes = [
    #(at(anchor_host, well_known.pointer_path("math")), pointer_route(pointer)),
  ]
  let #(result, _) = run_fetch_pointer("math", routes)
  should.equal(result, Ok(pointer))
}

// -- the redirect walk -------------------------------------------------------

pub fn a_redirect_within_the_domain_is_walked_test() {
  // 301 to the www host of the same registrable domain: the walker follows
  // (one hop), the binding arrives, and the walk is on the record - both
  // hosts' paths appear in what was requested.
  let #(private_key, public_key) = eddsa.generate_key_pair(eddsa.Ed25519)
  let signed = record(1)
  let #(envelope, rec) = signed_pair(signed, private_key)
  let pointer = anchor.Pointer(rec: rec, key: "key-a")
  let www_host = "www.anchor.example"
  let routes = [
    #(
      at(anchor_host, well_known.pointer_path("math")),
      #(
        301,
        [
          #(
            "location",
            "https://" <> www_host <> well_known.pointer_path("math"),
          ),
        ],
        <<>>,
      ),
    ),
    #(at(www_host, well_known.pointer_path("math")), pointer_route(pointer)),
    #(at(anchor_host, well_known.record_path(rec)), #(200, [], envelope)),
  ]
  let workflow = {
    use resolved <- system.then(
      well_known.resolve(anchor_origin(), "math", [#("key-a", public_key)]),
    )
    system.Done(resolved)
  }
  let assert #(sandbox.Returned(resolved), sb) =
    sandbox.run(
      workflow,
      sandbox.with_network(sandbox.sandbox(), responder(routes), []),
    )
  let assert Ok(result) = resolved
  should.equal(result.record, signed)
  // The walk: the anchor's pointer path first, then the www host's, then
  // the record from the anchor. The state records host + path, newest first.
  should.equal(sb.network_state, [
    at(anchor_host, well_known.record_path(rec)),
    at(www_host, well_known.pointer_path("math")),
    at(anchor_host, well_known.pointer_path("math")),
  ])
}

pub fn a_three_hop_chain_is_walked_test() {
  // The budget is 3 hops: p0 -> /hop1 -> /hop2 -> /hop3, all within the
  // domain, and the binding at /hop3 arrives.
  let #(private_key, _) = eddsa.generate_key_pair(eddsa.Ed25519)
  let signed = record(1)
  let #(envelope, rec) = signed_pair(signed, private_key)
  let pointer = anchor.Pointer(rec: rec, key: "key-a")
  let hop = fn(target: String) -> Route {
    #(302, [#("location", target)], <<>>)
  }
  let routes = [
    #(
      at(anchor_host, well_known.pointer_path("math")),
      hop("https://" <> anchor_host <> "/hop1"),
    ),
    #(at(anchor_host, "/hop1"), hop("https://" <> anchor_host <> "/hop2")),
    #(at(anchor_host, "/hop2"), hop("https://" <> anchor_host <> "/hop3")),
    #(at(anchor_host, "/hop3"), pointer_route(pointer)),
    #(at(anchor_host, well_known.record_path(rec)), #(200, [], envelope)),
  ]
  let #(result, _) = run_fetch_pointer("math", routes)
  should.equal(result, Ok(pointer))
}

pub fn a_fourth_hop_is_refused_test() {
  // One hop over the budget: p0 -> p1 -> p2 -> p3 -> p4. The walk refuses
  // at the fourth hop - Corrupt, the anchor published a shape this track
  // does not carry.
  let hop = fn(target: String) -> Route {
    #(302, [#("location", target)], <<>>)
  }
  let routes = [
    #(
      at(anchor_host, well_known.pointer_path("math")),
      hop("https://" <> anchor_host <> "/hop1"),
    ),
    #(at(anchor_host, "/hop1"), hop("https://" <> anchor_host <> "/hop2")),
    #(at(anchor_host, "/hop2"), hop("https://" <> anchor_host <> "/hop3")),
    #(at(anchor_host, "/hop3"), hop("https://" <> anchor_host <> "/hop4")),
    #(
      at(anchor_host, "/hop4"),
      json_response(
        200,
        bit_array.from_string(
          anchor.pointer_to_json(anchor.Pointer(rec: cid(1), key: "key-a")),
        ),
      ),
    ),
  ]
  let #(result, _) = run_fetch_pointer("math", routes)
  should.equal(result, Error(ns_errors.Corrupt))
}

pub fn a_redirect_to_another_domain_is_refused_test() {
  let routes = [
    #(
      at(anchor_host, well_known.pointer_path("math")),
      #(301, [#("location", "https://evil.example/.well-known/eyg/math")], <<>>),
    ),
  ]
  let #(result, _) = run_fetch_pointer("math", routes)
  should.equal(result, Error(ns_errors.Corrupt))
}

pub fn a_redirect_to_http_is_refused_test() {
  // A downgrade is not a redirect this track walks: every hop is https.
  let routes = [
    #(
      at(anchor_host, well_known.pointer_path("math")),
      #(
        301,
        [#("location", "http://anchor.example/.well-known/eyg/math")],
        <<>>,
      ),
    ),
  ]
  let #(result, _) = run_fetch_pointer("math", routes)
  should.equal(result, Error(ns_errors.Corrupt))
}

pub fn a_redirect_without_a_location_is_refused_test() {
  let routes = [
    #(at(anchor_host, well_known.pointer_path("math")), #(301, [], <<>>)),
  ]
  let #(result, _) = run_fetch_pointer("math", routes)
  should.equal(result, Error(ns_errors.Corrupt))
}

// -- the taxonomy around the walk -------------------------------------------

pub fn a_forty_four_is_absent_test() {
  let #(result, _) = run_fetch_pointer("math", [])
  should.equal(result, Error(ns_errors.Absent))
}

pub fn a_dead_anchor_is_transient_test() {
  // A 401 challenge rides the same rule: every non-200, non-redirect,
  // non-404 status is Transient - visible to the caller, a normal failure
  // offline. A dead network is the same class.
  let workflow = {
    use pointer <- system.then(well_known.fetch_pointer(anchor_origin(), "math"))
    system.Done(pointer)
  }
  let assert #(sandbox.Returned(result), _) =
    sandbox.run(
      workflow,
      sandbox.with_network(sandbox.sandbox(), refusing_network, []),
    )
  should.equal(result, Error(ns_errors.Transient))
}

pub fn a_path_walking_name_is_refused_without_a_request_test() {
  // The name rides the URL path: a name that could walk out of it is a
  // security event, refused before any fetch leaves the machine.
  let #(result, state) = run_fetch_pointer("../math", [])
  should.equal(result, Error(ns_errors.Unauthorized))
  should.equal(state, [])
}

// -- the cache discipline ----------------------------------------------------

fn test_cache() -> well_known.Cache {
  well_known.Cache("/eyg/well_known")
}

pub fn a_fresh_cache_entry_answers_without_network_test() {
  let cache = test_cache()
  let pointer = anchor.Pointer(rec: cid(1), key: "key-a")
  let store = {
    use written <- system.then(well_known.put_pointer(
      cache,
      anchor_host,
      "math",
      pointer,
      3600,
      0,
    ))
    system.Done(written)
  }
  let assert #(sandbox.Returned(Ok(_)), sb) =
    sandbox.run(store, sandbox.sandbox())
  let fetch = {
    use pointer <- system.then(well_known.fetch_pointer_cached(
      cache,
      anchor_origin(),
      "math",
    ))
    system.Done(pointer)
  }
  let assert #(sandbox.Returned(result), _) =
    sandbox.run(fetch, sandbox.with_now(sb, 1000))
  should.equal(result, Ok(pointer))
}

pub fn an_expired_cache_entry_refetches_test() {
  let cache = test_cache()
  let pointer = anchor.Pointer(rec: cid(1), key: "key-a")
  let store = {
    use written <- system.then(well_known.put_pointer(
      cache,
      anchor_host,
      "math",
      pointer,
      3600,
      0,
    ))
    system.Done(written)
  }
  let assert #(sandbox.Returned(Ok(_)), sb) =
    sandbox.run(store, sandbox.sandbox())
  let fetch = {
    use pointer <- system.then(well_known.fetch_pointer_cached(
      cache,
      anchor_origin(),
      "math",
    ))
    system.Done(pointer)
  }
  // The clock is past the window: the entry is a miss, the fetch runs, and
  // the dead network answers Transient.
  let assert #(sandbox.Returned(result), _) =
    sandbox.run(fetch, sandbox.with_now(sb, 3600 * 1000 + 1))
  should.equal(result, Error(ns_errors.Transient))
}

pub fn a_cached_failure_suppresses_retry_during_the_window_test() {
  let cache = test_cache()
  let fetch = {
    use pointer <- system.then(well_known.fetch_pointer_cached(
      cache,
      anchor_origin(),
      "math",
    ))
    system.Done(pointer)
  }
  // The first fetch: dead network, Transient, cached with a 60 s window.
  let assert #(sandbox.Returned(Error(ns_errors.Transient)), sb1) =
    sandbox.run(
      fetch,
      sandbox.with_network(sandbox.sandbox(), refusing_network, []),
    )
  should.equal(list.length(sb1.network_state), 1)
  // Inside the window: the cached failure answers, no request leaves - the
  // state is exactly what the first fetch left.
  let assert #(sandbox.Returned(Error(ns_errors.Transient)), sb2) =
    sandbox.run(fetch, sandbox.with_now(sb1, 30_000))
  should.equal(sb2.network_state, sb1.network_state)
  // Past the window: one retry, and the second failure widens the window.
  let assert #(sandbox.Returned(Error(ns_errors.Transient)), sb3) =
    sandbox.run(fetch, sandbox.with_now(sb2, 61_000))
  should.equal(list.length(sb3.network_state), 2)
}

// -- the pure rules ----------------------------------------------------------

pub fn document_ttl_rules_test() {
  // 24 h default when Cache-Control is absent, the header's max-age when
  // it carries one, the 48 h hard maximum, never negative.
  should.equal(well_known.document_ttl([]), well_known.default_ttl)
  should.equal(
    well_known.document_ttl([#("cache-control", "max-age=100")]),
    100,
  )
  should.equal(
    well_known.document_ttl([#("cache-control", "max-age=999999")]),
    well_known.max_ttl,
  )
  should.equal(well_known.document_ttl([#("cache-control", "max-age=-5")]), 0)
  should.equal(
    well_known.document_ttl([#("cache-control", "no-store, max-age=50")]),
    50,
  )
  // A malformed directive is an absent one: the default answers.
  should.equal(
    well_known.document_ttl([#("cache-control", "max-age=abc")]),
    well_known.default_ttl,
  )
}

pub fn backoff_rules_test() {
  // 60 * 2^attempt, capped at the hour: "errors cached up to an hour".
  should.equal(well_known.backoff_seconds(0), 60)
  should.equal(well_known.backoff_seconds(1), 120)
  should.equal(well_known.backoff_seconds(2), 240)
  should.equal(well_known.backoff_seconds(5), 1920)
  should.equal(well_known.backoff_seconds(6), well_known.error_ttl)
  should.equal(well_known.backoff_seconds(10), well_known.error_ttl)
  should.equal(well_known.backoff_seconds(-1), 60)
}

pub fn registrable_domain_rules_test() {
  // The last two labels; a single-label host is its own domain. The
  // multi-label public suffix over-approximation is named in the module
  // header, with its trigger.
  should.equal(
    well_known.registrable_domain("anchor.example.org"),
    "example.org",
  )
  should.equal(
    well_known.registrable_domain("www.anchor.example.org"),
    "example.org",
  )
  should.equal(well_known.registrable_domain("localhost"), "localhost")
  should.equal(well_known.registrable_domain("a.b"), "a.b")
}
