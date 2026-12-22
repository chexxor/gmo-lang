# Results: the interface-subtyping judgment, five real changes

Measured 2026-12-15, worktree `/home/chexxor/Git/eyg-pkg-mgr` @
`322e1b68`, harness `capture.mjs` + `judgment.mjs` + `measure.mjs`
(rerun: `node spike/iface-subtyping/capture.mjs spike/iface-subtyping/corpus/*.eyg
&& node spike/iface-subtyping/measure.mjs`). Methodology and the harness
trap: `README.md`.

The roadmap's instruction (review §4, quoted in M2-escalations §6):
*implement `iface(A) ⊑ iface(B)` for five real changes. If row
polymorphism makes it fiddly, **don't build the judgment at all** — the
cheaper alternative: `accepts` is a list of prior interface CIDs the
publisher re-elaborated dependents against and tested, certified by a
`test/v1` attestation per entry.*

## Numbers

| measure | value |
| --- | --- |
| judgment size (judgment.mjs) | 281 lines, pure, no dependencies |
| self-tests | 22, all pass (variance, rows, effects, quantification, tail policies) |
| corpus pairs | 5 + 1 probe |
| corpus types | captured from the REAL checker (gate-built gleam_analysis JS), not hand-typed |
| pairs decided identically under all three tail policies | 4 of 6 (pairs 2, 3, 5, 6) |
| pairs whose verdict depends on the tail policy | 1 (pair 4 — see below) |
| pairs outside the judgment's input domain | 1 (pair 1 — the old side does not parse) |

## The corpus, pair by pair

Types below are the captured, generalized schemes (`?n` = generalized var,
`…` elides). Full JSON: `captured.json`; rules fired per pair:
`measurements.json`.

| pair | change | old type | new type | stuck | wave | conservative | ground truth |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | locate_me record-error → Ok/Error tags (**real**, e786cbe0) | — | `?0 → Ok({city,region,country,ip,loc}) \| Error(String) \| ?79` | n/a | n/a | n/a | old side never typechecked |
| 2 | a new function added | `double : (Integer) → Integer` | + `triple : (Integer) → Integer` | yes | yes | yes | safe (width) |
| 3 | record field added in ARGUMENT position | `label : {a: Integer \| ?4} → String` | `label : {a: Integer, b: Integer \| ?18} → String` | no | no | no | breaking (contravariance) |
| 4 | return union narrowed (Error gone) | `parse_or_fail : ?0 → Ok(Integer) \| Error({}) \| Empty` | `parse_or_fail : ?0 → Ok(Integer) \| ?11` | **stuck** | **yes** | **no** | breaking (matchers) |
| 5 | field renamed in a struct | `greet : {a: Integer, b: String \| ?20} → String` | `greet : {a: Integer, c: String \| ?20} → String` | no | no | no | breaking |
| 6 (probe) | union variant renamed Error → Timeout | `fetch : ?0 → Ok(Integer) \| Error({}) \| Empty` | `fetch : ?0 → Ok(Integer) \| Timeout({}) \| ?39` | no | no | no | breaking (matchers) |

Pair 1, measured not assumed: the real old fence (`git show
e786cbe0^:guides/use/locate_me.md`, fence 0) fails to parse — reason
`InsideOpen` — and the branches it wrote (`location` vs `{error: err}`)
never unified either: the old contract was **not a type**. The change
e786cbe0 landed moved a contract from untypecheckable to typecheckable.
No judgment is needed for that change, and none can fire: the judgment's
input domain is types, and the old side has none.

Pair 4 is the measurement's centre. Old code that matched `Error`
exhaustively breaks under the new interface, yet:

- **wave** (optimistic tail policy) says **yes — safe**. Wrong, silently.
- **stuck** (strict) refuses: the new row's open tail against the old
  closed row is not decided. Honest, but a publisher asking "is this
  upgrade safe?" gets no answer to a common question.
- **conservative** says **no** — correct, but only via a rule that had to
  be invented for it, and that rule is asymmetric: for records, an old
  open row against a new closed row is also no (the old row may demand
  fields the new one lacks); for unions and effects it is yes (the new
  narrower row still fits). The asymmetry is not derivable from the ADT —
  it is a judgement call per constructor.

## The fiddliness inventory (what "fiddly" counted)

1. **Open rows are everywhere.** 5 of 6 captured interfaces carry an open
   tail (`Select` and every tag constructor leave one: `tag(l)` is
   `?0 → l(?0) | ?tail`, contextual.gleam `tag()`). The strict judgment is
   stuck on pair 4's tail; the optimistic one is wrong on it.
2. **Records and unions take opposite width directions.** A wider record
   is a subtype (it has everything demanded); a wider union is a supertype
   (it can produce what was not promised). Two row rules, one function,
   `kind` parameter — and the conservative tail policy diverges by kind
   again (inventory item 1).
3. **Quantification is first-cut only.** Var(#(True, i)) vs Var(#(False, i))
   vs Var(i) are matched rigidly, one-way, by captured key. It worked on
   all six pairs — but the cross-module key correspondence (`?0` here is
   `?0` there) is coincidence of binding indices, not a proof. Full
   second-order subtyping (instantiating B's universals) is the deeper
   machinery the review called the 6-week part.
4. **Effect rows measured synthetically only.** The corpus is pure
   (every `eff` = Empty); the three effect self-tests cover the subset
   direction and component-wise payloads, but no corpus module carries a
   real EffectExtend row — that needs `perform`/`handle` syntax plus an
   effect table in the harness. Unmeasured against real types.
5. **The judgment is blind to dependents.** Pair 4's wave answer is wrong
   because old code *matches* `Error` exhaustively; the signature alone
   cannot see that. No signature-level judgment can fix this — it is the
   argument for evidence ("demonstrates rather than decides") over lattice
   ("decides").
6. **The input does not exist yet.** The IR has no type-expression node
   (`tree.gleam` Expression has no Type constructor; zero typeExpr hits in
   gleam_ir/gleam_analysis src). The interface block's
   `exports: name → typeExpr CID` needs a type serialization that would be
   new — an adding-an-ir-node or separate-format decision riding with the
   interface-block pick. Part of why the 2-wk estimate is "wrong in kind".

## Verdict (the roadmap's own threshold)

**Row polymorphism makes it fiddly => do not build the judgment; ship set
membership (version B).**

The judgment was built and it works — 22 self-tests, 5 of 6 corpus pairs
decided correctly under at least one policy, the sixth outside its domain
— but the threshold is the roadmap's, not the spike's, and it is met on
three counts:

- the one realistic pair that exposes the judgment's limit (pair 4)
  decides differently under three reasonable tail policies, one of them
  silently wrong;
- fixing the wrong policy costs asymmetric per-constructor rules (the
  fiddliness compounds, it does not resolve);
- the judgment's input (a type serialization in the IR) does not exist,
  so version A also carries an infrastructure decision version B does not.

Version B — `accepts` as a list of prior interface CIDs the publisher
re-elaborated dependents against and tested, certified by a `test/v1`
attestation per entry; `eyg upgrade` proposes the newest release whose
`accepts` contains yours *and* carries a test attestation — avoids every
inventory item: it decides by demonstration, costs a day, and its promise
is checkable because it is signed evidence, not a lattice claim.

**Recommendation to the operator: version B.** Version A stays in this
spike as the reference implementation; if a judgment is ever wanted
alongside B, the conservative tail policy plus rigid quantification is
the starting point, but the pair-4 wave answer shows the judgment can
never be the *sole* gate — and once test evidence is required anyway,
B is strictly simpler.

## What would change the verdict

- A corpus of pairs where the conservative policy is wrong (it was right
  on all six here) — the inventory would move from "fiddly" to "broken".
- Real effect-row types in the corpus (inventory item 4) deciding
  cleanly — the effect machinery is the least-measured part.
- An IR type-expression node landing anyway (for the interface block or
  another feature) — inventory item 6 then costs nothing and version A
  gets cheaper; the tail-policy question (item 1) still stands.