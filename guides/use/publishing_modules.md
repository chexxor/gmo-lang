---
name: Publishing and maintaining modules
description: How an EYG module is made, published, and maintained - the publish path, what the hub stores, and what it does not store yet.
languages: EYG, GMO
---

# Publishing and maintaining modules

## Why this guide exists

Publishing an EYG module is not uploading a file. It is publishing a **content address**, and
the address is the program. The rules that follow all come from that one fact, and none of
them are visible from the CLI help.

## The short version

1. A module is an IR document. Its CID is its identity.
2. `eyg publish` pins every dependency, builds a CAR bundle, uploads it, and the hub refuses
   anything unsound (`422 "unsound"`).
3. What the hub stores is the CID and the IR text. It does **not** store documentation, a
   licence, the IR dialect version, or the type it inferred.
4. The hub is a **legacy name tier, never an authority**. A name's evidence is its signed
   **name record** at a directory you control, produced by `eyg packet` - a different command,
   a different rung of the sharing ladder, and `eyg publish` neither writes nor reads it.

## Before you publish

**Test it.** The repository's own gate is `eyg script entry.eyg` from the root, which runs every
suite in `eyg_packages/`. Tests are written with
[aok](/guides/writing-tests-with-aok).

**Mind the dialect.** `run`, `check`, `eval`, `compile` and `parse` apply the opt-in dialect:
`"""` string blocks and the class-dictionary elaboration pass
(`languages/gmo/packages/gleam_cli/src/eyg/cli/internal/opt_in.gleam:31-42`). `share` and `publish` do not -
they call `source.parse_input`, which is the default dialect
(`languages/gmo/packages/touch_grass/src/touch_grass/source.gleam`). A module that uses classes or triple-quoted
blocks must be published as elaborated IR - the output of the elaboration pass, not the text you
wrote. On this branch the pass is `eyg elaborate` with a class table
(`languages/gmo/packages/gleam_cli/src/eyg/cli/elaborate.gleam`); the prebuilt binary has no
class pass, so build the CLI from the branch if you need it.

This is the gap recorded in
[`docs/world/proposed/publish-dialect-parity.md`](https://github.com/CrowdHailer/eyg-lang/blob/main/docs/world/proposed/publish-dialect-parity.md).

## What `eyg publish` actually does

```sh
eyg signatory initial personal          # once; see guides/use/managing_signatories.md
eyg publish mypackage ./index.eyg
```

Step by step, in the code:

| step | where | what happens |
| --- | --- | --- |
| signatory check | `languages/gmo/packages/gleam_cli/src/eyg/cli/publish.gleam:18-32` | exactly one local signatory, and the hub must have granted it ownership of the packet name |
| parse | `languages/gmo/packages/gleam_cli/src/eyg/cli/share.gleam:30-40` | default dialect; local `import` paths are read and parsed |
| pin | `share.gleam:165-189` | every `@package` and `@package:version` is resolved against the local cache and rewritten to a fully pinned release |
| bundle | `share.gleam:50-56`; `languages/gmo/packages/gleam_hub/src/eyg/hub/client.gleam:177-186` | the module and its dependency modules are encoded as CAR v1 blocks, the root being the module's CID |
| gate | `languages/gmo/packages/hub/src/hub/modules/controller.gleam:65-118` | each module in the bundle is run through `infer.pure()`; any error means `422 "unsound"` and nothing is stored |
| ledger entry | `languages/gmo/packages/gleam_hub/src/eyg/hub/publisher.gleam:9-27` | a signed entry is appended: `sequence`, `previous`, `signatory`, `content: Release(package, version, module)` |

The published module is therefore a **closed DAG of CIDs**: nothing in it can refer to a
mutable name.

**And there is no local analysis step - that is the gap.** `eyg publish` parses and bundles
without type-checking: the signatory check, the parse, the pin and the bundle run locally, and
the first `infer` runs on the hub, in the gate above. A module that fails the gate is refused
after the upload round trip, with the refusal named (`HTTP 422: unsound`). Run `eyg check` before
you publish - it runs the same inference locally, before the network. Note that `check` is
stricter than evaluation about holes: a module carrying a `todo` - even in a branch evaluation
never reaches - fails `check` with "code incomplete". Fix the hole or accept that the practice
package's suite, not `check`, is its contract.

## The record tier: `eyg packet`

The sharing ladder (`.ai-work/code-sharing-situations.md`) runs workspace → localhost →
friend → team (private git directory + key) → **stranger** (signed namespace record). The
stranger rung is what `eyg packet` implements. A **packet** is EYG's word for
the named, published unit other systems call a package; its **name record** is a signed,
hash-chained document that says *this name's releases are these CIDs, and this token is the
latest*, placed at a **directory** - an HTTP origin the publisher controls. The record is the
evidence; everyone can verify it without trusting the directory or the hub.

**The relationship to `eyg publish`, stated once.** `eyg publish` stays the hub upload
command: it pins, bundles, uploads, and the hub gates the module. It resolves names against
the hub's release chains, never against directories. `eyg packet publish` is **not** an alias of
`eyg publish`, and `eyg publish` does not write records - the two commands share nothing but
the signatory store. A packet may live in the hub tier, the record tier, or both; the hub
remains a convenience tier, and a record at a directory is what a stranger can verify.

| command | what it does |
| --- | --- |
| `eyg packet init <name> --key <alias> --release <token>=<cid>` | signs the genesis record (seq 1, at least one release is required); with `--directory <origin>` it places the record, without it the signed bytes stay local and the output prints where they are and how to place them |
| `eyg packet publish <name> --release <token>=<cid>` | extends the chain: seq bumps, the release map appends, the successor is signed by the record's active key and placed the same way |
| `eyg packet show <name>` | renders the local chain, re-verifies every signature against the signatory store and every link with `ns.verify_transition`; a tampered chain exits 1 with the problem named |

Placement is two writes, in the directory's order: **POST the envelope bytes** to
`/records/<cid>` first, then **PUT the pointer** `{"rec": "<cid>", "key": "<keyid>"}` to
`/_eyg/<name>` (`languages/gmo/packages/loam/src/loam/anchor.gleam`). Bytes first, pointer last - a
pointer naming bytes that are not there yet is a broken resolution, while bytes without a
pointer are an orphan nobody resolves. A failed placement rolls the local writes back; the
POST is idempotent, so a retry is safe. The bearer token comes from the environment variable
named by `--token-env` (default `EYG_ANCHOR_TOKEN`) - never from a flag, never from a record.

The rules the ceremony enforces (`languages/gmo/packages/gleam_cli/src/eyg/cli/record.gleam`, each pinned
by a test in `languages/gmo/packages/gleam_cli/test/eyg/cli/record_test.gleam`):

- **Keys never leave the signatory store.** The record carries a key id - the hex SHA-256 of
  the ed25519 public key - never key material, on disk or in output.
- **The chain is verified before it is extended.** A tampered envelope refuses `publish`
  with the problem named, and never gets a successor.
- **Releases are append-only.** A token the old record carried may never change CID; asking
  it to is a fork, refused at the command line before anything is signed.
- **Directories are hints, never authorities.** The resolver re-verifies the record's signature
  and the chain on resolution; a wrong or hostile directory cannot make a stranger believe a
  record it did not sign (`guides/use/key_custody.md` covers who holds the key).

### Serving the key: the publisher's duty

Placing the record and the pointer is half of what a stranger needs. The other half is the
publisher's public key, because `eyg packet resolve` verifies the record against a key the
consumer chose, and the consumer needs the key bytes to verify with. The duty, in full:

- Serve the public key at the well-known key path under the directory origin -
  `/.well-known/eyg/keys/<keyid>`, where `<keyid>` is the key id the record names: the hex
  SHA-256 of the ed25519 public key bytes. The bytes are text: PEM (the
  standard key-file format), or the hex of the raw key.
- Serve each release's module at the well-known module path - `/.well-known/eyg/modules/<cid>` -
  so first contact lands the module with the record. The bytes are believed by their hash, never
  by their home. The bytes are the module's IR block - the content-addressed JSON the CID names -
  not the `.eyg` source text: resolve hashes what it fetches and refuses anything that does not
  hash to the `<cid>` ("the directory served bytes that are not <cid>"). To get the block:
  `eyg bundle --entry <file> --out <name>.eygpkg` then `eyg add <name>.eygpkg` lands it in your
  local block store, and `eyg show <cid>` prints exactly those bytes as its first line - serve
  that line without its trailing newline (resolve hashes byte-exactly, so a trailing newline
  is refused as "bytes that are not <cid>"), and the trailing `record:` line is not part
  of the block. `eyg fetch <cid>` does not help here: it
  fetches from the hub origin, not from the local store.
- Tell your consumers the fingerprint - the key id above - out of band: a channel the directory
  does not control. The fingerprint is what the resolve ceremony decides with; the wire only
  transports. A fingerprint that travels through the directory is not out of band. Mind which
  fingerprint that is: `eyg signatory show` prints a different one - the hub tier's id over the
  key's DER encoding - which the resolve ceremony refuses. The one consumers need is the
  record tier's key id, the hex SHA-256 of the raw public key bytes, the same string the record
  names and the well-known key path carries. Key ids are uppercase hex and the resolve ceremony
  compares case-sensitively, so hand the consumer the uppercase spelling the record carries: a
  lowercase variant is refused ("nothing is pinned"), and the refusal names both spellings.
- Never move the private key. The ceremony signs with the signatory store and never exports;
  a second holder gets the same ceremony run on their own machine (`guides/use/key_custody.md`).

The alternative form exists for consumers the publisher cannot hand a fingerprint to: `--key`
supplies the public key directly, and the ceremony checks that it hashes to the key the directory's
pointer names. Either way, one piece of trust comes from outside the wire - that is the design,
not a limitation to route around.

Without `--directory` - for a directory the tool cannot reach, a DNS TXT record or a git repo -
the record is still signed and stored, and the output names the exact envelope path and the
two writes that place it. That is the print-and-instruct path: the bytes are on disk, byte
for byte, and the publisher performs the writes.

## What is stored, and what is not

Stored: `cid`, `source` (the canonical IR JSON), `inserted_at` in `modules`; the uploader's IP
and time in `module_uploads`; the release chain in `package_entries`.

Not stored, today: the documentation, the licence, the toolchain that produced the module, the
IR dialect version, and the type the hub inferred during the gate. Those gaps are the subject
of [`ir-version-attribute`](https://github.com/CrowdHailer/eyg-lang/blob/main/docs/world/proposed/ir-version-attribute.md),
[`attestation-record`](https://github.com/CrowdHailer/eyg-lang/blob/main/docs/world/proposed/attestation-record.md) and
[`repository-architecture`](https://github.com/CrowdHailer/eyg-lang/blob/main/docs/world/proposed/repository-architecture.md).

## Maintaining a module

- A release is a chain entry. Version numbers come from the chain's `sequence`, not from a
  field you set - and a release joins whatever chain its `previous` entry belongs to. The hub does
  not check that `previous` is from the same packet, so a mis-linked release inherits another
  packet's version number.
- A published module's CID cannot change. If the code changes, the CID changes, and the next
  release points at the new one.
- `@name` resolves to the latest pulled release; `@name:3` and `@name:3:<cid>` are stable.
  Prefer pinned references in anything you share.
- Keep the source text in a repository. The hub holds the IR, not the source you wrote, and
  there is no hub-side documentation yet.

## Known gaps

- There is no search endpoint on the hub; you need a CID or a packet name.
- You cannot ask the hub which releases a CID belongs to. `GET /packages/pull` returns the whole
  release chain (`languages/gmo/packages/hub/src/hub/packages/controller.gleam:106-114`) and you search it
  yourself; there is no per-CID route (`languages/gmo/packages/hub/src/hub/router.gleam:13-42`), and the
  `entities` parameter the pull API parses is never applied to the query
  (`languages/gmo/packages/untethered/src/untethered/ledger/schema.gleam:87-103`,
  `languages/gmo/packages/hub/src/hub/packages/data.gleam:135-147`). The SQL already has the column for it -
  `package_entries.module` - it is just not exposed.
- One CID can be released under several packet names: uniqueness is on `(package, version_)`,
  not on `module`, so the reverse lookup is a set rather than a single answer.
- Nothing is installed on the hub's own terms. There is no `install` command - and nothing is
  refetched twice either: what `eyg add` landed (or what `eyg packet procure` resolved and
  landed) is the machine's copy, served from the block store before the hub
  (`languages/gmo/packages/loam/src/loam/execute.gleam:365-386`), so a machine that has the bundle never needs
  the network again. Each invocation's hub cache starts empty; only the store's misses go out.
- The gate's refusal is terse: the hub answers `422 {"reason": "unsound"}` and the CLI prints it
  (`languages/gmo/packages/gleam_hub/src/eyg/hub/client.gleam:152-175` parses the JSON reason). The refusal
  names no module and no inference error - you find which by running `eyg check` yourself.
- Relative references are not preserved. `eyg publish` resolves every `Relative` reference and
  rewrites it to a `Content` reference (`languages/gmo/packages/gleam_cli/src/eyg/cli/share.gleam:103-146`),
  so the published artifact carries no path back to the workspace it came from. `Relative` is
  workspace-local by design (`languages/gmo/packages/gleam_ir/src/eyg/ir/tree.gleam:46-51`).
