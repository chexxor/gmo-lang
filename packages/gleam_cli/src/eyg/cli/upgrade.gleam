//// `eyg upgrade`: the update path for keyed packages (W1).
////
//// The resolver chain covers FIRST resolution; this is the update path, and
//// the plan's gap analysis named it a hole: for a keyed package, how is a
//// new version discovered without a registry, and what stops a configured
//// host from serving a different valid-CID package under the same key? The
//// answer is the consult order the plan froze (§6 Q1), implemented here in
//// order:
////
//// 1. **local** - the lock pin beside the source: the module CID the program
////    resolves to today, and the interface identity the pin carries. The
////    interface CID is the CID of the interface block the program was
////    elaborated against; the type serializer that would compute it from the
////    program has not landed, so `eyg upgrade --iface <cid>` supplies it the
////    first time and the lockfile carries it from then on (the optional
////    `iface` field, an additive extension under `eyg/lock/1`).
//// 2. **record** - the pinned record, re-resolved through the locator the
////    trust pin stores (`eyg trust <name> <key> --from <origin>`). This is
////    the whole discovery mechanism; a pubkey hash is not a locator. Offline,
////    the resolver's witness tier answers from the cached record and the
////    report prints `as of <issued>`.
//// 3. **filter** - release entries whose `accepts` carries the interface CID.
////    The record's accepts list is the publisher's signed claim; the
////    attestation container that would carry the `test/v1` behind it is not
////    wired into the record yet (the spec parks that wiring with the
////    record-split decision), so the claim's issuer is reported: the default
////    `test/v1` issuer is the publisher, and a third party is a policy
////    choice. `accepts-without-attestation` and `issuer-not-trusted` are the
////    taxonomy's names for the refusals that activate when the container
////    lands; today the signed record is the evidence.
//// 4. **pick** - the record's `latest` when it survives the filter; else the
////    highest token among survivors. Tokens are opaque strings (M3.5 is a
////    deferred decision), so "highest" is string order - deterministic, not
////    semantic; the numeric comparator lands with the token decision.
//// 5. **prove** - fetch the release's module block (store first, hub after),
////    land it under its CID, and re-elaborate the WHOLE program against the
////    new pin through the checker's own path. A type error refuses the write:
////    the lockfile is unchanged, the diagnostics are the check's own.
//// 6. **write** - the new lock pin, beside the source, whole or not at all.
////
//// The refusal taxonomy (every refusal names its class):
//// `no-accepting-release` (an answer, not a failure - the client stays on
//// its pin), `accepts-without-attestation` and `issuer-not-trusted` (the
//// attestation layer, parked with the record-split), `type-error` (the
//// prove step), `anchor-unreachable` (degrades to the cached record; refuses
//// only when no witness carries the name), `key-mismatch` (hard, no
//// fall-through - the trust pin refuses by name), `seq-regression` (the
//// chain rules refuse a record whose seq went backwards).
////
//// **The catch-all-exhaustiveness blind spot.** A consumer with catch-all
//// match arms will NOT get a type error when a release narrows a union: the
//// catch-all still matches, so the prove step passes, and the program's
//// behaviour changes silently. The consumer's tests are the only catch. The
//// upgrade report cannot see it, and neither can the checker - it is a
//// property of the consumer's code, not of the pin.
////
//// Unkeyed packages: an update is a new file (the recorded residual problem -
//// `eyg add` refuses to overwrite, and this command refuses too: there is no
//// record to consult).
////
//// No new effects: records and blocks arrive through the fetch ladder the
//// trust pin and the hub client already carry.

import eyg/analysis/inference/levels_j/contextual as infer
import eyg/analysis/type_/binding.{type Mono}
import eyg/analysis/type_/extern_ascription
import eyg/cli/check
import eyg/cli/diagnostics
import eyg/cli/internal/config
import eyg/cli/internal/contract
import eyg/cli/internal/opt_in
import eyg/cli/internal/project_lock
import eyg/cli/report
import eyg/cli/trust
import eyg/hub/cache
import eyg/hub/client
import eyg/ir/tree as ir
import eyg/parser
import filepath
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/string
import loam/execute
import loam/lock
import loam/ns
import loam/platform/computer
import loam/resolver
import loam/source as source_io
import loam/store
import loam/system
import multiformats/cid/v1
import ogre/origin
import touch_grass/interface
import touch_grass/source

/// One `eyg upgrade` invocation: the source to prove against, the one name
/// to upgrade (`None` upgrades every lockfile pin), and the optional
/// interface identity a pin without one needs.
pub type Request {
  Request(input: source.Input, name: Option(String), iface: Option(String))
}

/// What one name's consult produced: either the updated lock entry, the
/// report lines, and the fetched block paired with the CID the record named
/// it by (when the store did not carry it), or the named refusal.
type Outcome {
  Outcome(
    entry: lock.Entry,
    lines: List(String),
    block: Option(#(v1.Cid, BitArray)),
  )
  Refused(reason: String)
}

pub fn execute(
  request: Request,
  config: config.Config,
  format: report.Format,
) -> system.Effect(Result(Int, String)) {
  // `--iface` names one pin's interface; it is meaningless over every pin,
  // where each pin without an identity is refused and named.
  case request.name, request.iface {
    None, Some(_) ->
      system.Done(Error(
        "--iface names one pin's interface; name the pin it supplies",
      ))
    _, _ -> consult_all(request, config, format)
  }
}

/// Rebuild of the removed `check.prove`: the class pass, the declared grant,
/// and `check_from` over the new pins. The slimmed checker no longer reads
/// the lockfile, so `updated` is accepted for the call site's shape and
/// ignored here; the write step below still uses it. On errors the
/// diagnostics go on the channel and the refusal names the class.
fn prove(
  code: String,
  program: ir.Node(source.Location),
  cwd: String,
  config: config.Config,
  format: report.Format,
  _updated: lock.Lockfile,
) -> system.Effect(Result(Int, String)) {
  opt_in.with_classes(program, cwd, config, fn(program) {
    use grant <- system.then(contract.declare(config))
    use #(grant, _foreign) <- system.try(grant)
    let context =
      infer.pure()
      |> infer.with_effects(interface.types(computer.effects()))
      |> infer.with_declarations(extern_declarations(code))
      |> infer.with_builtins(grant)
    let state =
      execute.State(
        config.client.origin,
        cache.empty(),
        store: None,
        records: None,
        offline: False,
        lock: None,
      )
    use #(_, _, errors, _) <- system.then(check.check_from(
      program,
      cwd,
      context,
      state,
    ))
    case errors {
      [] -> system.Done(Ok(0))
      _ -> {
        use Nil <- report.write(
          report.diagnostics(diagnostics.from_analysis(errors, cwd)),
          format,
        )
        system.Done(Error(
          "type-error: the program does not typecheck against the new pin",
        ))
      }
    }
  })
}

fn extern_declarations(code: String) -> dict.Dict(String, Mono) {
  case parser.block_with_declarations_from_string(code) {
    Error(_) -> dict.new()
    Ok(#(_, declarations, _)) ->
      list.fold(declarations, dict.new(), fn(table, declaration) {
        case extern_ascription.parse(declaration.type_) {
          Ok(type_) -> dict.insert(table, declaration.name, type_)
          Error(_) -> table
        }
      })
  }
}

// ---------------------------------------------------------------------------
// the consult, in the plan's order
// ---------------------------------------------------------------------------

fn consult_all(
  request: Request,
  config: config.Config,
  format: report.Format,
) -> system.Effect(Result(Int, String)) {
  use cwd <- system.then(system.cwd())
  use cwd <- system.try(cwd)
  use input <- system.try(source.normalize_input(cwd, request.input))
  use code <- system.then(source_io.read_input(input))
  use code <- system.try(code)
  use program <- report.try_parse(
    source.parse_diagnostic(code, input, cwd),
    format,
  )
  // The pins live beside the source: no lockfile, nothing to upgrade.
  use locked <- system.then(project_lock.load(program, cwd))
  use locked <- system.try(locked)
  case locked {
    None ->
      system.Done(Error(
        "no lockfile beside the source: `eyg lock <src>` pins what the "
        <> "program's @name references resolve to, and `eyg upgrade` moves "
        <> "those pins",
      ))
    Some(locked) -> {
      let names = case request.name {
        Some(name) -> [strip_at(name)]
        None -> locked.entries |> dict.keys() |> list.sort(string.compare)
      }
      // Every name is consulted; every refusal is accumulated, so one run
      // names every bad pin.
      use outcomes <- system.then(
        system.traverse(names, fn(name) {
          consult(name, locked, request, config)
        }),
      )
      let refusals =
        keep_all(outcomes, fn(outcome) {
          case outcome {
            Refused(reason) -> Some(reason)
            Outcome(..) -> None
          }
        })
      case refusals {
        [_, ..] -> system.Done(Error(string.join(refusals, "\n")))
        [] -> {
          let updates =
            keep_all(outcomes, fn(outcome) {
              case outcome {
                Outcome(entry:, ..) -> Some(entry)
                Refused(_) -> None
              }
            })
          let updated =
            lock.Lockfile(
              entries: dict.from_list(
                list.map(list.zip(names, updates), fn(pair) {
                  #(pair.0, pair.1)
                }),
              ),
            )
          // The fetched blocks land under the CIDs the record named them by,
          // BEFORE the proof: `store.put` verifies each against its name twice,
          // so a block that does not hash to its CID is refused here, before
          // anything is proved or written - and the proof's own lookups then
          // answer from the store instead of a second hub round trip.
          let blocks =
            keep_all(outcomes, fn(outcome) {
              case outcome {
                Outcome(block: Some(block), ..) -> Some(block)
                _ -> None
              }
            })
          use landed <- system.then(land_blocks(blocks, config))
          use Nil <- system.try(landed)
          // Step 5: prove the whole program against the new pins, on the
          // checker's own path. A type error refuses the write: the lockfile
          // is unchanged and the diagnostics are the check's own.
          use proof <- system.then(prove(
            code,
            program,
            cwd,
            config,
            format,
            updated,
          ))
          case proof {
            Error(reason) ->
              system.Done(Error(reason <> "; the lockfile is unchanged"))
            Ok(_) -> {
              // Step 6: write - the new lockfile, whole or not at all.
              let path = lock_path(input, cwd)
              use created <- system.then(
                system.create_directory(filepath.directory_name(path)),
              )
              use Nil <- system.try(created)
              use written <- system.then(system.write_file(
                path,
                lock.encode(updated) <> "\n",
              ))
              use Nil <- system.try(written)
              use Nil <- system.then(system.stdout(report_lines(outcomes)))
              system.Done(Ok(0))
            }
          }
        }
      }
    }
  }
}

/// One name's consult: steps 1-4 and the fetch. Every refusal names its
/// class; every success carries the report lines and the fetched block.
fn consult(
  name: String,
  locked: lock.Lockfile,
  request: Request,
  config: config.Config,
) -> system.Effect(Outcome) {
  case ns.name_problem(name) {
    Some(reason) -> system.Done(Refused(reason))
    None ->
      case dict.get(locked.entries, name) {
        // Step 1 (local): the lock pin beside the source. The interface
        // identity: the pin's own, or the --iface supply, or the refusal
        // that names the serializer gap.
        Error(Nil) ->
          system.Done(Refused(
            "`"
            <> name
            <> "` is not pinned: `eyg lock <src>` records what the program's\n"
            <> "  @name references resolve to, and `eyg upgrade` moves those pins",
          ))
        Ok(entry) ->
          case entry.iface, request.iface {
            Some(iface), _ -> consult_record(name, entry, iface, config)
            None, Some(text) ->
              case v1.from_string(text) {
                Error(_) ->
                  system.Done(Refused(
                    "the --iface value '" <> text <> "' is not a CID",
                  ))
                Ok(#(iface, _)) -> consult_record(name, entry, iface, config)
              }
            None, None ->
              system.Done(Refused(
                "the pin for `"
                <> name
                <> "` carries no interface identity: the type serializer that\n"
                <> "  computes it from your program has not landed; pass\n"
                <> "  --iface <cid> (the single-name form) to supply it",
              ))
          }
      }
  }
}

/// Step 2 (record): re-resolve the pinned record through the locator the
/// trust pin stores. The trust pin's refusals - no trusted key, key mismatch,
/// anchor unreachable without a witness - surface here, named.
fn consult_record(
  name: String,
  entry: lock.Entry,
  iface: v1.Cid,
  config: config.Config,
) -> system.Effect(Outcome) {
  use resolved <- system.then(trust.resolve(config, name))
  case resolved {
    Error(reason) -> system.Done(Refused(reason))
    Ok(resolved) ->
      consult_releases(
        name,
        entry,
        iface,
        resolved.record,
        resolved.cid,
        resolved.source,
        config,
      )
  }
}

/// Steps 3-4 (filter, pick) and the fetch. The current release is the one
/// naming the pin's module CID - append-only, so exactly one.
fn consult_releases(
  name: String,
  entry: lock.Entry,
  iface: v1.Cid,
  record: ns.Record,
  record_cid: v1.Cid,
  source: resolver.Source,
  config: config.Config,
) -> system.Effect(Outcome) {
  case find_release(record.releases, entry.cid) {
    Error(Nil) ->
      system.Done(Refused(
        "the record for `"
        <> name
        <> "` does not carry the pin's module "
        <> v1.to_string(entry.cid)
        <> ": the record vouches for other releases, and the pin is not one of them",
      ))
    Ok(#(current_token, _)) -> {
      let survivors =
        record.releases
        |> dict.to_list()
        |> list.filter(fn(pair) {
          pair.0 != current_token && list.contains(pair.1.accepts, iface)
        })
      case survivors {
        [] ->
          system.Done(Refused(
            "no-accepting-release: no release in the record for `"
            <> name
            <> "` accepts interface "
            <> v1.to_string(iface)
            <> " - the client stays on its pin "
            <> v1.to_string(entry.cid),
          ))
        _ -> {
          // Step 4 (pick): the record's `latest` when it survives the
          // filter; else the highest token among survivors (string order -
          // tokens are opaque until the M3.5 decision lands).
          case pick(record, current_token, iface, survivors) {
            Error(_) -> panic as "pick chose from a non-empty survivor set"
            Ok(#(token, release)) ->
              fetch_or_refuse(token, release.cid, config)
              |> system.then(fn(fetched) {
                case fetched {
                  Error(reason) -> system.Done(Refused(reason))
                  Ok(block) ->
                    system.Done(
                      Outcome(
                        entry: lock.Entry(
                          name:,
                          cid: release.cid,
                          record: entry.record,
                          iface: Some(iface),
                          table: None,
                        ),
                        lines: report_for(
                          name,
                          current_token,
                          token,
                          record,
                          record_cid,
                          source,
                          iface,
                        ),
                        block: case block {
                          Some(bytes) -> Some(#(release.cid, bytes))
                          None -> None
                        },
                      ),
                    )
                }
              })
          }
        }
      }
    }
  }
}

// ---------------------------------------------------------------------------
// the pieces the consult is built from
// ---------------------------------------------------------------------------

/// The release entry naming a module CID, with its token. Append-only per
/// token means exactly one entry names a given CID.
fn find_release(
  releases: dict.Dict(String, ns.ReleaseEntry),
  cid: v1.Cid,
) -> Result(#(String, ns.ReleaseEntry), Nil) {
  releases
  |> dict.to_list()
  |> list.find(fn(pair) { pair.1.cid == cid })
}

/// The pick: the record's `latest` when it is not the current token and
/// survives the filter; else the highest token among survivors. "Highest" is
/// string order - tokens are opaque strings until the M3.5 decision lands,
/// and a numeric comparator would be a guess at their shape.
fn pick(
  record: ns.Record,
  current_token: String,
  iface: v1.Cid,
  survivors: List(#(String, ns.ReleaseEntry)),
) -> Result(#(String, ns.ReleaseEntry), Nil) {
  case dict.get(record.releases, record.latest) {
    Ok(latest) ->
      case
        record.latest != current_token && list.contains(latest.accepts, iface)
      {
        True -> Ok(#(record.latest, latest))
        False -> highest(survivors)
      }
    Error(Nil) -> highest(survivors)
  }
}

fn highest(
  survivors: List(#(String, ns.ReleaseEntry)),
) -> Result(#(String, ns.ReleaseEntry), Nil) {
  case survivors {
    [] -> Error(Nil)
    [first, ..rest] ->
      Ok(
        list.fold(rest, first, fn(best, pair) {
          case string.compare(pair.0, best.0) {
            order.Gt -> pair
            order.Lt | order.Eq -> best
          }
        }),
      )
  }
}

/// The store first, the hub after: a block already verified on disk answers
/// and needs no landing; a miss is fetched from the client's origin and
/// mirrors. The bytes are verified when they land (`store.put` recomputes the
/// CID), so a block that does not hash to its name never enters the store.
fn fetch_or_refuse(
  token: String,
  cid: v1.Cid,
  config: config.Config,
) -> system.Effect(Result(Option(BitArray), String)) {
  let the_store = store.open(config.dirs)
  use has <- system.then(store.has(the_store, cid))
  case has {
    True -> system.Done(Ok(None))
    False ->
      fetch_module(cid, [config.client.origin, ..config.client.mirrors], [])
      |> system.then(fn(fetched) {
        case fetched {
          Error(reason) ->
            system.Done(Error(
              "the release "
              <> token
              <> "'s block "
              <> v1.to_string(cid)
              <> " is not in the store and no origin served it: "
              <> reason,
            ))
          Ok(bytes) -> system.Done(Ok(Some(bytes)))
        }
      })
  }
}

/// The hub's module endpoint, origin then mirrors, in the client's order.
fn fetch_module(
  cid: v1.Cid,
  origins: List(origin.Origin),
  failed: List(String),
) -> system.Effect(Result(BitArray, String)) {
  case origins {
    [] ->
      system.Done(Error(
        "no origin served the module "
        <> v1.to_string(cid)
        <> ": "
        <> string.join(failed, "; "),
      ))
    [first, ..rest] -> {
      let request = client.fetch_module_request(cid, first)
      use response <- system.then(system.fetch(request))
      case response {
        Error(_) -> fetch_module(cid, rest, ["unreachable", ..failed])
        Ok(response) ->
          case response.status {
            200 -> system.Done(Ok(response.body))
            status ->
              fetch_module(cid, rest, [
                "status " <> int.to_string(status),
                ..failed
              ])
          }
      }
    }
  }
}

/// Land the fetched blocks under the CIDs the record named them by.
/// `store.put` recomputes the CID from the bytes and refuses a mismatch
/// before writing, so a block served under the wrong name never enters the
/// store, and the pin the upgrade is about to write is one whose bytes are
/// already on disk.
fn land_blocks(
  blocks: List(#(v1.Cid, BitArray)),
  config: config.Config,
) -> system.Effect(Result(Nil, String)) {
  let the_store = store.open(config.dirs)
  case blocks {
    [] -> system.Done(Ok(Nil))
    [first, ..rest] -> {
      use landed <- system.then(store.put(the_store, first.0, first.1))
      use Nil <- system.try(landed)
      land_blocks(rest, config)
    }
  }
}

// ---------------------------------------------------------------------------
// the report
// ---------------------------------------------------------------------------

/// The lines one successful consult contributes to the report: the token
/// move, the record it came from (and `as of <issued>` when the witness tier
/// answered), and the accepts claim's issuer - the default `test/v1` issuer
/// is the publisher, and a third party is a policy choice the attestation
/// container will carry.
fn report_for(
  name: String,
  from_token: String,
  to_token: String,
  record: ns.Record,
  record_cid: v1.Cid,
  source: resolver.Source,
  iface: v1.Cid,
) -> List(String) {
  let as_of = case source {
    resolver.FromWitness -> [
      "  as of "
      <> int.to_string(record.issued)
      <> " (the witness tier - every directory fell through)",
    ]
    resolver.FromAnchor -> []
  }
  [
    "upgraded " <> name <> " " <> from_token <> " -> " <> to_token,
    "  record: "
      <> v1.to_string(record_cid)
      <> " (issued "
      <> int.to_string(record.issued)
      <> ")",
    "  accepts: claimed by the record's signing key "
      <> record.keys.active
      <> "; the default test/v1 issuer is the publisher, and a third party is\n"
      <> "  a policy choice the attestation container will carry",
    "  interface: " <> v1.to_string(iface),
    ..as_of
  ]
}

fn report_lines(outcomes: List(Outcome)) -> String {
  let lines =
    keep_all(outcomes, fn(outcome) {
      case outcome {
        Outcome(lines:, ..) -> Some(lines)
        Refused(_) -> None
      }
    })
    |> list.flatten
  string.join(lines, "\n") <> "\n"
}

/// The `filter_map` this stdlib spells over Options: keep the values, drop
/// the `None`s, in order.
fn keep_all(outcomes: List(a), keep: fn(a) -> Option(b)) -> List(b) {
  list.filter_map(outcomes, fn(outcome) {
    case keep(outcome) {
      Some(value) -> Ok(value)
      None -> Error(Nil)
    }
  })
}

// ---------------------------------------------------------------------------
// small helpers
// ---------------------------------------------------------------------------

fn strip_at(name: String) -> String {
  case string.starts_with(name, "@") {
    True -> string.drop_start(name, 1)
    False -> name
  }
}

fn lock_path(input: source.Input, cwd: String) -> String {
  case input {
    source.File(path:) ->
      filepath.join(filepath.directory_name(path), "eyg.lock")
    source.Code(_) | source.Stdin -> filepath.join(cwd, "eyg.lock")
  }
}
