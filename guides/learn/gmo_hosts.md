---
name: GMO on its hosts
description: The reference shallow syntax over EYG-IR on each host — what stays the same as EYG, and what GMO adds at the boundary.
languages: GMO
group: Hosts
order: 50
---

# GMO on its hosts

GMO is a shallow surface syntax over EYG-IR, kept compatible with EYG's
IR on purpose. That means a GMO program meets a host exactly the way an
EYG program does: GMO syntax parses to IR, the host runs the IR, and
effects are the only way out. Macros and class dictionaries are resolved
before the IR reaches a host, so hosts never see GMO-specific constructs.

| Host | How GMO runs there | Getting started |
| --- | --- | --- |
| CLI | the GMO toolchain's `run` / `eval` / `script` | [running on the CLI](/guides/running-on-the-cli) |
| Gleam | embedded as a scripting language | [embedding in Gleam](/guides/embedding-eyg-in-gleam-programs) |
| Erlang | embedded as a scripting language | [embedding in Erlang](/guides/embedding-eyg-in-erlang-programs) |

## Effects per host

Because hosts consume IR, the effect surface is the same as for EYG: the
CLI's gated filesystem, fetch, environment, clock, randomness, exit and
standard output; embedded hosts answer exactly the effects the
embedding declares. A GMO feature that needs a new IR node would break
every EYG tool that reads GMO output — new capability arrives as an
effect, a macro or a class dictionary, never as new IR semantics. See
[GMO and EYG](/guides/gmo-and-eyg) for the rule behind that.

## Extending the connection

- **Add an effect** and answer it host-side, or intercept it with
  `Handle`.
- **Declare an extern** for link-time host answers. See
  [externs and link](/guides/externs-and-link).
- **Use the foreign boundary** for direct host-language calls. See
  [the FFI overview](/guides/ffi-overview).
- On the CLI, **change the policy module** to govern what may be
  performed.

See [hosts and runtimes](/guides/hosts-and-runtimes) for the same pattern
from the host's point of view.
