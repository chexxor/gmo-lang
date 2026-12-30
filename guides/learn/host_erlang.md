---
name: Embedding in Erlang
description: Getting started hosting EYG inside an Erlang application, and extending the host boundary.
languages: EYG, GMO
group: Hosts
order: 30
---

# Embedding in Erlang

Embedding means your Erlang application runs EYG programs: it loads IR
documents, supplies the effects they perform, and exchanges values across
the boundary. The program still speaks EYG-IR; Erlang is the host.

## Getting started

The step-by-step guide is
[embedding EYG in Erlang programs](/guides/embedding-eyg-in-erlang-programs):
types, effects and packages from Erlang, end to end. Start there, then
come back here for what to do when the standard library does not cover
your host.

## Extending the connection

1. **Implement effects in Erlang.** Each effect the program performs that
   you want answered is an Erlang-side handler. Unanswered effects fail
   the program cleanly rather than reaching the machine.
2. **Declare externs.** Modules that need host-supplied answers declare
   `extern`; the loader checks coverage and ascriptions before any
   module code runs. See [externs and link](/guides/externs-and-link).
3. **Cross the foreign boundary explicitly.** Direct calls from EYG into
   Erlang code go through the declared foreign-function boundary. See
   [the FFI overview](/guides/ffi-overview).

## When not to embed

If the program is standalone, the CLI is simpler:
[running on the CLI](/guides/running-on-the-cli). If the host is Gleam,
see [embedding in Gleam](/guides/embedding-eyg-in-gleam-programs).
