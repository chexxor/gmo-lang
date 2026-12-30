---
name: The EYG intermediate representation
description: What the IR is, why it is the stable interface, and how text becomes IR.
languages: EYG, GMO, SEQ
---
# The EYG Intermediate Representation

A program in this ecosystem is an intermediate representation. The text you
type is a front end that parses into that representation; everything else in
the toolchain — the editor, the type checker, the interpreter, the
JavaScript compiler, the hub — reads the representation directly. An IR
document is a valid program in exactly the same way a text program is:
you can run one by handing it to the interpreter, with no parsing step in
between.

See [EYG-IR](/guides/eyg-ir) for the introduction to the representation as
the ecosystem's stable interface, and
[writing a backend for the EYG IR](/guides/writing-a-backend-for-the-eyg-ir)
for the contract a second runtime or compiler must keep.

---

## The shape of a node

A node is an expression plus metadata:

```
Node(m) = #(Expression(m), m)
```

`m` is whatever the consumer needs: a source location for diagnostics, a
type for inference, nothing at all for the hub. The expression itself has
21 constructors. There is no statement form. A program is one root
expression.

### The constructors, and how they are written as JSON

The type of a node is the value under the key `"0"`. Codes are short on
purpose, because every published module is stored as this JSON.

| code | constructor | fields | meaning |
| --- | --- | --- | --- |
| `v` | `Variable` | `l` | a label in scope |
| `f` | `Lambda` | `l`, `b` | a function: one parameter, one body |
| `a` | `Apply` | `f`, `a` | function application |
| `l` | `Let` | `l`, `v`, `t` | bind `l` to `v`, then evaluate `t` |
| `x` | `Binary` | `v` | a literal byte array |
| `i` | `Integer` | `v` | an integer literal |
| `s` | `String` | `v` | a string literal |
| `ta` | `Tail` | — | the end of a list |
| `c` | `Cons` | — | the list constructor, applied like a function |
| `z` | `Vacant` | — | a hole: code that is known but not written yet |
| `u` | `Empty` | — | the empty record |
| `e` | `Extend` | `l` | add a field to a record |
| `g` | `Select` | `l` | read a field |
| `o` | `Overwrite` | `l` | replace a field |
| `t` | `Tag` | `l` | construct a tagged value (`Ok`, `Error`, …) |
| `m` | `Case` | `l` | match on a tag |
| `n` | `NoCases` | — | a match with no branches |
| `p` | `Perform` | `l` | request an effect |
| `h` | `Handle` | `l` | intercept an effect |
| `b` | `Builtin` | `l` | a runtime-provided operation |
| `#` | `Reference` | `l` (CID) | another module, by content |
| `@` | `Reference` | `p`, `r`, `l` | a published package, by name and release |
| `.` | `Reference` | `i` | a relative location in the current workspace |

Every function in EYG takes one argument. `f(x, y)` in the surface syntax is
`Apply(Apply(f, x), y)`, and the `!` prefix is `Apply(builtin, argument)`.
Currying is not a convenience — it is the only application form, which is why
`Extend`, `Select`, `Tag`, `Case` and `Cons` are all partial applications
rather than special syntax.

Five constructors take no arguments at all: `Tail`, `Cons`, `Vacant`,
`Empty`, `NoCases`. They exist so that everything is a value: `Cons` by
itself is a function waiting for two arguments, not a syntax rule.

---

## Why the IR is the interface, not the syntax

Most languages make the surface text the contract and the AST an
implementation detail. EYG inverts that: the IR is the stable interface,
and published modules are content identifiers (CIDs) of the IR document
itself.

That has three consequences that are easy to miss:

1. A CID is a program.`eyg run '#baguqeera…'` fetches a CAR archive
   whose payload is the IR JSON. Changing the IR changes every published
   address, so the IR is a compatibility surface, not an internal detail.
2. Tooling works on the tree, not on text.Programs are traversed,
   mapped over and rewritten structurally. Anyone working on a program works
   through the IR, not through a syntax tree of their own.
3. Type inference and the formal proof operate on the IR.The
   class-dictionary pass is mirrored, definition by definition, in a
   machine-checked proof over the same constructors. See
   [the formal proof](/guides/understanding-the-formal-proof).

---

## How text becomes IR

```
text ──lex──▶ tokens ──parse──▶ Node(Location) ──▶ analysis ──▶ interpreter or JS
                                   │
                                   └── dag-json ──▶ CAR ──▶ CID  (what the hub stores)
```

- The text front end lexes and parses into a located node; analysis then
  produces the IR the interpreter and compilers consume.
- The JSON codec is bidirectional and strict: integers must be exactly
  representable, and the vacant node has a fixed content identifier.
- The archive format wraps the JSON in a CAR v1 (IPLD) content-addressed
  archive. CIDs are CIDv1 / sha256 / base32.

You can see the whole pipeline from the CLI: `eyg parse <file>` prints the
IR, and `eyg eval -c '<ir json>'` runs it. Try this to build intuition
(all three commands were run and printed what is shown):

```bash
eyg parse -c 'let x = 1 x'      # surface syntax -> IR
eyg parse -c '{"0":"l","l":"x","v":{"0":"i","v":1},"t":{"0":"v","l":"x"}}'
eyg eval -c '{"0":"l","l":"x","v":{"0":"i","v":1},"t":{"0":"v","l":"x"}}'
```

The first two print the same JSON: an IR document is a program. The third
prints `1` — the IR written by hand, evaluated. Note that the nested `let`
in EYG surface syntax is `let x = 1 x` (value then continuation), not
`let x = 1 in x`; see [the EYG syntax guide](/guides/eyg-syntax-guide).

---

## Reading the IR as a human

The IR is a DAG, not a tree: a node is shared rather than duplicated,
which is why the serialised form is compact and why the conformance
suites can list one expected CID per constructor.

The two hardest things to read at first:

- Effects are nodes.`Perform` and `Handle` are ordinary expressions
  in the tree. A runtime that cannot express delimited continuations
  cannot run a program that contains them; this is the boundary any
  backend has to confront (see
  [writing a backend for the EYG IR](/guides/writing-a-backend-for-the-eyg-ir)).
- `Vacant` is a real constructor.It is a hole in a program that
  still has a CID, so an editor can save, share and diff unfinished
  code. Running it aborts.

---

## Where to go next

- The machine-readable node table and conformance suites:
  [spec/README.md](https://github.com/chexxor/gmo-lang/blob/main/spec/README.md),
  [spec/ir_suite.json](https://github.com/chexxor/gmo-lang/blob/main/spec/ir_suite.json),
  [spec/evaluation](https://github.com/chexxor/gmo-lang/tree/main/spec/evaluation).
- Writing a second runtime or compiler:
  [writing a backend for the EYG IR](/guides/writing-a-backend-for-the-eyg-ir).
- The effect surface available to a program run by the CLI:
  [CLI effects reference](/guides/cli-effects-reference).
