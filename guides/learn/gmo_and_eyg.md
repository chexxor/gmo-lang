---
name: GMO and EYG
description: How GMO relates to EYG, and how the two interoperate through the EYG IR.
group: Start here
order: 10
---

# GMO and EYG

This page is an explanation: it says what GMO is, how it relates to EYG,
and what that relationship means in practice. For the representation that
makes the relationship work, see
[the EYG intermediate representation](/guides/the-eyg-intermediate-representation);
for the text syntax, see [the EYG syntax guide](/guides/eyg-syntax-guide).

## Two names, one IR

EYG is the upstream language, built by CrowdHailer. GMO is an
experimental fork of that project, developed by chexxor. The two are not
separate languages with separate contracts: they share the EYG
intermediate representation (IR), which is the stable interface between
surface syntax and runtimes. GMO's parser, compiler and interpreter all
read and write that same IR.

That is what "staying inside the EYG ecosystem" means here. Everything
about GMO is experimental and may change incompatibly — syntax, CLI,
packages and documentation — except for the IR, which GMO keeps
compatible on purpose. Nothing in GMO is promised stable until a first
release.

## What is different

What differs today is the implementation around the IR: a different
syntax, compiler, interpreter, CLI, documentation site and structured
editor, plus experimental work on decentralized package resolution
(signed namespace records instead of a central hub — GMO does not need
to run its own hub instance). The semantics of the IR itself, and the
effect model built on it, are the same as upstream EYG's.

## Interop through the EYG-IR

Because the IR is the shared contract, interop is not an integration
project; it falls out of the design:

- A program written in GMO syntax compiles to an EYG IR document. Any
  EYG runtime or compiler that accepts IR v1 can run or compile it —
  GMO does not need its own runtime for the result to be useful.
- Conversely, an EYG IR document can be read by GMO's tools. There is
  no translation layer to maintain: both sides are talking about the
  same tree.
- Packages are content-addressed by CID, so a module published through
  one side is identified by the same hash on the other. How to consume
  and trust a published module is covered in
  [using modules other people published](/guides/using-modules-other-people-published).

The one rule that keeps this true is the one above: do not fork the IR
spec. A GMO feature that needs a new IR node would break every EYG
tool that reads GMO output, and would turn GMO into a parallel language
rather than a sibling in the same ecosystem. New syntax, new compilers
and new runtimes are all welcome; new IR semantics are a different
decision, and one GMO has not made.

## Where to go next

- New to the language? Follow [the first program](/guides/first-program).
- Want to build a runtime or compiler on the IR? See
  [writing a backend for the EYG IR](/guides/writing-a-backend-for-the-eyg-ir).
- Curious about the project's direction and what is still experimental?
  See the roadmap.
