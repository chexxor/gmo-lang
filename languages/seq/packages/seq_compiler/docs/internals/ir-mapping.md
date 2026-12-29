---
name: seq to EYG-IR mapping
description: What each seq construct lowers to in the EYG intermediate representation.
group: Semantics
order: 610
languages: SEQ
---
# seq → EYG-IR mapping

to know what a compiled program looks like
without reading `seq/lower.gleam`. All mappings use existing EYG-IR
nodes; `seq` introduces none.

| seq construct | EYG-IR |
| --- | --- |
| `let x: T = e; body` | `Let("x", e, body)` |
| `if c then a else b` | `Case` on the `True` tag |
| record literal / select | `Empty` / `Extend` / `Select` |
| data constructor `Some(x)` | `Apply(Tag("Some"), x)` |
| `case` on data | `Apply(Match(...), scrutinee)` |
| codata literal | record of functions; zero-arg methods take a dummy `Unit` arg (call-by-name), and call sites on a known codata type pass the dummy `Empty` argument so arity agrees |
| `with c: T = handler do body` | `Let("c", handler, body)` |
| macro call | expanded text, hygienically renamed |
| binary operators `+ - * <>` | dictionary method calls — a record of builtins for primitive instances, a `let`-bound codata literal for user instances; `<` and `==` are plain builtin applications (`int_compare`, `equal`) |
| host method `Host.m` | field access on the `__seq_host` record the host installs (rewritten by the checker; `seq js` emits `globalThis.__seq_host`) |

Examples are compiled and round-tripped through `dag_json` in
`test/seq/examples_test.gleam`; structural assertions live in
`test/seq/pipeline_test.gleam`.
