---
id: macros-via-packets
type: adr
owner: delegate
status: proposed
verified_at: 2026-12-28
verify: "grep -q 'baguqeera4tudlyru7eczptynct3g6rnn7poeu72oqkoe5db7vpaucqsqte6q' docs/world/proposed/macros-via-packets.md && grep -q 'missing variable' docs/world/proposed/macros-via-packets.md && grep -q 'fetch_macro_transformers' docs/world/proposed/macros-via-packets.md && grep -q 'Gap A' docs/world/proposed/macros-via-packets.md && grep -q 'M1' docs/world/proposed/macros-via-packets.md && eyg --macros eval examples/macros/record_ops_macros.eyg | grep -q 'x: 1'"
confidence: medium
sources: [languages/gmo/packages/gleam_cli/src/eyg/cli/internal/opt_in.gleam, languages/gmo/packages/gleam_cli/src/eyg/cli/internal/macro_expand.gleam, languages/gmo/packages/gleam_analysis/src/eyg/analysis/macro_/expand.gleam, languages/gmo/packages/gleam_cli/src/eyg/cli/share.gleam, languages/gmo/packages/hub/src/hub/modules/controller.gleam, guides/use/macros.md, guides/use/publishing_modules.md]
supersedes: null
superseded_by: null
---

# Sharing transformer macros via the packet system

## Why

Transformers are the one language feature whose only
supported sharing route is a CID-pinned import, yet no
document states whether that route actually works end to
end. This page exists because  a transformer module *can* be shared
through the packet/CID system and expanded by a consumer, but only if
every transformer body is self-contained. A transformer that calls a
helper defined in the same module fails at check time, and the
failure mode for a consumer without `--macros` is a confusing
runtime error. This page records the experiment, the gaps, and an
initial plan. M1, M2, M3 and M5 are implemented (see the
milestone table below); M4's decision is recorded in the M4 decision
section, with its implementation still a follow-up.

## The experiment

Local and offline only: no hub, no directory, no network. A
transformer module was bundled with `eyg bundle`, landed in the
local block store with `eyg add`, and consumed with a
CID-pinned import (`let field_get = #<cid>`), exactly the form
`macro_imports` collects (`languages/gmo/packages/gleam_cli/src/eyg/cli/internal/opt_in.gleam:361-378`).

### What works

A self-contained transformer (label extraction inlined in the
lambda, not a sibling helper) bundles, lands, and expands —
one transformer let plus a trailing `{}` (see Gap E), imported
by bare CID:

```sh
eyg bundle --entry field_get_selfcontained.eyg --out field_get_selfcontained.eygpkg  # => baguqeera4tudlyru7eczptynct3g6rnn7poeu72oqkoe5db7vpaucqsqte6q
eyg add field_get_selfcontained.eygpkg --as field_get_sc
# consumer2.eyg: let field_get = #<cid>; let get_age = field_get("age"); get_age({name: "Ada", age: 36})
eyg --macros eval consumer2.eyg  # => 36
```

The record tier works locally too: `eyg packet init macro_demo
--key personal --release v1=<cid>` created a signed record
(seq 1, verified by `packet show`). Resolution reads the block
store by CID (`fetch_macro_transformers`), not the name record.

### What fails

The same module with the helper as a sibling top-level `let`
(the form every repo example uses) fails at check time:

```sh
eyg bundle --entry field_get.eyg --out field_get.eygpkg; eyg add field_get.eygpkg --as field_get
eyg --macros eval consumer.eyg
# => error: transformer `field_get` does not check: missing variable 'str_value'
```

Fixed by M1: the home module's spine now travels with its
transformers. Defining the helper in the *consumer* does not rescue it
(`error: function expected got: {}` at the call), and without
`--macros` even the self-contained import fails the same way:

```sh
eyg eval consumer2.eyg
# => error: function expected got: {}
#     in consumer2.eyg:2: 2 | let get_age = field_get("age")
```

## Gaps

### Gap A (verified, high — fixed by M1): imported transformers lose their module's helpers

`fetch_macro_transformers` used to decode the published module
and keep only the transformer lets, discarding the stripped
tree. Then `expand_transformers` prepended imported bindings
*before* the consumer's spine (`macro_expand.gleam:125`), and
`check_all` checked each transformer against the lets
preceding it (`macro_expand.gleam:251-272`). An imported
transformer could therefore never see a sibling helper in its
own module. M1 fixed this: `collect_transformers` now returns
the home module's spine as ordered entries, and
`fetch_macro_transformers` carries them with the transformers
(`opt_in.gleam:507-514`), so a helper written above its
transformer checks and evaluates.

### Gap B (verified, medium): no guidance from name record to macro import

`eyg packet resolve` / `packet procure` land modules in the
store, but macro import is by bare CID (`#<cid>`); no doc or
command connects a release token (`v1=<cid>`) to the import
form, and `@name` imports are refused for macros
(`opt_in.gleam:455-469`). A stranger still extracts the CID by
hand.

### Gap C (verified, low): flag-off failure mode is misleading

Without `--macros`, well-formed transformer definitions are
stripped and the import let is left as the module's final
expression (`{}`), so the call fails with "function expected
got: {}" instead of naming the missing flag. `with_macros`
(`opt_in.gleam:61-88`) strips in both modes by design, but
nothing warns.

### Gap D (code-read, medium): publish path does not strip transformers

`eyg publish` parses with `parse_module` (`share.gleam:42`),
which falls back to the block parse for let-only spines, and
never strips transformers before upload; the hub gate runs
`infer.pure()` on the raw source
(`languages/gmo/packages/hub/src/hub/modules/controller.gleam:105-119`).
A `{transformer: ..., effects: []}` record is a valid record
value, so the gate *probably* passes, but this was not verified
against a real hub (no grant on this host). If the gate rejects
transformer modules, macro sharing dies at publish, before any
of the above matters.

Decision (M4, 2026-12-28): strip before gate — see the M4 decision section.

### Gap E (verified, low): pure-transformer modules need a dummy final expression

`eyg bundle` rejects a module ending in a `let`:

```text
error: unexpected end of input
hint: program must end with valid expression
```

Appending `{}` fixed it. Transformer-only modules should not
need a throwaway expression.

### Gap F (by design, recorded): path imports never carry transformers

`macro_imports` collects only top-level `let name =
Reference(..)` bindings; a `Relative` import is skipped as an
ordinary module import (`opt_in.gleam:455-459`). Local macro
sharing means inlining (`examples/macros/*`); CID-pinning is
the only supported route, but the boundary is invisible until
it bites.

## What already works (do not regress)

- Self-contained transformers survive bundle → store → CID
  import → expansion under `--macros` (evidence above).
- `effects: []` is validated for collected transformers
  (`macro_/expand.gleam:144-160`).
- Named (`@package`) imports are refused by name, never fetched
  unverified (`opt_in.gleam:455-469`).
- Local packet records sign, verify, and chain without a
  directory (`packet init` / `packet show`, verified).

## Initial plan

Milestones, in dependency order. M1–M3 are quick fixes once
the design in M4 is settled; M4 is the only one needing an
operator decision. No milestone touches the hub gate until M4
decides whether macro modules are publishable at all.

| # | Milestone | Scope | Depends on | Acceptance check |
| --- | --- | --- | --- | --- |
| M1 | Preserve sibling helpers for imported transformers | `fetch_macro_transformers` returns the stripped module's preceding lets alongside its transformers; `expand_transformers` checks imported transformers against those lets (in module order), not against the consumer's spine | — | ✅ Done 2026-12-28: helper-dependent experiment prints `36`; `macros_guide_test` passes |
| M2 | Name the flag in the flag-off error | When a stripped transformer/import let is called and `--macros` is off, report "requires --macros" instead of "function expected got: {}" | — | ✅ Done 2026-12-28: flag-off errors name `--macros` (local and imported) |
| M3 | Bundle accepts transformer-only modules | `eyg bundle` accepts a module whose spine is only transformer lets, emitting a module whose root is the transformer set | — | ✅ Done 2026-12-28: `field_get.eyg` bundles without a trailing `{}`. `eyg share` parses transformer-only modules (block-parse fallback) but the hub gate still rejects Vacant-tailed modules until M4's strip-before-gate implementation lands |
| M4 | Operator decision: macro modules on the hub | Decide whether `eyg publish` + hub gate accept transformer lets (strip before gate, or gate the lambda body only), and whether the record tier should expose CIDs for macro imports | operator | ✅ Decided 2026-12-28: strip before gate; macro imports stay bare `#cid` only. Implementation is a follow-up; no hub-path code changed yet |
| M5 | Docs for the stranger path | `guides/use/sharing_macros.md`: resolve → extract CID → `#<cid>` import → `--macros` | M1, M2 | ✅ Done 2026-12-28: guide verified from scratch in a clean directory |

## M4 decision (2026-12-28)

Operator-approved; recorded here rather than as an ADR (it is
milestone-scoped, not cross-cutting).

1. **Publish path / hub gate: strip before gate.** `eyg publish`
strips transformer lets (the same collection `run`/`check` use
under `--macros`) before the hub gate infers the module, so the
gate sees the flag-off view. Publishing stores the raw module
intact, so CID-pinned `--macros` consumers still see the
transformers. Not yet implemented — the follow-up this unblocks.
2. **Macro imports stay bare `#cid`.** The record tier does not
expose CIDs for macro imports; the stranger path extracts the
CID from a release token by hand (M5,
`guides/use/sharing_macros.md`).
3. **Recorded here, not an ADR.** Promote it if the
strip-before-gate rule ends up binding `publish-local-gate`
or `publish-dialect-parity`.

Out of scope for this plan: Tier 2 hygiene, making `--macros`
default-on, and shipping transformers inside a single
record literal (they are spine lets by definition,
`expand.gleam:58-70`).

## Verification performed

- `eyg bundle --entry field_get_selfcontained.eyg --out field_get_selfcontained.eygpkg` then `eyg add field_get_selfcontained.eygpkg --as field_get_sc` — exit 0; CID `baguqeera4tudlyru7eczptynct3g6rnn7poeu72oqkoe5db7vpaucqsqte6q`.
- `eyg --macros eval consumer2.eyg` — exit 0, output `36`.
- `eyg --macros eval consumer.eyg` (helper-dependent) — exit 1, `transformer \`field_get\` does not check: missing variable 'str_value'`.
- `eyg --macros eval consumer3.eyg` (helper in consumer) and `eyg eval consumer2.eyg` (flag off) — exit 1, `function expected got: {}`.
- `eyg packet init macro_demo --key personal --release v1=<cid>` and `eyg packet show macro_demo` — exit 0, chain verified.
- `node pi-simple-world-model/bin/world_lint.mjs` and `world_verify.mjs docs/world/proposed/macros-via-packets.md` — exit 0.
