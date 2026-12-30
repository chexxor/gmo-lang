---
name: Running on the CLI
description: Getting started with the EYG CLI as a host — install, first program, effects, and extending what it can do.
languages: EYG, GMO
group: Hosts
order: 10
---

# Running on the CLI

The CLI is the default host for EYG and GMO. It reads text (or a raw IR
document), analyses it, and runs it, answering any effect the program
performs that the program does not handle itself.

## Getting started

- [Install a prebuilt binary](/guides/install-a-prebuilt-binary) or
  [install from source](/guides/install-from-source).
- [First program](/guides/first-program) takes you from zero to a running
  program in five minutes.
- [Writing scripts](/guides/writing-scripts) covers scripts that run on
  your computer, beyond one-liners.

## Effects on the CLI

Everything a CLI program can do to the outside world is an effect, and the
CLI implements a fixed set: filesystem, fetch, environment, clock,
randomness, process exit and standard output. Each effect carries a
policy field, and a policy module decides whether the CLI may perform it;
a refusal comes back as an error and nothing touches the host. The full
surface, gate classes and presets are in the
[CLI effects reference](/guides/cli-effects-reference).

## Extending the connection

- **Govern what the CLI may do.** Swap the policy module to allow, deny or
  narrow effects per path or host. This is how the CLI is used safely by
  agents and shared tooling.
- **Supply what the program needs at link time.** Declare `extern` in
  the module and let the loader answer it; see
  [externs and link](/guides/externs-and-link).
- **Reach further through effects.** New capability is a new effect with
  a handler, not a new builtin. See
  [advanced effects](/guides/advanced-effects).

## Where the CLI is not enough

When the program must live inside a running application, embed instead:
[embedding in Gleam](/guides/embedding-eyg-in-gleam-programs) or
[embedding in Erlang](/guides/embedding-eyg-in-erlang-programs). For JavaScript
targets, see [SEQ on its hosts](/guides/seq-on-its-hosts).
