---
name: First program
description: Install EYG and write your first program in five minutes.
group: Start here
order: 15
---

# First program

This page is a tutorial: a guided path through your first hour with EYG. It leaves precise details to the [syntax reference](/guides/eyg-syntax-guide); when you need to look something up, that page is the place.

## Install

```sh
curl -fsSL https://eyg.run/install | bash
```

From source instead? See [installing from source](/guides/install-from-source).

## Your first expression

EYG evaluates expressions. Try it:

```sh
eyg eval -c '!int_add(1, 2)'
```

The `!name` syntax calls a builtin. Builtins are runtime-provided
functionality; [the full reference](/guides/builtins-reference) lists every one.

## Bindings and functions

```sh
eyg eval -c '
let double = (x) -> { !int_multiply(x, 2) }
double(21)
'
```

Functions are written `(params) -> { body }` and always return the last
expression. Multiple `let` bindings on successive lines form a block.

## Talking to the world

Effects are how EYG programs touch the outside world. `StandardOut` prints:

```sh
eyg run -c '
let greet = (name) -> {
  perform StandardOut(!string_append("hello, ", name))
}
greet("world")
'
```

`eyg run` executes a program for its effects; anything you want to see on
screen must go through `StandardOut` (or another I/O effect). To write a
reusable program that takes arguments and returns an exit status, write a
script module — see [writing scripts](/guides/writing-scripts).

## More than one effect

A program is a block of `let` bindings followed by one final expression —
EYG is expression based, so a bare statement is not a thing. When you want
more than one effect, bind each `perform` with `let` and keep the last
effect as the program's final expression:

```sh
eyg run -c '
let line_one = perform StandardOut("one\n")
let line_two = perform StandardOut("two\n")
perform StandardOut("three\n")
'
```

Two `perform`s on successive lines without a `let` between them fail: the
first effect ends the program's expression, and the rest are leftover
tokens. Each bound `perform` runs in order, so the lines print in the order
written.

## Deciding things

`match` deconstructs tagged results. `!int_compare` returns `Lt`, `Eq` or
`Gt`:

```sh
eyg run -c '
let describe = (value) -> {
  match !int_compare(value, 0) {
    Eq(_) -> { "zero" }
    Lt(_) -> { "negative" }
    Gt(_) -> { "positive" }
  }
}
perform StandardOut(describe(5))
'
```

## Where next

- [Syntax](/guides/eyg-syntax-guide) — the whole language in one page.
- [Writing scripts](/guides/writing-scripts) — programs that do real work.
- [CLI effects](/guides/cli-effects-reference) — files, time, prompts and more.