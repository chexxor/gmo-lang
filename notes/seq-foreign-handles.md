---
name: seq-foreign-handles
description: Foreign handles design — how host codata reaches compiled JS without a new IR node.
date: 2026-12-29
---

Foreign handles (`foreign` + `host` declarations) were built with no
new IR nodes, effects or compiler changes:

- The checker rewrites a host name to the free variable
  `__seq_host` (`Var` inference and the bare-name `CtorLit` case), so
  `Host.method` lowers to an ordinary `ir.get`.
- The EYG compiler's alpha pass turns free variables into
  `$undefined_variable("...")` breaks, so `emit_js` post-processes the
  emitted text for programs declaring a host, rewriting
  `$undefined_variable("__seq_host")` to `globalThis.__seq_host`.
  This is the one compiler concession; `emits_global_this_seq_host_test`
  pins both the rewrite and the absence of the break.
- Rejected alternatives: a new IR node (escalation trigger), a
  `Builtin("__seq_host")` (render_builtin has no identity fallthrough,
  and the foreign-function mechanism is for functions, not records),
  threading host names into `lower` (the checker rewrite makes the
  base already `__seq_host`).

Consequences: `seq run`/`eval` cannot execute programs with host
declarations (the interpreter has no `__seq_host` binding); the
backend is the JS one only, per the goal boundary. Host method names
are unique across all `host` declarations because all methods
flatten onto the single record.
