---
name: macros
description: The --macros flag — transformer macros over syntax-as-data, built up step by step, off by default.
date: 2026-12-25
---

# Macros (`--macros`)

## Why

Some surface conveniences — `add(1, 2)` picking the integer
dictionary, `merge(a, b)` building one record from two,
`True`/`False` for booleans — are easier to write as small
rewrites of the program than as new language machinery.
`--macros` turns on a single expansion phase between
parsing and checking that performs exactly those rewrites.
The flag is off by default: without it, a program means
exactly what it always meant. This guide builds
transformers up one idea at a time: first a transformer
that changes nothing, then one that renames a call, then
one that decides between rewrites by looking at the code
it is handed.

## Turning it on

```sh
eyg --macros eval -c '<code>'   # or check / run / script / compile / parse
eyg eval --macros -c '<code>'   # the flag can sit anywhere
```

Expansion runs after parsing and before the
class-dictionary pass and type checking. If expansion
fails, the command exits 1 and runs nothing — a
half-expanded program is not a program.

## What a transformer is

A transformer is an ordinary top-level `let` whose value
is a record with a `transformer` field holding a lambda
and an `effects: []` field:

- The lambda receives **one syntax encoding per
  invocation argument** — not the whole call. A call
  `f(a, b)` hands the transformer two encodings, one for
  `a` and one for `b`. The head name is what matched the
  transformer; the lambda never sees it.
- The lambda returns `Ok(encoding)` to replace the call
  with the decoded tree, or `Error("message")` to fail
  expansion with that message, naming the transformer.
- `effects: []` is required, and the body may not
  `perform` anything. Transformer bodies run at expansion
  time, in the host, before your program runs.

The expander collects the definitions before rewriting
calls and removes them from the tree before
`infer.check`, so a program still only *runs* the core
functions the returned trees name.

## Step 1: the identity transformer

The smallest transformer returns its argument encoding
unchanged. Nothing is rewritten, yet every part of the
machinery is already visible: the record shape, the
one-encoding-per-argument lambda, the `Ok(...)` return,
and the stripping of the definition from the tree.

```eyg
let id = {transformer: (a) -> { Ok(a) }, effects: []}

id(42)   // expands to 42 — the encoding of `42`, decoded back
```

`id(42)` evaluates to `42` with `--macros`. Without the
flag the definition is stripped and `id` is unbound, so
the same program fails with "variable undefined: id" —
the flag controls expansion, and flag-off never sees the
transformer at all.

## Step 2: rename the head

A transformer can build a new encoding instead of
returning one it was given. Syntax values are
`Tagged(constructor, payload)` values: a call is
`Apply({func: ..., arg: ...})`, where `func` is the
encoding of the function position and `arg` the encoding
of one argument. Calls nest: `f(x, y)` is an `Apply`
whose `func` is itself an `Apply` of `f` and `x`, with
`arg` `y`. A transformer that renames the head
reassembles exactly that nesting, swapping only the
`Var(...)` at the bottom and passing both argument
encodings through untouched:

```eyg
let merge = {transformer: (a, b) -> {
  Ok(
    Apply({
      func: Apply({
        func: Var("merge_records"),
        arg: a
      }),
      arg: b
    })
  )
}, effects: []}
let merge_records = (a, b) -> { {x: b.x, y: b.y, z: b.z} }

merge({x: 1, y: 2, z: 3}, {x: 10, y: 20, z: 30})   // expands to merge_records({x: 1, y: 2, z: 3}, {x: 10, y: 20, z: 30})
```

That evaluates to `{x: 10, y: 20, z: 30}`. Read the
returned value inside out: the innermost `Var("merge_records")`
is the new head; the outer two `Apply` layers are the two
arguments, `a` and `b`, in the order they arrived. Every
field you do not write yourself is a field you must
invent — there is no template, no pattern syntax, and no
way to leave a field "as written" except by passing the
argument encoding through, as `a` and `b` are here.

## Step 3: decide on the encoding

Syntax values are tagged, so a transformer decides by
matching on the constructor: `Int(_)` and `Str(_)` for
literals, `Apply(...)` and `Var(...)` for calls and names,
`Lambda(...)` for functions, and so on. The idiom is a
`match` on the encoding itself — take the arm for the
constructor you expect and fall through to the catch-all
arm for everything else.

The `add` transformer uses that to insert a dictionary:
`int`/`int` inserts `add_int`, `str`/`str` inserts
`add_string`, and anything else is an `Error` telling
you to write the dictionary explicitly — a decision, not
a guess.

```eyg
let add = {transformer: (a, b) -> {
  match a {
    Int(_) -> {
      match b {
        Int(_) -> {
          Ok(
            Apply({
              func: Apply({
                func: Apply({
                  func: Var("add"),
                  arg: Var("add_int")
                }),
                arg: a
              }),
              arg: b
            })
          )
        }
        | (other) -> { Error("add expects two integers or two strings") }
      }
    }
    Str(_) -> {
      match b {
        Str(_) -> {
          Ok(
            Apply({
              func: Apply({
                func: Apply({
                  func: Var("add"),
                  arg: Var("add_string")
                }),
                arg: a
              }),
              arg: b
            })
          )
        }
        | (other) -> { Error("add expects two integers or two strings") }
      }
    }
    | (other) -> { Error("add expects two integers or two strings") }
  }
}, effects: []}
let add_int = {op: (x, y) -> { !int_add(x, y) }}
let add_string = {op: (x, y) -> { !string_append(x, y) }}
let add = (d, x, y) -> { d.op(x, y) }

add(1, 2)   // expands to add(add_int, 1, 2) — 3
```

The returned tree for integers is three nested `Apply`
layers: `add`, then `add_int`, then the original `a` and
`b`. The instance must be bound in the program — insertion
rewrites the call, it does not provide the dictionary.
Without the flag, `add(1, 2)` is an ordinary call and
returns a partial application.

## Helpers

A transformer may call ordinary functions defined
*above* it — the body is checked and evaluated in an
environment of the preceding top-level lets only, so a
helper defined below the transformer is out of scope for
both check and evaluation, and fails by name. Helpers
run with an empty effect set: a `perform`-ing helper is
denied when the transformer calls it, not when the
program runs. A helper that only manipulates encodings
is the natural place to factor a decision shared by
several transformers:

```eyg
// `var` / `call` are the `eyg_packages/syntax` helpers,
// copied above the transformer: a transformer body only
// sees preceding top-level lets.
let var = (name) -> { Var(name) }
let call = (head, args) -> {
  !list_fold(args, head, (arg, acc) -> { Apply({func: acc, arg: arg}) })
}
let pick_dict = (a) -> {
  match a {
    Int(_) -> { var("add_int") }
    | (other) -> { var("add_string") }
  }
}
let add = {transformer: (a, b) -> {
  Ok(call(var("add"), [pick_dict(a), a, b]))
}, effects: []}
let add_int = {op: (x, y) -> { !int_add(x, y) }}
let add_string = {op: (x, y) -> { !string_append(x, y) }}
let add = (d, x, y) -> { d.op(x, y) }

add(1, 2)   // expands to add(add_int, 1, 2) — 3
```

`pick_dict` returns an encoding, not a value: the
transformer splices it into the returned tree as the
dictionary argument. Keep helpers pure and encoding-only
and the boundary stays invisible.

## Composition: macros calling macros, and self-recursion

Expansion re-walks whatever a transformer returns, so a
returned tree may call another transformer — or itself.
Arguments are expanded *before* the transformer runs, so
the transformer always sees fully expanded argument
encodings, and the returned tree is then expanded from
the top, so a nested call expands in turn.

```eyg
let inner = {transformer: (a) -> { Ok(Int(42)) }, effects: []}
let outer = {transformer: (a) -> {
  Ok(Apply({func: Var("inner"), arg: a}))
}, effects: []}

outer(1)   // expands to inner(1), then to 42
```

Self-recursion is the same mechanism with the same
name. A transformer that recurses must make progress
itself — there is no termination check — by returning
itself applied to a *smaller* argument. Here `down`
decrements until it reaches `0`:

```eyg
let down = {transformer: (a) -> { match a {
  Int(n) -> { match !int_compare(n, 0) {
    Eq(_) -> { Ok(Int(0)) }
    | (_) -> {
      Ok(
        Apply({
          func: Var("down"),
          arg: Int(!int_subtract(n, 1))
        })
      )
    }
  } }
  | (other) -> { Error("integer expected") }
} }, effects: []}

down(3)   // expands down(3), down(2), down(1), down(0) — 0
```

Mutual recursion works identically: `ping` returns a
`pong` call and `pong` returns a `ping` call, with the
decreasing argument carried through both. Two bounds
keep this honest, and they are different bounds:

- **Fuel — 32 expansions per program.** Every
  expansion, nested or self-recursive, draws from one
  per-program budget. Exhausting it fails with a
  message naming the bound and the invocation chain:
  `macro expansion fuel exhausted (32): invocation
  chain ping -> pong -> ping -> …`. A transformer
  that always returns itself exhausts fuel rather than
  looping forever.
- **Step budget — 10,000 interpreter steps per
  transformer evaluation.** This bounds one body
  evaluation, not the number of expansions. A
  transformer whose body computes something expensive
  in a single invocation fails with a budget message
  naming the transformer, even when fuel is plentiful.

Fuel bounds *how many* expansions happen; the step
budget bounds *how much work* one expansion does.
Termination of a self-recursive transformer is your
responsibility: the language guarantees only that a
non-terminating one stops at fuel, with a named
chain you can read.

## Semantics and toolbox

- **When the body runs.** Before anything else: every
  transformer body is type-checked first (§2.6), then
  the body is evaluated once per invocation, on the
  encoded arguments, then the result is decoded and the
  expanded tree is walked again — so a transformer may
  return a call to another transformer. More than 32
  expansions in one program fails with a fuel-exhausted
  error naming the bound and the invocation chain.
- **What the body may see.** Preceding top-level lets
  (imported transformers first), builtins, and its own
  parameters. Top-level lets that invoke transformers
  are expanded before evaluation, so a transformer may
  read a preceding binding whose value is itself an
  expansion. A transformer defined below an invocation
  is a named failure, not a forward reference.
- **What it returns.** `Ok(encoding)` or `Error("...")`.
  The decoder validates the exact field set of every
  multi-field payload and the kind of every leaf, so a
  missing, extra, or wrong-typed field fails naming the
  transformer. `bind`, `fresh`, and `mark` spellings are
  Tier 2 and rejected; binders are plain `{name: ...}`
  records. A returned binder label
  must already occur as a binder label in the invocation
  arguments — a transformer cannot introduce a fresh
  binder.
- **References in returned trees.** A returned
  `Reference` is accepted only if it occurs, by structural
  equality, in the expanded argument subtree or in the
  transformer's own definition term. An unpinned
  `@package` / `@package:version` reference is refused
  by name.
- **Effects.** Bodies may not `perform`, and a
  non-empty `effects` declaration is rejected. Returned
  trees *can* contain `Perform`/`Handle` — they flow
  into the normal pipeline and run as ordinary code.
  One evaluation of a transformer body is bounded by a
  10,000-step budget.
- **Hygiene.** Binding a name yourself shadows the
  transformer of that name: a value binder wins and the
  call is left alone. Introduced names carry the
  invocation's span, so diagnostics point at the code you
  wrote, and expansion is deterministic — the same
  source always expands to the same program.
- **Imports.** Transformers from a published package are
  imported by a top-level reference let and resolve
  CID-pinned from the local store, offline. An
  unpinned `@package:version` import is refused by name
  and never fetched or executed. An imported transformer
  captures only earlier imports and builtins, so one
  that calls a helper from its home module fails its
  body check by name — import the helper as its own
  entry if it must be shared.
- **`True`/`False`.** These expand to `true` and `false`
  as built-in sugar, not as transformers. The rest of
  this guide is about transformers you write yourself.

## Pitfalls

- **The flag is per-command.** `eyg check --macros` and
  `eyg eval` without it see different programs. Run the
  same command you ship.
- **Insertion needs the instance in scope.** `add(1, 2)`
  with no `add_int` bound fails with "variable
  undefined: add_int" — define it, or write
  `add(add_int, 1, 2)` explicitly.
- **Non-literal arguments are not rewritten.** `add(x, 2)`
  is an error under `--macros`, not a guess. Write the
  dictionary explicitly for variables.
- **Expansion is syntactic.** `merge` on non-records is
  not rejected by the transformer; it fails as an
  ordinary type error at the `merge(...)` call.
- **No new operators.** Transformer invocations are
  ordinary applications, so transformers cannot define
  infix operators and parsing never needs the expander.

## Where the transformers live

Transformers live in your programs, not in the
toolchain. A transformer is an ordinary top-level `let`
whose value is a `{transformer: ..., effects: []}`
record holding a lambda over the argument encodings.
The expander collects these definitions before rewriting
calls and removes them from the tree before
`infer.check` — see the inline comments in the examples,
which spell out the before/after form of each rewrite.
Definitions imported from a published package resolve
CID-pinned through the same lockfile/store path as
published instances, offline; a miss is a named failure,
never a fetch at expansion time. `--macros` itself is
the capability gate: with the flag off, a transformer
definition is stripped and the program means what it
always meant.

## Field and record operations

Transformers can also build *values*, not just rewrites:
the bare nodes `Select`, `Overwrite`, `Extend`, `Tag`
and `Case` evaluate to partial functions, so a
transformer that takes a label string and returns the
bare node encoding gives you an accessor you can bind
and reuse. The same trick walks record-literal
encodings (`Apply(Extend(label), value)` chains over
`Empty`) to unroll `merge`, `pick` and `omit` — for
record *literals* only, since a transformer sees
syntax, never types. Non-literals are an error, never
a guess. See `examples/macros/field_macros.eyg` and
`examples/macros/record_ops_macros.eyg`, and
`pantry.records.compose` / `pantry.records.when` for
patch composition that needs no macros at all.

```eyg
let str_value = (value) -> {
  match value {
    Str(text) -> { Some(text) }
    | (_) -> { None({}) }
  }
}
let field_get = {transformer: (arg) -> {
  match str_value(arg) {
    Some(text) -> { Ok(Select(text)) }
    | (_) -> { Error("field_get needs a string literal") }
  }
}, effects: []}
let field_set = {transformer: (arg) -> {
  match str_value(arg) {
    Some(text) -> { Ok(Overwrite(text)) }
    | (_) -> { Error("field_set needs a string literal") }
  }
}, effects: []}
let get_age = field_get("age")
let set_age = field_set("age")
let person = {name: "Ada", age: 36}
[get_age(person), set_age(37, person).age]
```

## Further reading

- `examples/macros/` — the examples above plus
  `composition_macros.eyg`, `self_recursion_macros.eyg`,
  `mutual_recursion_macros.eyg` (macros calling
  macros, direct and mutual self-recursion),
  `field_macros.eyg` and `record_ops_macros.eyg`
  (field accessors and closed-row record operations),
  runnable with and without the flag.
- `notes/macros-flag-design.md` — flag shape and pipeline.
- `spike/implicits/docs/` — spike docpages for record
  merge and dictionary insertion.
