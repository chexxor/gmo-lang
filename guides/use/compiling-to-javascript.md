---
name: Compiling to JavaScript
description: What `eyg compile` emits, which effects survive compilation, the integer limits of the JavaScript target, and how to run the result.
group: Tooling
order: 268
---

# Compiling to JavaScript

This page exists because `eyg compile` is the one command that takes a
program *out* of the EYG runtime: it writes JavaScript to standard output, and
that JavaScript has no host under it. What it can do, and what it refuses to
do, is decided before any code is emitted — so a program that cannot compile
fails with a diagnostic at the bytes that caused it, and standard output
stays empty.

## Where compilation sits: the IR first

`eyg compile` does not translate text to JavaScript directly. Like every
other command, it starts from the **EYG IR** — the `Node(Expression, meta)`
tree that the parser (or a `.eyg.json` document) produces. Compilation is
then a chain of rewrites on that tree, in `packages/gleam_compiler`:
`infer_purity` → `alpha` → `k` → `unnest` → `monadic` → render. The
capability check that refuses uncompilable effects runs on the parsed
tree *before* those rewrites, because only then are the source positions
still attached to the nodes.

This page covers only the **JavaScript backend**. There is exactly one
today: `packages/gleam_compiler` emits JavaScript and nothing else
(`target = "javascript"` in `compiler/version.gleam`). The other runtime
in the tree, the CEK interpreter, is not a compiler at all — it evaluates
the IR directly, which is why `eyg run` has no such target question.
Gleam is not a backend either: Gleam is the language the toolchain itself
is written in. A future backend (Wasm, LLVM, …) would read the same IR
and add its own private lowering; see
[Writing a backend for the EYG IR](/guides/writing-a-backend-for-the-eyg-ir) for the
contract it would have to keep.

## What it emits

```sh
eyg compile -c 'let x = !int_add(1, 2)
x'
```

prints JavaScript whose last expression is the program's value:

```js
let int_add = (x) => (y) => {
  const result = x + y;
  if (!Number.isSafeInteger(result)) throw {eygBreak: {Unrepresentable: {builtin: "int_add", args: [x, y]}}};
  return result;
};
let x$0 = int_add(1)(2);
x$0
```

There is no wrapper, module header or `main` call: the output is a fragment
to paste or `eval` in a host that supplies what the program needs (see
below). Input forms are the usual ones — a file, `-` for stdin, `-c` for
inline code, `#<mod>` or `@<pkg>` for a module or package.

## Effects: only `Alert` and `Log`

The compiled runtime performs exactly two effects, through a default
`eygHost` the output defines itself:

```js
const effects = {Alert: (x) => window.alert(x), Log: (x) => console.log(x)};
```

Any other effect is refused *before* emission, naming the label:

```sh
$ eyg compile -c 'perform StandardOut("hi")'
error: StandardOut is not an effect this runtime compiles
hint: compiled code has no host: the effects it can perform are Alert, Log - run this program with `eyg run` to use the effects your runtime has
```

A host can replace `eygHost` with its own handlers — the emitted code calls
whatever `eygHost` names, and an unhandled label throws an
`{eygBreak: {UnhandledEffect: ...}}` break instead of silently doing
nothing. Foreign functions declared with `extern` are emitted as `let`
bindings next to the builtins, so the host must provide them under the
declared names; an undeclared foreign name is emitted as a stub that throws
`{eygBreak: {NotImplemented: ""}}`.

## Integers are JavaScript numbers

On the JavaScript target an integer is a JS number, so every integer must
stay within the safe range, `-(2^53 - 1)` to `2^53 - 1`. A literal outside it
is refused at parse time:

```sh
$ eyg compile -c '9007199254740993'
error: integer literal `9007199254740993` is out of range at position 0
hint: on the JavaScript target integers must be within the safe range (-(2^53-1) to 2^53-1); ...
```

Arithmetic that *overflows* the safe range at run time throws
`{eygBreak: {Unrepresentable: {builtin: ..., args: [...]}}}` — the same
break the interpreter uses to say a value cannot be represented on this
target. Use `eyg run` on the Erlang runtime for arbitrary-precision integers.

## Running the result

Redirect the output and evaluate it in any JS host that provides the
foreigns the program used:

```sh
eyg compile -c 'perform Log("hello")' > program.js
node -e 'eval(require("fs").readFileSync("program.js", "utf8"))'
```

`Log` prints through `console.log`, so the second command prints `hello`.
In a browser, paste the output into a console: `Alert` shows a dialog and
`Log` writes to the console.
