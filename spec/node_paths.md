# Node paths

A **node path** is a layout address: it names one position in the serialized
form of an IR document, the way a file path names a position in a directory
tree. Node paths are how tools speak about positions inside content-addressed
documents - span maps bind them to byte spans, patches use them to name the
nodes an edit touches - so their grammar is frozen here, at the format freeze,
and is a **permanent public interface**: once published, a path's meaning
never changes under it.

## Grammar

```text
path      = "" | component ( "/" component )*
component = member-name | array-index
```

- The **empty path** addresses the document's root node.
- A **member-name** component is the literal name of an object member in the
  document, taken one level down: `b` addresses the member `"b"` of the node
  the path so far addresses.
- An **array-index** component is a decimal, non-negative integer: the index
  of an element inside a JSON array, one level down.

A path addresses a node when every component, left to right, narrows to it:
member names descend into object members, indices descend into array elements.
A non-root path has **at least one component** (the minimum); there is no
empty intermediate component.

## Scope: one hash-schema version

A node path is valid for the serialized form of **one hash-schema version**
only (see [pkg_format.md](./pkg_format.md)). `eyg/ir/1` paths address the
dag-json documents that schema defines. A future schema that re-lays-out a
node invalidates that schema's paths - it does not retroactively redefine
this one. A path never outlives the schema it was written for, and a tool that
needs paths across schemas re-derives them from the document, not from a
translation table.

## Recovery: only documents that are terms claim positions

Paths are recovered and validated by `decode_spanned`
(`eyg/ir/dag_json`): the document's JSON layout is matched node by node
against the term it decodes to. A document whose shape is not the shape of a
term claims no positions - a path into it resolves to nothing. A path is
therefore an address in a document that is known to be a term of its schema,
never a guess at a broken file.

## What a node path is not

- **Not derived or pretty names.** Components are literal member names and
  indices. There are no aliases, no names computed from labels, no paths that
  mean "the second lambda" or "the call named foo".
- **Not byte offsets.** Byte offsets are not stable across harmless
  serialization variants - member order, whitespace, string escaping - and the
  codec does not treat member order as identity (it sorts object members).
  A node path names structure; the span map binds structure to bytes.
- **Not stable across member order.** Because the codec sorts members, two
  documents can hold the same term written in different member orders. A path
  is a sequence of names, never a position in that sequence.

## In `eyg/ir/1`

Every position on a valid `eyg/ir/1` term is an object member; no valid term
document contains an array element position. Array-index components are part
of the grammar because the layout grammar admits arrays, and they are frozen
now so that a future schema which adds array positions does not have to
re-freeze the path syntax. Under `eyg/ir/1`, every resolving path is therefore
a sequence of member names.

## Stability promise

Once frozen, node paths are **every span map and every patch forever**.
Renaming a component, reinterpreting one, or letting a schema change silently
move a path is not permitted; a change of meaning ships as a new
hash-schema version with its own paths.