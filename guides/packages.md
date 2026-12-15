---
name: packages
description: How an EYG program finds a module by name - reference forms, the lookup ladder, moving modules between machines with pack and add, and pinning resolutions with a lockfile.
group: Tooling
order: 275
---

# Packages and names

This page exists because a program that imports another module by path breaks the moment the file
moves: the path no longer resolves. EYG gives a module two durable identities - a **name** a human
chooses and a **CID** its bytes hash to - and this page covers the whole journey: what a reference
is, how a name resolves, how to move a module to another machine (`pack`, `add`), and how to pin
what a resolution means (`lock`).

## References

A reference names the module that another module imports. The grammar lives in the
[syntax guide](/guides/syntax#references); these are the forms that matter here:

| Reference | Meaning |
| --- | --- |
| `#baguqeera…` | A content reference: the module whose bytes hash to this CID. |
| `@hello` | A package reference: the latest resolution of the name `hello`. |
| `@hello:3` | Exactly version `3` of the name `hello`. |
| `@hello:3:baguqeera…` | Version `3` of `hello`, pinned to one module CID. |
| `import "./dep.eyg"` | A relative path, resolved from the importing file's directory. |

A version is a positive integer. A module that is shared or published must be fully pinned: every
release reference inside it carries the CID it was checked against.

## How a name resolves

`eyg run`, `eyg eval`, `eyg check` and the rest resolve a reference through the same ladder, in
this order:

1. **The lockfile.** When the project source has an `eyg.lock` beside it, a `@name` the lockfile
   pins resolves to the pinned CID and nowhere else - records and the hub are not consulted for
   that name.
2. **The record registry.** A name `eyg add` landed resolves locally: the record names one module
   CID and the block store serves it. No hub round trip.
3. **The hub.** A name nothing local knows resolves by pulling the package's latest release from
   `$EYG_ORIGIN`.

A `#<cid>` content reference skips the name tiers: the **block store** answers first - every block
is re-hashed to its CID on every read, so a corrupt block is an error, never a silent fall-through -
and only a miss goes to the hub. A relative `import` is the file system's answer and never leaves
the machine.

This ladder is what makes the friend scenario below work offline: once a bundle is added,
resolution never needs the network again.

## `eyg cid` - the CID without the upload

`eyg cid` prints the root CID of a module: the same number `eyg share` uploads under and
`eyg pack` reports, because all three run the same loader over the same bytes. Nothing leaves the
machine.

```sh
eyg cid hello.eyg
```

An import the closure cannot resolve locally - a `@pkg` reference with no cached release - halts
the run with the reference named; `cid` does not guess what the entry meant.

## `eyg pack` - a module and everything it imports

A bundle is one file: the entry module's block and the blocks of its local import closure, each
named by the CID its bytes hash to, plus a manifest that states the spec. The hub never sees a
bundle - a bundle is content to hand over; the hub resolves names, it does not ship bundles.

```sh
eyg pack --entry hello.eyg --out hello.eygpkg
```

The command prints the root CID. The entry is a file, `-` for stdin, or a `#<cid>` / `@<pkg>`
reference. A reference the closure cannot resolve locally halts the pack with the reference named.

## `eyg add` - land a bundle, record it

`eyg add` lands a bundle in the block store and records it under a name, so `eyg run @hello`
resolves through it:

```sh
eyg add hello.eygpkg --as hello
```

Without `--as` the name is the file's stem. Add-time verification is content, not authorship:
every block is re-hashed before it lands and again after the read-back, and no module code runs -
the top levels of an imported module stay unexecuted until a run chooses to run them. An unkeyed
add never overwrites an existing record: adding the same file twice is a refusal, not a silent
update.

## Using the package

After the add, an app imports the package by name:

```eyg
@hello
```

Saved as `app/main.eyg`, that is a complete program:

```sh
eyg eval app/main.eyg
```

It prints the package's value. The import inside the package resolves from the same store the
bundle landed in, so the closure travels with the bundle.

## `eyg lock` - pin what a resolution means

`eyg lock` records what the `@name` references in a source resolve to today, so tomorrow they
resolve to the same bytes:

```sh
eyg lock app/main.eyg
```

The lockfile (`eyg.lock`, spec `eyg/lock/1`) sits beside the source and carries, for each bare
`@name` reference, the root CID it resolved to and the provenance that vouched for it: `"local"`
(the record registry) or `"hub"` (the hub's latest release). The versioned and pinned forms are
not lockfile business: they resolve through their own CID. The transitive closure is not
recorded: a pinned root's own references are content-addressed and verify themselves on read. A
name that does not resolve is named, and nothing is written - a lockfile is written whole or not
at all.

`eyg lock --verify` re-resolves every reference and diffs against the lockfile: drift (a pin that
no longer resolves to the pinned CID), missing (a reference the lockfile does not pin) and stale
(a pin the source no longer references) each fail the run with exit 1.

```sh
eyg lock --verify app/main.eyg
```

In a git repository the lockfile can carry a merge driver, so two branches that each added a
package union instead of conflicting. Mark the file in `.gitattributes`:

```
eyg.lock merge=eyg-lock
```

and point the driver at the tool:

```sh
git config merge.eyg-lock.driver 'eyg lock --merge %O %A %B'
```

`eyg lock --merge <base> <ours> <theirs>` writes the union of ours and theirs by name; a name both
sides pin to different CIDs is a conflict, named, and exits non-zero for hand resolution.

## `eyg fetch` - a module by CID

`eyg fetch` takes one module by its bare CID and prints the block - the hand path for a content
reference:

```sh
eyg fetch baguqeerahlbgfg7wjjdjguypivmsdcvh3e2vs4lhiafdbbtl3duxfuzv2eja
```

Note the bare CID: the `#<cid>` form is an input form for run/check/eval, and `fetch` takes the
CID alone.

## Offline: check and compile without the network

Two flags refuse every network fetch; references resolve from the block store, the record
registry, the refs file and the file system only:

```sh
eyg check --offline app/main.eyg
```

`eyg compile --offline` refuses the same way, and `eyg compile --refs <file>` makes compilation
hermetic: the file is a JSON map of CID to module block, and nothing else supplies a reference.
Run the same `check --offline` on two machines that landed the same bundle and both print the same
type - the resolution is the bytes, not the connection.

## Origins

Two environment variables choose where the hub is:

- `EYG_ORIGIN` - the primary origin (default `https://eyg.run`).
- `EYG_ORIGINS` - semicolon-separated fallbacks, tried in order when the primary does not serve a
  CID. The first origin that returns a CID-verified module wins, so a mirror cannot substitute a
  different module, and a refusal names every host tried.

An origin that is not an origin is a failure, not a silent fallback to the default: a typo must not
quietly mean the hub.

## Trust today

A record landed by `eyg add` carries trust `unkeyed`: what add verified is the content, not the
author. The ladder's tiers are the trust order - a lockfile pin outranks a record, a record
outranks the hub - and an unkeyed add never overwrites a record, so changing a name's resolution
is a deliberate act, never a re-run of `add`. Signed records with trust tiers are planned work;
today the record's job is to make a name resolve without the hub.