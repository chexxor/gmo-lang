# Change C plan — type-checker integration for externs

Date: 2026-12-14 · Status: plan (not started). Scope: what a type-checker
integration for `extern` declarations must do, in which order, and what
evidence decides each step. Companion to [`PROPOSAL.md`](./PROPOSAL.md) §4,
[`v6/ASSESSMENT.md`](./v6/ASSESSMENT.md) and [`v7/README.md`](./v7/README.md)
(the first spike, which produced the evidence below).

Conventions: **[FACT]** verified against code/behavior with a command ·
**[INFERENCE]** our reasoning · **[OPEN]** unresolved.

## 1. Where the work stands

- **Change A (merged, `chexxor` @ `b56bc0e0`):** `extern <name> : <type>`
  parses to a Vacant binding plus a declaration table (name, ascription
  text). The table is runtime data — a record value — not a checker input.
  **[FACT]**
- **Change B (implemented, `feat/externs-link`):** the loader checks
  coverage (every extern answered, else `link error: undefined symbol: X`),
  checks shape *structurally* (function ascription ↔ callable answer), and
  fills at IR level. Full ascription checking is deliberately deferred here.
  **[FACT]**
- **v6 **[FACT]**:** EYG's real type system checks answers through use-site
  inference — `!string_append(g({}), ...)` forces `g : (Unit) -> String`;
  `eyg check` rejects wrong-shaped and wrong-arity answers (exit 1) and
  accepts well-shaped ones (exit 0).
- **v7 (this branch) **[FACT]**:** on source shaped by the real extern syntax:
  1. `eyg check service.eyg` → exit 1, `code incomplete` — the checker
     (`error.Todo` in
     `packages/gleam_analysis/src/eyg/analysis/type_/binding/debug.gleam`)
     treats every Vacant binding as unfinished code. A module that declares
     externs cannot be checked at all today.
  2. Fill-then-check works: with answers substituted, `eyg check` accepts
     the well-shaped module (exit 0) and rejects wrong-result (exit 1) and
     wrong-arity (exit 1) answers.
  3. Checking is use-site-bound: an extern with no use site in the checked
     source is not constrained (a wrong-arity answer checks clean when its
     consumer is removed).
  4. The arity error message leaks internal representation
     (`(? <?>) -> Integer`); it does not name the extern or its ascription.

## 2. What Change C must deliver

At link time, every extern answer is checked against its ascription by the
real type system, and a module that declares externs can be checked on its
own — before answers exist. Concretely, the user-visible verdicts:

1. `eyg check <module-with-externs>` succeeds (exit 0) when the module is
   otherwise well-typed; the externs are declared holes, not unfinished code.
2. An answer of the wrong shape or wrong arity is refused **at link time**
   with a message that names the extern and its ascription — not only where
   a use site happens to fix the type, and not with leaked offsets.
3. The declaration table becomes readable by the checker, so coverage and
   ascription checking stop depending on the module body's use sites.

## 3. Two routes, and what each closes

**Route F — fill-then-check** (demonstrated by v7). Substitute the answers
for the Vacant bindings (source level as the spike does, or IR level as
Change B's fill does) and run the existing checker over the filled module.

- Closes: wrong-shape and wrong-arity answers *where the module body uses
  the extern* — which, for a module that runs, is always. **[INFERENCE]**
- Does not close: checking an unfilled module (verdict 1 above); an extern
  the body never uses; error-message quality (verdict 2's wording).
- Cost: no checker change; the loader gains a "check the filled IR" step.
  Whether the checker can run over a *filled IR node* (rather than source)
  is **[OPEN]** — v7 filled at source level; Change B fills at IR level.

**Route N — checker-native externs.** Teach analysis that a Vacant binding
with a declaration-table entry is a *declared hole* of the ascribed type:
checkable, and a constraint source for answers passed to it.

- Closes: all three verdicts. The ascription text becomes a type the
  checker reads (parsing the minimal ascription grammar — name or
  parenthesised type with `->` chains — is a parser-side concern, already
  normalised by Change A). **[INFERENCE]**
- Does not require new IR nodes: the declaration table already exists
  (Change A), and a declared hole is a Vacant binding the checker interprets
  differently. The constraint "IR-preserving where possible"
  (`AGENTS.md`) is satisfiable. **[INFERENCE]**
- Cost: a real change in `packages/gleam_analysis` — the Vacant/Todo
  verdict, the binding's type from the table, and answer checking against
  it. This is the larger half of Change C and needs its own design pass
  before code.

**Recommendation:** ship Route F's loader step first (cheap, immediately
useful: link-time checking for modules that run), then Route N as the
complete fix. Route F is not a dead end if Route N lands — the filled-IR
check becomes the loader's belt-and-braces pass.

## 4. Milestones

Each milestone names the evidence that decides it.

- **C0 — design pass (no code).** Where the declaration table enters
  analysis: as a side input to the module's binding pass, or as types on
  the Vacant bindings themselves. Decide whether the checker reads the
  ascription grammar directly or a parsed type. Evidence: a written decision
  in `notes/` (trade-off the code does not show) before any analysis diff.
- **C1 — checkable extern modules.** `eyg check` on a module with externs
  exits 0 when otherwise well-typed; the `code incomplete` verdict no longer
  fires for declared holes. Evidence: a test in `packages/gleam_analysis`
  (or the parser/CLI suite where the verdict is produced) that fails on
  `feat/externs-link` and passes after; `spike/module-as-lambda/v7/service.eyg`
  checks clean.
- **C2 — ascription-directed answer checking.** Answers are checked against
  the declared type, not only where a use site fixes it. Evidence: a
  wrong-shaped answer for an *unused* extern is refused (v7's caveat 3, as
  a failing-then-passing test); wrong arity named with the extern and its
  ascription (verdict 2).
- **C3 — loader integration.** `loam/link` gains the check step: before
  fill, answers are checked against the declaration table; the structural
  shape check is upgraded to ascription checking; refusal wording stays the
  loader's (`link error: ...`). Evidence: the EYG-level tests in
  `packages/loam/test/loam/link_test.gleam` extended — a wrong-shaped answer
  refused at plan time for a reason richer than "not callable"; the guide
  page `guides/extern.md` status section updated in the same commit.
- **C4 — message quality.** Link-time rejections name the extern, its
  ascription, and the answer's position; the leaked-offset arity message is
  replaced. Evidence: `guides/reading_error_messages.md` family updated or
  a new family pinned by its guide test, if the message shape changes.

Out of scope for the first iteration (stated so they are not accidentally
scope-crept): per-answer effect profiles (v6 gap 4), polymorphic/higher-rank
dependencies (v6 gap 5), standalone ascription syntax on arbitrary bindings
(the extern ascription grammar suffices), separate-compilation workflows
(SURVEY.md §3 — a later consumer of the table, not this change).

## 5. Risks and open questions

- **[OPEN]** Can the checker consume a filled IR node (Route F at IR level),
  or must it run over source? Decide in C0 by reading how `eyg check` enters
  analysis. If IR-level checking is not possible, Route F's loader step
  checks at source level or is dropped in favour of Route N alone.
- **[OPEN]** Does the ascription grammar (`(Unit) -> String`, `Int`,
  parenthesised chains) parse to a type the analysis can consume as-is, or
  does it need a translation layer? Change A normalised it as text; the
  checker needs structure.
- **Risk — the table is runtime data.** Making the checker read it must not
  make the *value* semantics depend on the checker; the declaration table
  stays a record the module can inspect. **[INFERENCE]**
- **Risk — Todo verdicts elsewhere.** `error.Todo` may be produced in more
  than one place (binding debug is one); C1 must sweep for them, or the fix
  will be partial. Evidence: a grep of `Todo` producers recorded in the C1
  commit message.

## 6. What the first spike (v7) already proves

The spike branch `feat/extern-check` carries `spike/module-as-lambda/v7/`:
the gap (verdict 1), the fill-then-check approach (verdicts 2–4 of §1), the
use-site caveat, and the message-quality caveat — each with the command that
reproduces it, and `test.eyg` pinning that a filled module behaves, not just
checks. C0 starts from this evidence, not from a blank page.