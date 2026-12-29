---
id: macros-via-packets
type: adr
owner: delegate
status: proposed
verified_at: 2026-12-29
verify: "grep -q 'baguqeera4tudlyru7eczptynct3g6rnn7poeu72oqkoe5db7vpaucqsqte6q' docs/world/proposed/macros-via-packets.md && grep -q 'missing variable' docs/world/proposed/macros-via-packets.md && grep -q 'fetch_macro_transformers' docs/world/proposed/macros-via-packets.md && grep -q 'Gap A' docs/world/proposed/macros-via-packets.md && grep -q 'M1' docs/world/proposed/macros-via-packets.md && dist/gmo script eyg_packages/pantry/records_macros.gmo"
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
end. A transformer module *can* be shared through the
packet/CID system and expanded by a consumer, but only if
every transformer body is self-contained: a transformer
that calls a helper in the same module fails at check
time, and an upstream binary (no expansion phase) fails
confusingly. This page records the experiment, the gaps,
and the plan. M1–M5 are implemented; see the milestone
table and the M4 decision below.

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
gmo eval consumer2.eyg  # => 36 (macros always on in gmo)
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
gmo eval consumer.eyg
# => error: transformer `field_get` does not check: missing variable 'str_value'
```

Fixed by M1: the home module's spine now travels with its
transformers. Defining the helper in the *consumer* does not rescue it
(`error: function expected got: {}` at the call), and under the
upstream binary even the self-contained import fails the same way
(there is no expansion phase, and `--macros` no longer exists):

```sh
eyg eval consumer2.eyg
# => error: function expected got: {}
#     in consumer2.eyg:2: 2 | let get_age = field_get("age")
```

## Gaps

### Gap A (verified, high — fixed by M1): imported transformers lose their module's helpers

`fetch_macro_transformers` used to keep only transformer lets,
discarding the stripped tree, and `expand_transformers`
prepended imported bindings before the consumer's spine — so
an imported transformer could never see a sibling helper.
M1 fixed this: `collect_transformers` returns the home
module's spine as ordered entries, carried with the
transformers (`opt_in.gleam`), so a helper above its
transformer checks and evaluates.

### Gap B (verified, medium): no guidance from name record to macro import

`eyg packet resolve` / `packet procure` land modules in the
store, but macro import is by bare CID (`#<cid>`); no doc or
command connects a release token (`v1=<cid>`) to the import
form, and `@name` imports are refused for macros
(`opt_in.gleam:455-469`). A stranger still extracts the CID by
hand.

### Gap C (verified, low — resolved by flag removal): misleading failure mode

Historically, without `--macros`, well-formed transformer definitions
were stripped and the import let was left as the module's final
expression (`{}`), so the call failed with "function expected
got: {}" instead of naming the missing flag. The flag no longer
exists: the gmo binary always expands, and the upstream binary
never does, so the failure mode is now simply the upstream plain-IR
reading — see `examples/macros/interop.sh`.

### Gap D (resolved by M4): publish path does not strip transformers

The hub gate ran `infer.pure()` on the raw source, so
transformer modules failed the gate (or, worse, passed as
plain records). Decision (M4, 2026-12-28): strip before
gate — see the M4 decision section; implemented in
`controller.gleam`'s `checked_view`, verified against a
local hub.

### Gap E (verified, low): pure-transformer modules need a dummy final expression

`eyg bundle` rejects a module ending in a `let`:

```text
error: unexpected end of input
hint: program must end with valid expression
```

Appending `{}` fixed it. Transformer-only modules should not
need a throwaway expression.

### Gap F (implemented 2026-12-28): relative imports carry transformers

`macro_imports` collects top-level `let name = Reference(..)`
bindings; `Relative` imports are now resolved from the
importing file's directory, their transformers (and nested
relative imports, cycle-guarded) collected for expansion,
while the import itself stays an ordinary module import for
the runtime. Covered by `imported_transformer_test.gleam`.

## What already works (do not regress)

- Transformers survive bundle → store → CID import →
  expansion in the gmo binary; `effects: []` is validated
  (`macro_/expand.gleam:144-160`); named (`@package`)
  imports are refused by name, never fetched unverified.
- Local packet records sign, verify, and chain without a
  directory (`packet init` / `packet show`, verified).

## Initial plan

Milestones, in dependency order. M1–M3 are quick fixes once
the design in M4 is settled; M4 is the only one needing an
operator decision.

| # | Milestone | Scope | Depends on | Acceptance check |
| --- | --- | --- | --- | --- |
| M1 | Preserve sibling helpers for imported transformers | `fetch_macro_transformers` returns the stripped module's preceding lets alongside its transformers; `expand_transformers` checks imported transformers against those lets (in module order), not against the consumer's spine | — | ✅ Done 2026-12-28: helper-dependent experiment prints `36`; `macros_guide_test` passes |
| M2 | Name the flag in the flag-off error | When a stripped transformer/import let is called and `--macros` is off, report "requires --macros" instead of "function expected got: {}" | — | ⚠️ Superseded 2026-12-28 by goal my7qmqgj-sczxlb: the flag was removed; gmo always expands, upstream never does |
| M3 | Bundle accepts transformer-only modules | `eyg bundle` accepts a module whose spine is only transformer lets | — | ✅ Done 2026-12-28: `field_get.eyg` bundles without a trailing `{}`; `eyg share` parses transformer-only modules (block-parse fallback) |
| M4 | Operator decision: macro modules on the hub | Decide whether `eyg publish` + hub gate accept transformer lets (strip before gate, or gate the lambda body only), and whether the record tier should expose CIDs for macro imports | operator | ✅ Decided and implemented 2026-12-28: strip before gate in `hub/.../controller.gleam` (`checked_view`); macro imports stay bare `#cid` only; all 7 `examples/macros/*.gmo` publish and fetch back raw against a local hub |
| M5 | Docs for the stranger path | `guides/use/sharing_macros.md`: resolve → extract CID → `#<cid>` import → gmo (always on) | M1, M2 | ✅ Done 2026-12-28: guide verified from scratch in a clean directory |

## M4 decision (2026-12-28)

Operator-approved; recorded here rather than as an ADR (it is
milestone-scoped, not cross-cutting).

1. **Publish path / hub gate: strip before gate.** `eyg publish`
strips transformer lets (the same collection `run`/`check` use)
before the hub gate infers the module; storage keeps the raw
module, so CID-pinned gmo consumers still see the
transformers. Implemented 2026-12-28 in
`languages/gmo/packages/hub/src/hub/modules/controller.gleam`
(`checked_view`), with three refinements: stripped
transformers become arity-matched pass-throughs at fresh
names, macro invocation heads are rewritten onto them
(expansion matches call sites by name before shadowing, so
`add(1, 2)` in `add_macros.gmo` is an invocation, not a
call to the arity-3 core below it), and unreachable
top-level lets are pruned as `gmo check` does. Validation is
replicated locally: the hub resolves `eyg_analysis` from
hex, which does not ship the `macro_` pass. All 7
`examples/macros/*.gmo` publish through a local hub and
fetch back byte-for-byte raw.
2. **Macro imports stay bare `#cid`.** The record tier does not
expose CIDs for macro imports; the stranger path extracts the
CID from a release token by hand (M5,
`guides/use/sharing_macros.md`).
3. **Recorded here, not an ADR.** Promote it if the
strip-before-gate rule ends up binding `publish-local-gate`
or `publish-dialect-parity`.

Out of scope for this plan: Tier 2 hygiene and shipping
transformers inside a single record literal (they are spine
lets by definition, `expand.gleam:58-70`). Making `--macros`
default-on was superseded by removing the flag entirely
(goal my7qmqgj-sczxlb): expansion is always on in gmo.

## Verification performed

- Bundle → store → CID import → expansion: `gmo eval consumer2.eyg` prints `36` (CID `baguqeera4tudlyru7eczptynct3g6rnn7poeu72oqkoe5db7vpaucqsqte6q`).
- Failure modes recorded: helper-dependent home fails with `missing variable 'str_value'`; upstream `eyg` eval fails with `function expected got: {}`.
- `eyg packet init` / `packet show macro_demo` — exit 0, chain verified.
