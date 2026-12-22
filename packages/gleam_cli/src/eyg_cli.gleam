import argv
import eyg/cli/add
import eyg/cli/args
import eyg/cli/attest
import eyg/cli/check
import eyg/cli/cid
import eyg/cli/compile
import eyg/cli/config_cmd
import eyg/cli/diff
import eyg/cli/elaborate
import eyg/cli/eval
import eyg/cli/fetch
import eyg/cli/gc
import eyg/cli/internal/config
import eyg/cli/lock
import eyg/cli/overlay
import eyg/cli/pack
import eyg/cli/parse
import eyg/cli/policy_runner
import eyg/cli/procure
import eyg/cli/publish
import eyg/cli/rebuild
import eyg/cli/record
import eyg/cli/report
import eyg/cli/resolve
import eyg/cli/run
import eyg/cli/script
import eyg/cli/share
import eyg/cli/shell
import eyg/cli/signatory
import eyg/cli/trust
import eyg/cli/tui
import eyg/cli/upgrade
import eyg/cli/version
import eyg/compiler/js as compile_js
import gleam/javascript/promise
import gleam/javascript/promisex
import gleam/option.{None, Some}
import loam/system

pub fn main() -> promise.Promise(Nil) {
  start(argv.load().arguments)
}

/// Run CLI arguments, including output and process exit, through system effects.
///
/// The declaration flags are read before the command is, because they name files the
/// host has to open before a program can be checked or run: the contract and each
/// `--ffi` module.
pub fn start(arguments: List(String)) -> promise.Promise(Nil) {
  case args.take_declared(arguments) {
    Ok(#(rest, declared)) -> run(args.parse(rest), declared)
    Error(message) ->
      // A malformed declaration flag is refused before a command is read, so
      // there is no `--format` to honour yet: the refusal still goes through the
      // one diagnostic channel, in the default encoding.
      run(#(args.InvalidArguments(message), report.Text), args.undeclared)
  }
}

fn run(
  parsed: #(args.Args, report.Format),
  declared: args.Declared,
) -> promise.Promise(Nil) {
  let #(parsed, format) = parsed
  use result <- promise.await(execute(parsed, format, declared))
  case result {
    Ok(n) -> system.exit(n)
    // Words from a command that has no position to name: the same channel as
    // every diagnostic, and the same encoding the caller asked for.
    Error(reason) -> {
      use Nil <- report.write(report.words(reason), format)
      system.exit(1)
    }
  }
  |> system.run
}

fn execute(
  parsed: args.Args,
  format: report.Format,
  declared: args.Declared,
) -> promise.Promise(Result(Int, String)) {
  case parsed {
    args.Help -> help() |> system.run()
    args.Version -> version() |> system.run()
    args.InvalidArguments(message) ->
      system.Done(Error(message)) |> system.run()
    // `eyg config` reads and writes the file itself, so it runs before
    // `config.load`: it must work even when the file is malformed.
    args.ConfigGet(key) ->
      config_cmd.execute(config_cmd.Get(key:)) |> system.run()
    args.ConfigSet(key:, value:) ->
      config_cmd.execute(config_cmd.Set(key:, value:)) |> system.run()
    args.ConfigUnset(key) ->
      config_cmd.execute(config_cmd.Unset(key:)) |> system.run()
    args.ConfigList -> config_cmd.execute(config_cmd.List) |> system.run()

    _ -> with_config(parsed, format, declared)
  }
}

fn help() {
  use Nil <- system.map(system.stdout(args.help_text))
  Ok(0)
}

fn version() {
  use Nil <- system.map(system.stdout("eyg " <> version.string()))
  Ok(0)
}

fn with_config(
  parsed: args.Args,
  format: report.Format,
  declared: args.Declared,
) -> promise.Promise(Result(Int, String)) {
  use config <- promise.await(config.load() |> system.run())
  // The load error is already a sentence naming what was wrong; it travels
  // as the command's own failure.
  use config <- promisex.try_sync(config)
  // The dialect is the flag the command line can turn on, and the declared boundary is
  // the one the host names. Both are stamped on the config the commands read.
  let config =
    config.with_dialect(
      config,
      args.classes(parsed),
      declared.contract,
      declared.ffi,
      declared.certificates,
    )
  case parsed {
    args.Help | args.Version | args.InvalidArguments(_) ->
      panic as "handled above"
    args.ConfigGet(_)
    | args.ConfigSet(..)
    | args.ConfigUnset(_)
    | args.ConfigList -> panic as "handled above"
    args.Shell(input) -> shell.execute(input, config) |> system.run()
    args.Tui(input) -> tui.execute(input, config)
    args.Run(input:, policy: Some(policy), answers: [], classes: _) ->
      policy_runner.run(input, policy, config) |> system.run()
    args.Run(input: _, policy: Some(_), answers: _, classes: _) ->
      panic as "run_args refuses --answer with --policy"
    args.Run(input:, policy: None, answers: [], classes: _) ->
      run.execute(input, config, format) |> system.run()
    args.Run(input:, policy: None, answers: answers, classes: _) ->
      run.linked_execute(input, config, format, answers) |> system.run()
    args.Script(input:, arguments:, policy: Some(policy), classes: _) ->
      policy_runner.script(input, arguments, policy, config) |> system.run()
    args.Script(input:, arguments:, policy: None, classes: _) ->
      script.execute(input, arguments, config, format) |> system.run()
    args.Eval(input:, policy: Some(policy), classes: _) ->
      policy_runner.eval(input, policy, config, format) |> system.run()
    args.Eval(input:, policy: None, classes: _) ->
      eval.execute(input, config, format) |> system.run()
    args.Check(input:, classes: _, offline:) ->
      check.execute(input, config, format, offline) |> system.run()
    args.Compile(
      input:,
      classes: _,
      refs:,
      offline:,
      module:,
      uncurried:,
      answers:,
      externs:,
    ) ->
      compile.execute_with_options(
        input,
        config,
        format,
        refs,
        offline,
        compile_js.Options(module:, uncurried:),
        answers,
        externs,
      )
      |> system.run()
    args.Parse(input:, classes: _) ->
      parse.execute(input, config, format) |> system.run()
    args.Elaborate(input:, table:) ->
      elaborate.execute(input, table, config) |> system.run()
    args.Share(input:) -> share.execute(input, config) |> system.run()
    args.Cid(input:) -> cid.execute(input) |> system.run()
    args.Pack(entry:, out:, classes: _) ->
      pack.execute(entry, out, config) |> system.run()
    args.Add(file:, name:) -> add.execute(file, name, config) |> system.run()
    args.Lock(input:, verify: False) ->
      lock.execute(input, config, format) |> system.run()
    args.Lock(input:, verify: True) ->
      lock.verify(input, config, format) |> system.run()
    args.LockMerge(base:, ours:, theirs:) ->
      lock.merge(base, ours, theirs) |> system.run()
    args.Upgrade(input:, name:, iface:) ->
      upgrade.execute(upgrade.Request(input:, name:, iface:), config, format)
      |> system.run()
    args.Fetch(cid:) -> fetch.execute(cid, config) |> system.run()
    args.Diff(before:, after:, consumer:) ->
      diff.diff(diff.Request(before:, after:, consumer:), config)
      |> system.run()
    args.Show(cid:) -> diff.show(diff.ShowRequest(cid:), config) |> system.run()
    args.Rebuild(cid:, out:) ->
      rebuild.execute(rebuild.Request(cid:, out:), config) |> system.run()
    args.AttestShow(cid:) -> attest.show(cid, config) |> system.run()
    args.AttestVerify(cid:, policy:) ->
      attest.verify(attest.VerifyRequest(cid:, policy:), config)
      |> system.run()
    args.AttestAdd(file:) -> attest.add(file, config) |> system.run()
    args.AttestSign(statement:, key:, out:) ->
      attest.sign(attest.SignRequest(statement:, key:, out:))
      |> system.run()
    args.Publish(package:, file:) ->
      publish.execute(package, file, config) |> system.run()
    args.RecordInit(
      name:,
      keys:,
      threshold:,
      next:,
      rotate:,
      anchor:,
      token_env:,
      releases:,
      latest:,
      gateways:,
      domain:,
      witness:,
    ) ->
      record.init(
        record.Request(
          name:,
          keys:,
          threshold:,
          next:,
          rotate:,
          anchor:,
          token_env:,
          releases:,
          latest:,
          gateways:,
          domain:,
          witness:,
        ),
        config,
      )
      |> system.run()
    args.RecordPublish(
      name:,
      keys:,
      threshold:,
      next:,
      rotate:,
      anchor:,
      token_env:,
      releases:,
      latest:,
      gateways:,
      domain:,
      witness:,
    ) ->
      record.publish(
        record.Request(
          name:,
          keys:,
          threshold:,
          next:,
          rotate:,
          anchor:,
          token_env:,
          releases:,
          latest:,
          gateways:,
          domain:,
          witness:,
        ),
        config,
      )
      |> system.run()
    args.RecordShow(name:) -> record.show(name, config) |> system.run()
    args.PackageResolve(name:, anchor:, fingerprint:, key:, force:) ->
      resolve.execute(
        resolve.Request(
          name: name,
          anchor: anchor,
          fingerprint: fingerprint,
          public_key_text: key,
          force: force,
        ),
        config,
      )
      |> system.run()
    args.CultivarProcure(name:) -> procure.execute(name, config) |> system.run()
    args.Blame(name:) -> record.blame(name, config) |> system.run()
    args.Gc(sweep:) -> gc.execute(sweep, config) |> system.run()
    args.TrustAdd(name:, public_key:, from:, force:, anchor_kind:) ->
      trust.add(
        trust.Request(
          name:,
          public_key_text: public_key,
          from:,
          force:,
          anchor_kind:,
        ),
        config,
      )
      |> system.run()
    args.TrustList -> trust.list(config) |> system.run()
    args.TrustExport(file:) -> trust.export(config, file) |> system.run()
    args.TrustImport(file:, force:) ->
      trust.import_pins(config, file, force) |> system.run()
    args.SignatoryInitial(name:) ->
      signatory.initial(name, config) |> system.run()
    args.SignatoryList -> signatory.list(config) |> system.run()
    args.SignatoryShow(alias:) -> signatory.show(alias, config) |> system.run()
    args.Overlay(input:) ->
      overlay.execute(input, config, format) |> system.run()
  }
}
