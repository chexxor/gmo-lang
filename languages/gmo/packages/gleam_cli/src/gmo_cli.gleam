import argv
import eyg/cli/add
import eyg/cli/args
import eyg/cli/check
import eyg/cli/compile
import eyg/cli/completions
import eyg/cli/config_cmd
import eyg/cli/elaborate
import eyg/cli/eval
import eyg/cli/fetch
import eyg/cli/gc
import eyg/cli/internal/config
import eyg/cli/overlay
import eyg/cli/pack
import eyg/cli/parse
import eyg/cli/policy_runner
import eyg/cli/procure
import eyg/cli/publish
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
import eyg/cli/version
import gleam/javascript/promise
import gleam/javascript/promisex
import gleam/list
import gleam/option.{None, Some}
import gleam/result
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
      run(
        #(args.InvalidArguments(message), report.Text, False),
        args.undeclared,
      )
  }
}

fn run(
  parsed: #(args.Args, report.Format, Bool),
  declared: args.Declared,
) -> promise.Promise(Nil) {
  let #(parsed, format, macros) = parsed
  use result <- promise.await(execute(parsed, format, declared, macros))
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
  macros: Bool,
) -> promise.Promise(Result(Int, String)) {
  case parsed {
    args.Help -> help() |> system.run()
    args.HelpCommand(name) -> help_command(name) |> system.run()
    args.Version -> version() |> system.run()
    args.Completions(shell) -> completions_command(shell) |> system.run()
    args.Complete(words) -> complete_command(words) |> system.run()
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

    _ -> with_config(parsed, format, declared, macros)
  }
}

fn completions_command(
  shell: option.Option(String),
) -> system.Effect(Result(Int, String)) {
  case shell {
    Some(_) -> completions_command_for(shell, None)
    None -> {
      use env_shell <- system.then(system.env("SHELL"))
      completions_command_for(shell, env_shell)
    }
  }
}

fn completions_command_for(
  shell: option.Option(String),
  env_shell: option.Option(String),
) -> system.Effect(Result(Int, String)) {
  case completions.execute_for_env(shell, env_shell) {
    Error(message) -> system.Done(Error(message))
    Ok(script) -> {
      use Nil <- system.map(system.stdout(script))
      Ok(0)
    }
  }
}

fn complete_command(words: List(String)) -> system.Effect(Result(Int, String)) {
  use Nil <- system.then(
    list.map(completions.candidates(words), system.stdout) |> system.each(),
  )
  Ok(0) |> system.Done()
}

fn help() {
  use Nil <- system.map(system.stdout(args.help_text()))
  Ok(0)
}

fn help_command(name: String) {
  case args.help_for(name) {
    Some(text) -> {
      use Nil <- system.map(system.stdout(text))
      Ok(0)
    }
    None ->
      system.Done(Error(
        "no help for '" <> name <> "'; run `eyg --help` for the command list",
      ))
  }
}

fn version() {
  use Nil <- system.map(system.stdout("eyg " <> version.string()))
  Ok(0)
}

fn with_config(
  parsed: args.Args,
  format: report.Format,
  declared: args.Declared,
  macros: Bool,
) -> promise.Promise(Result(Int, String)) {
  use config <- promise.await(config.load() |> system.run())
  use config <- promisex.try_sync(
    config |> result.replace_error("failed to load config"),
  )
  // The dialect is the flag the command line can turn on, and the declared boundary is
  // the one the host names. Both are stamped on the config the commands read.
  // `--macros` rides with them: expansion runs upstream of the
  // class-dictionary pass in every command that parses a program.
  let config =
    config
    |> config.with_dialect(
      args.classes(parsed),
      declared.contract,
      declared.ffi,
      declared.certificates,
    )
    |> config.with_macros(macros)
    |> config.with_macros_tier2(declared.macros_tier2)
  case parsed {
    args.Help
    | args.HelpCommand(_)
    | args.Version
    | args.Completions(_)
    | args.Complete(_)
    | args.InvalidArguments(_)
    | args.ConfigGet(_)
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
    args.Check(input:, classes: _) ->
      check.execute(input, config, format) |> system.run()
    args.Compile(input:, classes: _) ->
      compile.execute(input, config, format) |> system.run()
    args.Parse(input:, classes: _) ->
      parse.execute(input, config, format) |> system.run()
    args.Elaborate(input:, table:) ->
      elaborate.execute(input, table, config, format) |> system.run()
    args.Share(input:) -> share.execute(input, config) |> system.run()
    args.Bundle(entry:, out:, with_source:, ..) ->
      pack.execute_with_source(entry, out, config, with_source) |> system.run()
    args.Add(file:, name:) -> add.execute(file, name, config) |> system.run()
    args.Fetch(cid:) -> fetch.execute(cid, config) |> system.run()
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
    args.PacketProcure(name:) -> procure.execute(name, config) |> system.run()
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
