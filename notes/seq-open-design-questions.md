---
name: seq-open-design-questions
description: Walkthrough of three open SEQ design questions — zero-argument class methods, bindings for host declarations, and class superclasses — with options, trade-offs and recommendations. Sections 2 and 3 implemented 2026-12-30; section 1 remains deferred.
date: 2026-12-29
---

# Open design questions (decision walkthrough)

Three design decisions were deferred when codata-dictionary
polymorphism and foreign handles shipped (see
`notes/seq-dictionaries.md` and `notes/seq-foreign-handles.md`).
Each section states the motivation, the realistic options, the
trade-offs, and a recommendation. Sections 2 and 3 were approved
and implemented on 2026-12-30; section 1 stays deferred.

## 1. Zero-argument class methods are unreachable from user code

### Motivation

The prelude classes carry nullary methods — `Monoid.empty`,
`Semiring.zero`/`one`, `Ring.zero`/`one`. They exist in class
shapes and in primitive `BuiltinDict` records, and they are the
only way to name an identity element (`""`, `0`, `1`). But
dictionaries are generated values: the checker binds each instance
under a generated `__inst_<n>` name and rewrites operators into
method calls on it. User code never names a dictionary, so there
is no expression that can call a zero-argument method. The
limitation is documented in `docs/use/classes.md` ("Limitations").

### Options

**A. Status quo — document the limitation.**
Keep nullary methods instance-body-only (in practice, primitive
instances only). Zero cost; the gap is real but small — most
programs name identities via literals (`""`, `0`), not via the
class.

**B. Nullary dispatch through the expected type.**
Treat `empty`, `zero`, `one` as nullary dispatch forms resolved
against the *expected* type at a checked position (`let x: Str =
empty`). The checker already checks against expected types in
`let`, `if` branches and case arms, so no new syntax is needed.
Lookup is unambiguous: only `Monoid`, `Semiring` and `Ring` have
nullary methods, and the type picks the instance.
Trade-offs: touches the bidirectional `check` path, not just
`infer`; the forms collide with ordinary identifiers unless they
become keywords or reserved names. Moderate implementation risk,
small user-facing surface.

**C. Type-applied accessors.**
Add syntax like `empty(Str)` / `zero(Int)` resolving to a
dictionary lookup. This mirrors Haskell/PureScript's type
application but SEQ has no other use-site type application, so it
introduces a new syntactic category for three methods. Highest
surface cost for the same reach.

### Recommendation

**A now, B as the planned follow-up.** The gap does not block
any realistic program today (literals cover it), so do not pay
the parser/keyword cost of C or the checker plumbing of B
speculatively. When a real program needs an identity element
through a class, implement B: it reuses the existing
expected-type machinery and keeps one spelling per identity.
Trigger to revisit: a user program that needs `empty`/`zero`/`one`
through dispatch.

## 2. No bindings are generated for `host` declarations

### Motivation

`seq js --bindings <file>` generates uncurried accessors for
`codata`/`data` declarations, so a host importing the bindings and
the compiled program stays in step with the declarations.
`host` declarations are the other side of that contract: the host
must write a plain JavaScript record on `globalThis.__seq_host`
by hand (see `examples/host_foreign.mjs`). The compiler knows
every method name, argument and return type — including which
arguments are foreign handles — and the hand-written record can
silently drift from the declarations (wrong name, wrong arity,
handle passed as a plain value).

### Options

**A. Status quo — hand-written host record.**
The record is plain JavaScript on purpose: the host owns the
runtime behaviour, and the compiler should not pretend to know
it. Zero coupling; drift risk is real but the example harness
shows the shape is small.

**B. Generate a declaration file (`.d.ts` or JSDoc) for
`__seq_host`.**
`--bindings` also emits a typed declaration of the record the
host must provide: method names, curried arities (zero-argument
methods take the dummy argument), and foreign-handle arguments
typed as opaque handles. No runtime code is generated.
Trade-offs: needs a TypeScript-shaped rendering for foreign
handles (they are opaque values, so the declaration is just
`unknown`-like with a nominal marker); adds a second output
artifact. Catches shape drift at host compile time without
coupling the compiler to host runtime decisions.

**C. Generate a stub record that throws.**
Emit `__seq_host` with every method present but raising
"not implemented". Makes a missing implementation fail loudly
instead of as an undefined-function error, but risks being
mistaken for a real implementation and still leaves the host to
replace every body by hand.

### Recommendation — implemented 2026-12-30

**B.** The drift risk is exactly what bindings exist to kill, and
a declaration file kills it without the compiler owning host
runtime behaviour. Foreign-handle arguments should be typed as
opaque nominal handles (not `any`), so a host that passes a
plain object where a handle belongs fails its own type check.
Do not do C: stubs that throw are a worse failure mode than a
missing record, because they look implemented.
Trigger to revisit: the second program with a `host`
declaration (at which point the hand-written shape is proven
worth pinning).

As implemented: `seq js --bindings <file>` also writes
`<file>` with its extension replaced by `.d.ts`
(`seq_compiler/bindings.render_host_dts`, plumbed through
`emit_js.emit_host_dts` and `js_main`). Methods flatten onto
one `SeqHost` interface augmented onto `GlobalThis`, arities
are curried, zero-argument methods take a dummy `void`, and
named types are opaque interfaces branded with a `unique
symbol` computed property. Proven by `renders_host_dts_test`.

## 3. Classes have no superclasses — methods are flattened

### Motivation

`Monoid` and `Ring` carry their superclass methods directly
(`append` in `Monoid`, `add`/`mul`/`zero`/`one` in `Ring`)
because dictionaries are plain codata records with no
inheritance. The flattening costs nothing in the record itself,
but it has a real consequence for instances: lookup is keyed by
the exact `(class, type args)` pair, so declaring
`instance Monoid<Num>` does *not* satisfy `<>`, which dispatches
through `Semigroup`. A type with both behaviours needs two
instance declarations, and a `Monoid` dictionary cannot be used
where a `Semigroup` one is expected. PureScript's Prelude has
real subclassing (`Monoid extends Semigroup`, `Ring extends
Semiring`); SEQ flattened it away for v1.

### Options

**A. Status quo — flattened shapes, exact-match lookup.**
Simple, honest, and the shapes are what they are. Cost: duplicate
instance declarations for common combinations, and no
subsumption at dispatch.

**B. Formal subclassing syntax.**
`class Monoid<T> extends Semigroup<T>` (or a `super` clause on
`codata`). The checker validates that a subclass instance
provides the superclass methods (it already checks against the
full flattened shape) and, crucially, that a subclass dictionary
may serve a superclass position. This is the full PureScript
model: most expressive, but it adds declaration syntax, a
subclass relation table, and instance-completeness rules to a
checker that currently treats every codata declaration
uniformly.

**C. Subsumption at dispatch only.**
Keep flattened shapes (no new syntax). When `dispatch_op`
looks up `(class, type)` and finds nothing, fall back to
instances of known subclasses of that class — `Monoid` for
`Semigroup`, `Semiring`/`Ring` for `Semiring`, `Ring` for
`Semiring`. A single `instance Monoid<Num>` then satisfies both
`<>` and an `empty` call (once question 1 lands). Trade-offs:
the subclass relation lives in one checker table (the two edges
`Monoid <: Semigroup`, `Ring <: Semiring`); the fallback is
deterministic (subclass instances are unique per type, so no
ambiguity); no parser, no shape changes, no new IR. The one
subtlety: a type could declare both a `Semigroup` instance and
a `Monoid` instance with different `append` implementations —
exact match must win over fallback, which is the natural order.

### Recommendation — implemented 2026-12-30

**C, and only C.** Subsumption at dispatch is the one part of
subclassing that changes what programs can express; the syntax
and shape machinery of B buys only documentation value, and
SEQ's classes are compiler-baked anyway (a user-declared class
with the same name already shadows the baked one). Implement
C as a lookup fallback in `dispatch_op` over a small subclass
table in `check.gleam`, with a test that a `Monoid` instance
alone satisfies `<>` and that an exact `Semigroup` instance
wins when both exist. Defer B indefinitely: if user-declared
classes with superclasses are ever wanted, that is a new
feature, not a fix to this one.
Trigger to revisit: a second user type needing both a
subclass and its superclass instance.

As implemented: `dispatch_op` in `seq/check.gleam` tries an
exact `(class, type)` instance first, then the `subclasses`
table (`Semigroup` -> [`Monoid`], `Semiring` -> [`Ring`]), then
the builtin instances. Proven by
`monoid_instance_serves_semigroup_dispatch_test`,
`exact_semigroup_instance_wins_over_monoid_test`,
`ring_instance_serves_semiring_dispatch_test` and the
mutation entry "dropping subclass fallback" in
`scripts/mutation-check-seq.mjs`.

## Cross-cutting

All three recommendations share a shape: prefer a
checker-local or codegen-local change over new surface syntax.
SEQ's surface is deliberately small; the compiler already knows
the information each question is about (expected types, host
declarations, the class table). The common failure mode to
avoid is adding syntax to express what the checker can derive.
