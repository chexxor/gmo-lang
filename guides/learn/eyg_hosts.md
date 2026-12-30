---
name: EYG on its hosts
description: How EYG's text front end meets each host — CLI, Gleam, Erlang — and what to do when a host cannot do what a program needs.
languages: EYG
group: Hosts
order: 40
---

# EYG on its hosts

EYG's curly-brace text is one front end for EYG-IR. On every host the
experience is the same underneath: text parses to IR, the host runs the
IR, and effects are the only way out. What changes is which effects the
host answers and how the program reaches it.

| Host | How EYG runs there | Getting started |
| --- | --- | --- |
| CLI | `eyg run` / `eyg eval` / `eyg script` | [running on the CLI](/guides/running-on-the-cli) |
| Gleam | embedded as a scripting language | [embedding in Gleam](/guides/embedding-eyg-in-gleam-programs) |
| Erlang | embedded as a scripting language | [embedding in Erlang](/guides/embedding-eyg-in-erlang-programs) |

## Effects per host

The CLI implements the broadest surface: filesystem, fetch, environment,
clock, randomness, exit and standard output, all gated by a policy
module. Embedded hosts implement the effects the embedding declares; an
effect a host does not implement fails the program rather than leaking
to the machine. The CLI surface is documented in the
[CLI effects reference](/guides/cli-effects-reference).

## Extending the connection

When a host cannot do what a program needs, extend the boundary, not the
language:

- **Add an effect.** Declare it in the program with `Perform` and answer
  it host-side; intercept it program-side with `Handle`.
- **Declare an extern.** Let the loader supply a host answer at link
  time. See [externs and link](/guides/externs-and-link).
- **Use the foreign boundary** for direct host-language calls. See
  [the FFI overview](/guides/ffi-overview).
- On the CLI, **change the policy module** to govern what may be
  performed, without touching the program.

See [hosts and runtimes](/guides/hosts-and-runtimes) for the same pattern
from the host's point of view, and
[the EYG overview](/guides/eyg-overview) for the language itself.
