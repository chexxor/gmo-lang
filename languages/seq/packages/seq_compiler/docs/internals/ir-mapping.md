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
| `let x[: T] = e` newline `body` | `Let("x", e, body)` |
| `(params)[: Ret] -> { body }` | a one-argument-at-a-time function value |
| `if c then a else b` | `Case` on the `True` tag |
| record literal / select / spread | `Empty` / `Extend` / `Select`; spread folds the base record's fields under the listed ones |
| data constructor `Some(x)` | `Apply(Tag("Some"), x)` |
| `match` on data | `Apply(Match(...), scrutinee)` |
| codata literal | record of functions; zero-arg methods take a dummy `Unit` arg (call-by-name), and call sites on a known codata type pass the dummy `Empty` argument so arity agrees |
| `with c: T = handler do body` | `Let("c", handler, body)` |
| macro call | expanded text, hygienically renamed |
| infix operator `a op b` (`let infixl N op = f`) | `Apply(Var(op), [a, b])` — an ordinary application; the parser precedence-climbs over user-declared operators |
| builtin `!name(args)` | a plain builtin application (`int_add`, `string_append`, `equal`, ...) |
| list literal `[a, ..rest]` | nested `Cons`/`Nil` data applications |
| host method `Host.m` | field access on the `__seq_host` record the host installs (rewritten by the checker; `seq js` emits `globalThis.__seq_host`) |

Examples are compiled and round-tripped through `dag_json` by the
test suite.
