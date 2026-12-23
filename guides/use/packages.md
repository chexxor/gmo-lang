---
name: packages
description: How an EYG program finds a module by name - reference forms, the lookup ladder, moving modules between machines with bundle and add, sourcing a name from a directory with cultivar procure, pinning resolutions with a lockfile, and what is decided but not yet wired (directories, qualified names, interface accepts).
group: Tooling
order: 275
---

# Cultivars and names

This page exists because a program that imports another module by path breaks the moment the file
moves: the path no longer resolves. EYG gives a module two durable identities - a **name** a human
chooses and a **CID** its bytes hash to - and this page covers the whole journey: what a reference
is, how a name resolves, how to move a module to another machine (`bundle`, `add`), how to source
a name from a directory (`cultivar procure`), and how to pin
what a resolution means (`lock`).

## References

A reference names the module that another module imports. The grammar lives in the
[syntax guide](/guides/eyg-syntax-guide); these are the forms that matter here:

| Reference | Meaning |
| --- | --- |
| `#baguqeera…` | A content reference: the module whose bytes hash to this CID. |
| `@hello` | A cultivar (package) reference: the latest resolution of the name `hello`. |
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
3. **The hub.** A name nothing local knows resolves by pulling the cultivar's latest release from
   `$EYG_ORIGIN`.

A `#<cid>` content reference skips the name tiers: the **block store** answers first - every block
is re-hashed to its CID on every read, so a corrupt block is an error, never a silent fall-through -
and only a miss goes to the hub. A relative `import` is the file system's answer and never leaves
the machine.

This ladder is what makes the friend scenario below work offline: once a bundle is added,
resolution never needs the network again.

## `eyg cid` - the CID without the upload

`eyg cid` prints the root CID of a module: the same number `eyg share` uploads under and
`eyg bundle` reports, because all three run the same loader over the same bytes. Nothing leaves the
machine.

```sh
eyg cid hello.eyg
```

An import the closure cannot resolve locally - a `@pkg` reference with no cached release - halts
the run with the reference named; `cid` does not guess what the entry meant.

## `eyg bundle` - a module and everything it imports

A bundle is one file: the entry module's block and the blocks of its local import closure, each
named by the CID its bytes hash to, plus a manifest that states the spec. The hub never sees a
bundle - a bundle is content to hand over; the hub resolves names, it does not ship bundles.

```sh
eyg bundle --entry hello.eyg --out hello.eygpkg
```

The command prints the root CID. The entry is a file, `-` for stdin, or a `#<cid>` / `@<pkg>`
reference. A reference the closure cannot resolve locally halts the bundle with the reference named.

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

After the record lands, `add` prints what the cultivar requires of a host - never granted. The
report splits the cultivar's `!`-names by the reachable contract: the names the contract declares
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

The report checks the cultivar against a contract: the file that declares the builtin set, shaped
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

## Using the cultivar

After the add, an app imports the cultivar by name:

```eyg
@hello
```

Saved as `app/main.eyg`, that is a complete program:

```sh
eyg eval app/main.eyg
```

It prints the cultivar's value. The import inside the cultivar resolves from the same store the
bundle landed in, so the closure travels with the bundle.

To call the cultivar's functions, bind the exports with a destructuring `let` - the same form the
syntax guide teaches for records - and apply them: `let {rent_payment, split} = @currency`, then
`rent_payment(salary, 30)`.

What the binding carries is the cultivar's own answer: a cultivar exports whatever its top-level
expression returns, so a record of functions binds by field, and the cultivar's source is the API
surface until a doc names the exports. `uat/projects/rent-budget/main.eyg` is the worked example:
it imports `@currency`, computes a rent payment and a percentage-bucket split, and evaluates.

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
cultivar union instead of conflicting. Mark the file in `.gitattributes`:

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

## `eyg cultivar resolve` - first contact with a stranger's cultivar

The commands above move content that already lives on your machine: a bundle handed over in chat,
a lockfile that pins what a resolution meant. `resolve` is the first-contact ceremony. A stranger
was told three things - a **name**, a **directory origin** (the site where the publisher's pointer
and record live), and the publisher's **key fingerprint** (or the key itself) - and the ceremony
turns those three things into a verified, pinned, usable cultivar.

```sh
eyg cultivar resolve hello --directory https://directory.test --fingerprint <keyid>
```

The fingerprint is the hex SHA-256 of the publisher's public key, and the publisher tells it to you
out of band - a channel the directory does not control. Key ids are uppercase hex, and the
comparison is case-sensitive: the ceremony checks what you were told against the pointer's key and
against the hash of the key it serves, as exact strings, so a lowercase fingerprint is refused
("nothing is pinned") and the refusal names both spellings. `--key <pubkey>` is the alternative form:
supply the key directly instead of fetching it, and the ceremony checks that the key you supplied
hashes to the key the directory's pointer names. The two forms are alternatives; the command refuses
to take both, and refuses a name with neither.

The order of trust is the design's whole point: **the fingerprint decides, the wire only
transports.** The ceremony runs in this order:

1. Fetch the pointer - what the directory says the name resolves to, and which key it names.
2. Fetch the key, from the well-known key path under the directory
   (`/.well-known/eyg/keys/<keyid>`), and check that it hashes to the fingerprint you were told.
   In `--key` form, check the supplied key against the pointer's key instead.
3. Climb the resolver ladder: the pointer and the record are fetched again, and the record's
   signatures are verified against the key you chose. The ladder is the single verification
   truth - nothing is believed before it runs.
4. Fetch the latest release's module by CID and check the served bytes against their hash.

Every fetch happens before every write: a refusal leaves the filesystem untouched and nothing is
pinned. The refusals are named, never silent - a wrong fingerprint names the key the pointer
carries against the one you were told; a key served at the directory that does not hash to the
fingerprint names the lie; an existing pin refuses an overwrite unless `--force` says otherwise;
and a name with no key at all gets a usage refusal, because the key is the one piece that cannot
come from the wire.

What lands: the record in the record store, the pin (the key, the directory it was seen at, and the
sequence number the record was seen at - the high-water that makes every later record below it a
rollback refusal), a last-seen entry in the witness tier, and the module in the block store under
its CID. Later runs of the ceremony answer through the witness tier when the
directory no longer serves the record bytes - the last-seen record answers,
re-verified by name and CID. A run with an unreachable directory is refused:
the ceremony still fetches the pointer and the key from the directory. What
also lands: the record-registry entry - the verified record joins the
name-keyed registry under trust `Keyed`, so `@hello` in a program resolves
offline after the ceremony (`eyg eval @hello` answers from the registry; the
ladder still reads `module`, never `trust`). What does not land: a lockfile
entry - an app that imports the cultivar by name still lands a bundle with
`eyg add` (see Directories below for the full picture).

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
is a deliberate act, never a re-run of `add`. The signed-record tier is built and wired into
`eyg cultivar resolve` (first contact above) and `eyg upgrade` (re-resolving a pinned name); the
record's job on the plain `@name` ladder is still to make a name resolve without the hub. See
Directories below, and the trust limits in the model page ("Trust limits").

## Directories: built; wired into `eyg cultivar resolve` and `eyg upgrade`, not into `@name`

The ladder at the top of this page is the CLI's resolution of `@name` today:
`eyg run @hello` goes lockfile, record registry, hub. The signed-record machinery
built alongside it is on a different path: the directory ladder (DNS TXT, well-known
files, the HTTPS/git track, gateway carriage, domain binding, the witness tier)
is wired into `eyg cultivar resolve` (first contact with a stranger's cultivar,
above), into `eyg upgrade`, which re-resolves a pinned name through the trust
ceremony, and into `eyg trust`, which pins the key a name's records must be
signed by. The witness sidecar mechanism rides `eyg cultivar init|publish`.
What is not wired: `@name` references - they still ride the lockfile ->
record registry -> hub ladder above.

The model - the directory tracks and their precedence, the authority-vs-transport
taxonomy, the trust pin and its rollback and fork rules - is documented in
[`guides/use/name_resolution.md`](/guides/name-resolution); the services a directory operator
runs are in [`guides/use/running_name_services.md`](/guides/running-name-resolution-services).

Terminology note: the older "witness tier" (the resolver's last-resort
last-seen record, part of the cache) is not the "witness sidecar" of
`guides/use/name_resolution.md` (publisher-carried external evidence beside a record,
never a resolution requirement); the model page reconciles the two.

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
| key-derived | `@ed25519:<hash>/hello` | the key hash | directories |
| domain | `@hello.alice.net` | the domain's records | DNS |

The parser does not carry them today: the charset after `@` is lowercase, digits and underscore,
so `@alice/hello` does not parse - this section is the decision, not the syntax. The spikes exist
and were measured (the charset extension costs nothing on sources without `@`, 2.5-4% on
reference-heavy parse wall time); the merge rides with the record schema, which must widen from
bare names to qualified identifiers before the surface can. Under the pick, `@standard.x` becomes
one name rather than a field selection on a cultivar, and keywords are names after `@` - the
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

The block is not yet wired into the record (that rides the record split), and the accepts-rule has
no command enforcement yet: `eyg upgrade` exists - it re-resolves a pinned name through the trust
path - but it does not check the accepts rule. The mechanism is the format and the library, and
this page will carry the check when it exists.

## Worked example: pantry_wordcount

`examples/pantry_wordcount/` is a complete app built only on the `pantry`
prelude, resolved through the package manager exactly as this page
describes: serve its `repository/` directory, run `eyg cultivar resolve
pantry` with the fingerprint from the repository, then `eyg script
main.eyg` prints `the pantry counts the pantry: 5 words`. Its
`entry.eyg` tests are wired into the repository `entry.eyg`, so the
example is exercised by the root suite. Start at
[`examples/pantry_wordcount/README.md`](../../examples/pantry_wordcount/README.md).