---
name: packages
description: How an EYG program finds a module by name - reference forms, the lookup ladder, moving modules between machines with pack and add, pinning resolutions with a lockfile, and what is decided but not yet wired (anchors, qualified names, interface accepts).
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
[syntax guide](/guides/eyg-syntax-guide); these are the forms that matter here:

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

A module that uses a class name where a dictionary belongs must be packed with `--classes <table>`:
the class-dictionary pass runs before hashing, so the bundle carries the resolved selection, not the
hole, and the consumer needs no table. Without the flag the module is packed as written, hole and all.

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

### What the add reports

After the record lands, `add` prints what the package requires of a host - never granted. The
report splits the package's `!`-names by the reachable contract: the names the contract declares
are covered, the rest need a host grant. It names the contract's address - the CID the contract
file's bytes hash to - or says that no contract is reachable and the checker's default table is
the premise. The name list is a proof, derived by walking the bundle's blocks: derived, not
stored, because the IR carries no requirements field - the blocks the CID names carry it.

The effect row is not part of that proof. The typed effect row depends on the consumer's
declarations, so the report prints it separately, labelled **declared effects (under your
declarations)**: a statement about the effects the blocks perform under the declarations in
scope, not a function of the module alone.

The report closes with what the local attestation store already carries for the landed CID -
the resolver's attestation surfacing. The line names a count, or says none: it is a fact about
what the store holds, not a trust verdict. Trust is `eyg attest verify`'s answer: signature,
issuer policy and max age decide, and an unconfigured issuer is reported, never trusted.

### `--contract` - name the premise

The report checks the package against a contract: the file that declares the builtin set, shaped
like `spec/builtins.json` (the [ffi guide](/guides/ffi-overview) describes what a contract
carries). `--contract` names it:

```sh
eyg add hello.eygpkg --as hello --contract ./contracts/hello.json
```

The path form reads the first file that decodes: the override, then `$EYG_BUILTINS`, then the
repository's `spec/builtins.json`. With no file reachable, the checker's default table carries the
names, and the report says so. Every resolved file carries its address in the report.

`--contract` also takes a CID: a contract is content, named by the CID its bytes hash to. The CID
form reads the contract the block store carries under that address - and a CID the store does not
carry is a refusal that names the address, never a silent fall-through to a different premise,
because a check against an unnamed premise is the hole the contract's address closes. Blocks land
only with `eyg add`, so the CID form names a contract that arrived with a bundle.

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
today the record's job is to make a name resolve without the hub. The signed-record machinery is
built and tested in the library, though - see Anchors below.

## Anchors: built, not yet wired into `@name`

The ladder at the top of this page is the CLI's resolution today: `eyg run @hello` goes lockfile,
record registry, hub. The signed-record machinery built alongside it is not yet on that path -
the anchor ladder lives in the library (`loam/resolver`, tested) and has no CLI caller yet. What
exists:

- **The resolver ladder** (`packages/loam/src/loam/resolver.gleam`): anchors in order, then the
cache witness. One rule governs the taxonomy: authority failures (`Unauthorized`, `Stale`) stop
the ladder where they stand; transport failures (`Transient`, `Absent`, `Corrupt`) move to the
next anchor, and after the last one to the witness tier - the last-seen record, if the store
carries its bytes. That is what offline-with-cache means here: not a cache hit in the
performance sense, but the witness answering when every mirror has fallen through.
- **Two anchor tracks.** The HTTPS track (`packages/loam/src/loam/anchor.gleam`, git version A):
the pointer lives at `/_eyg/<name>`, the record bytes at `/records/<cid>`; the record's `prev`
CID chain, monotonic `seq` and ed25519 signature carry the descent proof - the host is transport,
the record is the security unit, and a compromised host can freeze or withhold a record but
cannot forge a transition. The DNS track (`packages/loam/src/loam/dns_anchor.gleam`, DoH
version A): the TXT record at `_eyg.<name>` carries the pointer and serves the pointer only; the
bytes come from the ladder's HTTPS anchors.
- **The transition check**: an update is not believed until its predecessor is produced - store
first, anchors second - re-hashed to the CID the witness pinned, and run through the record's
transition rules. A first contact prints the fingerprint and pins it (TOFU, like SSH); a key
change is validated against the predecessor before it is believed.

What does not exist yet: the wiring. `@name` resolution rides the record split - the publisher
claim and the hub attestation - and the anchor ladder rides with it. Until then, the tiers on
this page are the whole story.

## Decided directions, not yet syntax

Two decisions are made and recorded; neither is presented above as working today, and every
example on this page is grammar and commands that exist now.

### Qualified names (grammar A + C)

The name grammar decision (M1.5) is made: authority-qualified names on the surface (option A),
config-only entries for private names (option C), and bare `@name` kept forever as the hub-legacy
tier. Three tiers, one rule:

| tier | form | locator | discovery |
| --- | --- | --- | --- |
| local alias | `@alice/hello` | the record registry | pack and add |
| key-derived | `@ed25519:<hash>/hello` | the key hash | anchors |
| domain | `@hello.alice.net` | the domain's records | DNS |

The parser does not carry them today: the charset after `@` is lowercase, digits and underscore,
so `@alice/hello` does not parse - this section is the decision, not the syntax. The spikes exist
and were measured (the charset extension costs nothing on sources without `@`, 2.5-4% on
reference-heavy parse wall time); the merge rides with the record schema, which must widen from
bare names to qualified identifiers before the surface can. Under the pick, `@standard.x` becomes
one name rather than a field selection on a package, and keywords are names after `@` - the
consequences are recorded in the M1.5 report.

### Interface accepts and the upgrade rule (version B)

Compatibility is set membership over signed evidence - not a semver claim, and not a subtyping
judgment (the judgment was built and measured; the roadmap's own threshold says do not build it).
Each release can carry an interface block - `{exports, effects, accepts, requires}`
(`packages/loam/src/loam/iface.gleam`; the format is `spec/ns_format.md`) - whose `accepts` list
names prior interfaces the publisher re-elaborated dependents against and tested, each entry
paired with its test attestation. The upgrade rule proposes the newest release whose `accepts`
contains the interface you pinned - newest by the record's publication `seq`, the version token
breaking a tie - and no match is an answer, not an error: the client stays on its pin.

The rule's proof half is not optional: **`accepts` bounds the search; the typechecker in the
consumer's build is the proof.** An upgrade re-elaborates the whole program against the proposed
interface locally and refuses to write on a type error - a narrowed return union becomes a build
error at the match, not a runtime surprise.

Two limits are inherent, not bugs. A publisher cannot test dependents it has never seen: a
`test/v1` entry proves the publisher's own dependents compile and pass, not that every consumer
will. And no interface judgment can see a dependent's match shapes - the category limit the
version-B measurement found. So a consumer whose matches carry catch-all arms gets no type error
on a narrowed union: the behaviour changes silently, and the tests must catch it. The mechanism
does not promise exhaustiveness checking.

A `test/v1` issuer is the publisher by default - self-attestation is usable, not authoritative.
The policy surface displays the issuer and allows "requires a third-party issuer".

The block is not yet wired into the record (that rides the record split), and there is no
`eyg upgrade` command today; the mechanism is the format and the library, and this page will
carry the command when it exists.