# EYG Spec

Specification of the EYG language.
Includes test suites for features to encourage valid alternative implementations.

**Normative status.** The suites are the contract: `ir_suite.json` and the
suites under `evaluation/` are normative for every EYG implementation, and the
prose here explains them. Where prose and suite disagree, the suite is right.
The prose companion - node taxonomy, evaluation rules, effect algebra,
guarantees - is the [IR semantics reference](/guides/ir-semantics-reference)
in the website guides.

## Why "no syntax"

The intermediate representaion of EYG is the stable interface for the language.
There is "no syntax" for the EYG language. This differs from most languages where the surface syntax is the public interface and IR/AST is an implementation detail that is not guaranteed to be stable.

Tools that build on EYG do not have to reimplement parsing before they can work with programs as a structural level.

A guided introduction to the representation itself is in [`../guides/internals/ir.md`](../guides/internals/ir.md); the contract a second runtime or compiler must keep is in [`../guides/build/ir_backends.md`](../guides/build/ir_backends.md).

- Want your own syntax? Build a parser to target the IR and use the rest of the EYG tooling to run it. 
- Need a new runtime? Use the EYG editor and build your own interpreter or compiler.
- Fancy your own type system? Write your own and keep the editor and runtimes.

## Intermediate Representation(IR) in JSON

This section describes the JSON structure of a stored EYG program.
Tests for encoding, decoding and hashing are in [ir_suite.json](./ir_suite.json).
Each entry may also carry a `text` field: the surface form that parses to
exactly the entry's term. `text` is `null` for entries whose term has no
exact surface form; the term-level contract is unchanged.

**NOTE:** EYG does not have an official syntax, instead the IR is the front-end for the language tooling.

All valid programs have a single root expression.

The type of each node is identified by a value under the `"0"` key.
Nodes then have additional fields dependent on the type of the node.

*To keep the size of JSON documents small(ish) single letter codes are used when possible.*

All fields specified for a node are required.
There are no optional fields.
To represent an incomplete program use the `vacant` node, which is a valid expression node for hole in the program.

IR's are recursive structures, where a node has child nodes is indicated with the `expression` value.

`label` represent variables, record fields, union variants builtin identifiers and effect identifiers.
The only requirement on label string is that they are nonempty and contain no whitespace charachacters.

The IR structure is a valid [dag-json](https://ipld.io/docs/codecs/known/dag-json/) structure.
Bytes are encoded according to the DAG JSON Spec. 
References are encoded as Content IDentifiers (CIDs).

```js
// variable
{"0": "v", "l": label}
// lambda(label, body)
{"0": "f", "l": label, "b": expression}
// apply(function, argument)
{"0": "a", "f": expression, "a": expression}
// let(label, value, then)
{"0": "l", "l": label, "v": expression, "t": expression}
// b already taken when adding binary
// binary(value)
{"0": "x", "v": bytes}
// integer(value)
{"0": "i", "v": integer}
// string(value)
{"0": "s", "v": string}
// tail
{"0": "ta"}
// cons
{"0": "c"}
// vacant(comment)
{"0": "z", "c": string}
// empty
{"0": "u"}
// extend(label)
{"0": "e", "l": label}
// select(label)
{"0": "g", "l": label}
// overwrite(label)
{"0": "o", "l": label}
// tag(label)
{"0": "t", "l": label}
// case(label)
{"0": "m", "l": label}
// nocases
{"0": "n"}
// perform(label)
{"0": "p", "l": label}
// handle(label)
{"0": "h", "l": label}
// builtin(label)
{"0": "b", "l": label}
// reference(identifier)
{"0": "#", "l": cid}
// release(project,version,identifer)
{"0": "@", "p": string, "r": integer, "l": cid}
```

## Addressing and packaging

- [node_paths.md](./node_paths.md) - the frozen grammar of node paths,
  layout addresses inside a serialized IR document.
- [pkg_format.md](./pkg_format.md) - the hash-schema tag every block carries,
  the bundle manifest's `spec: "eyg/pkg/1"`, and the preserve-never-rehash
  policy.
- [lock_format.md](./lock_format.md) - the `eyg/lock/1` lockfile: root CIDs
  for direct `@name` references with their provenance, and the merge
  driver's contract.
- [ns_format.md](./ns_format.md) - the `eyg/ns/1` namespace record: the signed
  evidence that a name resolves to a module, the chain rules that make
  rollback and fork visible, and the anchor pointer an anchor publishes.

## Builtins

Builtins must behave the same way for all implementations.
There is a test suite available in this repo that for checking the behaviour of all builtins.

The declared set is in [builtins.json](./builtins.json): for every builtin its name, arity,
totality and declared type. A name that is not in that file is not a builtin; the type checker
refuses it before anything runs. The tests that compare this file with the interpreter's table,
the checker's types and the JavaScript backend's definitions are in
`packages/gleam_interpreter/test/eyg/builtin_contract_test.gleam` and
`packages/gleam_compiler/test/eyg/compile/builtin_contract_test.gleam`.

The contract's address is the CID its bytes hash to - `store.cid_of_bytes`, a sha256 CIDv1 -
and that is the whole canonicalisation rule: **the file's bytes are the contract's canonical
form**. Nothing serialises the contract into the CID; the file is hand-written and frozen, no
tool regenerates it, and a change to the contract is an explicit edit to this file, subject to
sign-off like any spec change. The CID therefore moves only when the contract does, by design:
every requirement report and attestation premise that names a contract CID is stable across
versions, because the bytes are the contract.

The set of builtins is as small as possible so consistency accross implementations is achievable.
Builtins should not be considered the EYG standard library.
A larger library of functionality is maintained and available under the `@standard` package.

Functionality like inspecting terms should be implemented as effects.
This allows implementations of the `Debug` effect to differ.
Any inconsistency in result is completly tracked in the behaviour of the Debug effect.

Some builtins create new records/unions, i.e. `int_compare` or `list_pop`
There is also a `fix` builtin that introduces recursion.
This means there are no guarantees about memory usage of a general EYG program.

It is possible to track use of builtins if you want these gurantees.
For example a program without `fix` is total an guaranteed to terminate.
It is a non-goal of the eyg libraries to support all these usecases.
However if you have a need for them please reach out.

