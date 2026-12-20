//// The local record registry: the resolver's tier 0. A record lands under
//// its name, a miss is a miss, and a name that could walk out of the
//// registry is refused before any file is written.

import gleam/option.{None, Some}
import gleeunit/should
import loam/records
import loam/sandbox
import loam/system
import multiformats/cid/v1

fn test_registry() {
  records.Registry("/eyg/records")
}

fn test_cid(text: String) {
  case v1.from_string(text) {
    Ok(#(cid, _)) -> cid
    Error(_) -> panic as { "the test CID is not a CID: " <> text }
  }
}

fn sample_record(name: String, added_at: Int) {
  records.Record(
    name:,
    module: test_cid(
      "baguqeera22cbouedtv3bzhajvp66ib6ichytfrid6osjpskyzthoivta6yyq",
    ),
    trust: records.Unkeyed,
    added_at:,
  )
}

pub fn put_get_round_trip_test() {
  let record = sample_record("welcome", 1)
  let workflow = {
    use landed <- system.then(records.put(test_registry(), record))
    use found <- system.then(records.get(test_registry(), "welcome"))
    system.Done(#(landed, found))
  }
  let assert #(sandbox.Returned(#(landed, found)), _) =
    sandbox.run(workflow, sandbox.sandbox())
  landed
  |> should.be_ok
  should.be_true(found == Some(record))
}

pub fn get_of_a_missing_name_is_none_test() {
  let workflow = records.get(test_registry(), "nowhere")
  let assert #(sandbox.Returned(found), _) =
    sandbox.run(workflow, sandbox.sandbox())
  should.be_true(found == None)
}

pub fn put_refuses_names_that_could_walk_out_test() {
  let workflow = {
    use first <- system.then(records.put(
      test_registry(),
      sample_record("../evil", 1),
    ))
    use second <- system.then(records.put(
      test_registry(),
      sample_record("a/b", 2),
    ))
    use third <- system.then(records.put(test_registry(), sample_record("", 3)))
    use blocks <- system.then(records.all(test_registry()))
    system.Done(#(first, second, third, blocks))
  }
  let assert #(sandbox.Returned(#(first, second, third, blocks)), _) =
    sandbox.run(workflow, sandbox.sandbox())
  first
  |> result_is_error
  second
  |> result_is_error
  third
  |> result_is_error
  should.be_true(list_is_empty(blocks))
}

pub fn all_lists_the_records_that_landed_test() {
  let workflow = {
    use _ <- system.then(records.put(
      test_registry(),
      sample_record("welcome", 1),
    ))
    use _ <- system.then(records.put(test_registry(), sample_record("other", 2)))
    records.all(test_registry())
  }
  let assert #(sandbox.Returned(found), _) =
    sandbox.run(workflow, sandbox.sandbox())
  should.be_true(list_length(found) == 2)
}

pub fn a_record_file_that_is_not_a_record_is_a_miss_test() {
  let sandbox =
    sandbox.with_file(
      sandbox.sandbox(),
      "/eyg/records/broken.json",
      "{not json",
    )
  let workflow = records.get(test_registry(), "broken")
  let assert #(sandbox.Returned(found), _) = sandbox.run(workflow, sandbox)
  should.be_true(found == None)
}

pub fn the_keyed_and_named_levels_round_trip_test() {
  // M2 trust tiers: the wire is a string, and each level of the vocabulary
  // round-trips exactly - keyed from the resolve/trust promotions, named
  // from the standing-anchor tier that is not here yet.
  let keyed =
    records.Record(
      name: "welcome",
      module: test_cid(
        "baguqeera22cbouedtv3bzhajvp66ib6ichytfrid6osjpskyzthoivta6yyq",
      ),
      trust: records.Keyed,
      added_at: 1,
    )
  let named =
    records.Record(
      name: "other",
      module: test_cid(
        "baguqeera22cbouedtv3bzhajvp66ib6ichytfrid6osjpskyzthoivta6yyq",
      ),
      trust: records.Named,
      added_at: 2,
    )
  let workflow = {
    use _ <- system.then(records.put(test_registry(), keyed))
    use _ <- system.then(records.put(test_registry(), named))
    use first <- system.then(records.get(test_registry(), "welcome"))
    use second <- system.then(records.get(test_registry(), "other"))
    system.Done(#(first, second))
  }
  let assert #(sandbox.Returned(#(first, second)), _) =
    sandbox.run(workflow, sandbox.sandbox())
  should.be_true(first == Some(keyed))
  should.be_true(second == Some(named))
}

pub fn an_unknown_trust_string_skips_exactly_one_record_test() {
  // The decoder accepts the three spellings of the vocabulary and skips
  // anything else - and the skipped record hides only itself: the readable
  // one beside it still answers.
  let module = "baguqeera22cbouedtv3bzhajvp66ib6ichytfrid6osjpskyzthoivta6yyq"
  let sandbox =
    sandbox.with_file(
      sandbox.with_file(
        sandbox.sandbox(),
        "/eyg/records/good.json",
        "{\"name\":\"good\",\"module\":\""
          <> module
          <> "\",\"trust\":\"unkeyed\",\"added_at\":1}",
      ),
      "/eyg/records/bad.json",
      "{\"name\":\"bad\",\"module\":\""
        <> module
        <> "\",\"trust\":\"trustworthy\",\"added_at\":1}",
    )
  let workflow = records.all(test_registry())
  let assert #(sandbox.Returned(found), _) = sandbox.run(workflow, sandbox)
  should.be_true(list_length(found) == 1)
  let assert [only] = found
  should.be_true(only.name == "good")
}

pub fn a_later_put_replaces_the_record_of_the_same_name_test() {
  let workflow = {
    use _ <- system.then(records.put(
      test_registry(),
      sample_record("welcome", 1),
    ))
    use _ <- system.then(records.put(
      test_registry(),
      sample_record("welcome", 99),
    ))
    records.get(test_registry(), "welcome")
  }
  let assert #(sandbox.Returned(found), _) =
    sandbox.run(workflow, sandbox.sandbox())
  should.be_true(found == Some(sample_record("welcome", 99)))
}

fn result_is_error(outcome: Result(a, String)) {
  should.be_true(case outcome {
    Ok(_) -> False
    Error(_) -> True
  })
}

fn list_is_empty(items: List(a)) {
  case items {
    [] -> True
    _ -> False
  }
}

fn list_length(items: List(a)) -> Int {
  case items {
    [] -> 0
    [_, ..rest] -> 1 + list_length(rest)
  }
}
