---
name: EYG-IR
description: The EYG intermediate representation as the stable interface of the ecosystem — what it is, what is built on it, and how conformance is defined.
languages: EYG, GMO, SEQ
group: Start here
order: 1
---

# EYG-IR

EYG-IR is the intermediate representation of the EYG language. It is the
stable interface of the whole ecosystem: the one representation that every
surface syntax, editor, type checker, interpreter, compiler and package is
built on, and the only thing whose stability is promised. EYG's own text
syntax is not held to the same standard: it is a reference implementation
for higher-level languages to build on, and a reference language for
providing a structured editor experience. It is free to evolve; the IR is
not. The text you type is a front end that parses into EYG-IR, and
everything downstream reads the representation directly.

For the representation itself, node by node, see
[the EYG intermediate representation](/guides/the-eyg-intermediate-representation);
for the contract a new runtime or compiler must keep, see
[writing a backend for the EYG IR](/guides/writing-a-backend-for-the-eyg-ir).

## Why the IR, not the syntax, is the interface

Most languages make their surface syntax the public interface and treat the
intermediate representation as an implementation detail that may change
without notice. EYG inverts that. Because the IR is the interface, a tool
that works with programs structurally does not have to reimplement parsing
first: it reads IR documents and is done. A new syntax is a parser that
targets the IR. A new runtime is an interpreter or compiler that consumes
it. A new type system is a checker that runs over it. None of them is a
language change.

This is also why published modules are durable. A module is identified by
the content identifier (CID) of the dag-json encoding of its IR, so an address
on the hub names the program itself, not a version of some toolchain that
produced it. As long as the node set is stable, those addresses stay
resolvable.

## What the representation is

An IR document is a tree of expressions with a single root. Each node is
identified by a short code, every field is required, and incomplete
programs are represented by a dedicated vacant node rather than by absence.
Names, single-argument application, record labels, holes and references are
preserved exactly as written: the IR stays **un-lowered**. It is a semantic
interface, not a machine representation. Nothing in it assumes a stack, a
heap, a register file or a particular value layout, because those are the
decisions each backend makes privately.

That un-lowered nature is a deliberate boundary. Every backend has its own
private lowering from the IR to whatever it runs on, and that internal form
is never published and never addressed by a CID. A backend that cannot
express some node — effects and references are the hard cases for sandboxed
targets — states plainly that it refuses them rather than pretending
support.

## The ecosystem built on it

- **EYG** — the upstream language by CrowdHailer. Its curly-brace text is
  one front end among others, intended to have semantics as close to the IR
  as practical, so what you write behaves like what the IR says. See
  [the EYG overview](/guides/eyg-overview) and
  [the EYG syntax guide](/guides/eyg-syntax-guide).
- **GMO** — an experimental fork that keeps the IR compatible on purpose
  while changing everything around it. It is the reference implementation
  for a shallow surface syntax over EYG-IR: a thin, readable text layer that
  adds macros and class dictionaries without touching the representation.
  See [GMO and EYG](/guides/gmo-and-eyg).
- **SEQ** — a staged compiler front end. You write in seq, and it compiles
  down through stages to EYG-IR, so a seq program is an IR program by the
  time anything runs it.
- **Tools** — editors, the structured editor, the CLI, the package hub and
  the Lean proof of the class-dictionary pass all consume IR directly.
  None of them parses text to do their job.

## Conformance

Conformance is defined by suites, not by "it compiles". The normative
contract is the set of suites that ship with the specification: one for the
IR encoding itself, and suites for evaluation, builtins and effects. An
implementation is conformant when it passes them, which is what makes
independent interpreters and compilers interchangeable against the same
published programs.

## What EYG-IR is not

- It is not a syntax. There is no grammar of EYG-IR to learn first; you
  learn a front end, or you read the node taxonomy when you are building one.
- EYG's text syntax is not the interface either. It is a reference for
  what a surface language over the IR looks like, and for the structured
  editing experience the ecosystem builds around it.
- It is not an assembly language. It carries names, labels and holes that
  a machine representation would discard.
- It is not frozen forever. Adding a node is a compatibility event against
  every address on the hub and every tool that pattern-matches on nodes,
  so it is done rarely and deliberately. Backends are added freely;
  IRs are not.

## Where to go next

- [The EYG intermediate representation](/guides/the-eyg-intermediate-representation)
  — the guided tour of the representation itself.
- [Writing a backend for the EYG IR](/guides/writing-a-backend-for-the-eyg-ir)
  — what a second runtime or compiler must guarantee.
- [GMO and EYG](/guides/gmo-and-eyg) — the reference shallow syntax, and
  how it interops through the IR.
- [The EYG syntax guide](/guides/eyg-syntax-guide) — the text front end
  for EYG itself.
