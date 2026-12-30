---
name: Hosts and runtimes
description: Choosing where a program runs — the CLI, an embedding, or a compiled target — and how the host boundary works for every language.
languages: EYG, GMO, SEQ
group: Hosts
order: 1
---

# Hosts and runtimes

A language decides what you write; a host decides where it runs. The good
news is that the two choices are almost independent: every language in this
ecosystem lowers to the same EYG-IR, and every host exposes the same kind
of boundary — effects. Pick a language for the syntax you like, then pick
a host for the place your program lives, and the rest of the experience
stays the same.

## What a host is

A host is anything that runs EYG-IR and answers its effects:

- **The CLI.** `eyg run`, `eyg eval` and `eyg script` execute programs
  and hand unhandled effects to the operating system, gated by a policy
  module. See [running on the CLI](/guides/running-on-the-cli).
- **An embedding.** A Gleam or Erlang program hosts EYG as a scripting
  language, supplying its own effects and sharing values across the
  boundary. See [embedding in Gleam](/guides/embedding-eyg-in-gleam-programs) and
  [embedding in Erlang](/guides/embedding-eyg-in-erlang-programs).
- **A compiled target.** SEQ compiles down through stages to EYG-IR and
  then to JavaScript, where the host is the JavaScript environment itself.
  See [SEQ on its hosts](/guides/seq-on-its-hosts).

The experience is deliberately the same across hosts: the same IR, the
same effect model, the same builtins, the same conformance suites. What
differs is which effects the host implements, what they mean, and how a
program gets from your editor to the host.

## Choosing a host

- **You want to run scripts or programs from a terminal** — the CLI. It is
  the default host and the one every guide starts from.
- **Your program lives inside a Gleam application** — embed EYG in Gleam.
- **Your program lives inside an Erlang application** — embed EYG in
  Erlang.
- **You need EYG-IR running in a browser or on Node** — compile SEQ to
  JavaScript.

If you are not sure, start on the CLI. Everything you learn there —
syntax, effects, packages — transfers.

## Extending the connection

The standard library does not cover every host. When it does not, the
extension points are the same everywhere:

1. **Effects and handlers.** A host implements an effect by answering
   `Perform`; a program can intercept one with `Handle`. New capability
   arrives as a new effect, not as a new builtin.
2. **Link-time externs.** A module declares what it needs with `extern`;
   the loader supplies the answers and checks coverage before any module
   code runs. See [externs and link](/guides/externs-and-link).
3. **The foreign boundary.** Where a host language must be called
   directly, the foreign-function boundary is declared explicitly. See
   [the FFI overview](/guides/ffi-overview).
4. **Policies on the CLI.** A policy module decides, per effect, whether
   the CLI may perform it — the governance layer for agents and shared
   machines. See the [CLI effects reference](/guides/cli-effects-reference).

## Per language

- [EYG on its hosts](/guides/eyg-on-its-hosts) — how EYG's text front end
  meets each host.
- [GMO on its hosts](/guides/gmo-on-its-hosts) — the reference shallow
  syntax, and what changes (and does not) when it runs on a host.
- [SEQ on its hosts](/guides/seq-on-its-hosts) — staged compilation
  landing on JavaScript.
