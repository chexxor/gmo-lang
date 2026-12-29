---
name: Using modules other people published
description: How to reference, inspect, and trust a published EYG module, where its documentation lives, and how to send a fix back.
languages: EYG, GMO
---

# Using modules other people published

## Why this guide exists

Every published EYG module is a content address. That makes sharing dependable, but it also
means the usual habits - "look at the repo", "read the README", "file an issue" - sit outside
the thing you actually installed. This guide says what you can verify from the address, and
what you cannot.

## The five ways to name a module

| reference | text form | stable? |
| --- | --- | --- |
| `Content` | `#baguqe...` (a CID) | yes - immutable |
| `Package` | `@standard` | no - resolves to the latest release in the local cache |
| `Version` | `@standard:3` | yes for that release, resolved at evaluation time |
| `Pinned` | `@standard:3:#baguqe...` | yes - packet, version and CID together |
| `Relative` | `import "./lib/http.eyg"` | no - workspace-local; rewritten to `Content` when published |

See [`guides/use/workspace_modules.md`](/guides/workspace-modules) and the References section of
[`guides/learn/syntax.md`](/guides/eyg-syntax-guide).

A `Package` reference names a **packet** - EYG's word for the named, published
unit other systems call a package. Every page that uses the term says `packet`
at its first use; the full mapping from the approachable words to the precise concepts is
in [`guides/use/comparing_package_systems.md`](/guides/comparing-the-package-system-to-familiar-package-systems).

## Inspect before you run

```sh
eyg fetch baguqeera22cbouedtv3bzhajvp66ib6ichytfrid6osjpskyzthoivta6yyq   # the IR JSON
eyg check -c '#baguqeera22cbouedtv3bzhajvp66ib6ichytfrid6osjpskyzthoivta6yyq'
eyg eval  -c '#baguqeera22cbouedtv3bzhajvp66ib6ichytfrid6osjpskyzthoivta6yyq'
```

`fetch` prints the module's IR. `check` runs inference over it. `eval` runs it.

Two things that surprise people:

- **A module can be addressable and unrunnable.** `Vacant` is a real node with a real CID, so
  unfinished code can be saved, shared and diffed. Running it aborts. That is intentional
  (see [`guides/internals/ir.md`](/guides/the-eyg-intermediate-representation)), but it is the reason a downloaded artifact may not run.
- **Dependencies are frozen at publish time.** When a module was published, every `@package`
  reference it contained was resolved and rewritten to a pinned release
  (`languages/gmo/packages/gleam_cli/src/eyg/cli/share.gleam:165-189`). So what a module needs is always
  inside its own DAG.

## What you can verify today

| claim | how |
| --- | --- |
| the bytes are the program the address names | the CID is sha2-256 of the DAG-CBOR encoding of the IR (`languages/gmo/packages/gleam_ir/src/eyg/ir/cid.gleam:8-22`) |
| the module type-checks | the hub ran `infer.pure()` over every module in the bundle before accepting it (`languages/gmo/packages/hub/src/hub/modules/controller.gleam:65-118`) |
| the release was made by the claimed identity | the ledger entry is signed by a signatory, chained by `previous` and `sequence` |

## What you cannot verify today

- whether the documentation matches the code - the hub stores no documentation at all
  (`languages/gmo/packages/hub/priv/migrations/20260401191017-create_module_table.sql`);
- which toolchain or dialect produced the module - the IR document carries no version;
- which repository the module came from - there is no origin field;
- whether a module is what you are looking for - the hub has no search route, only
  `GET /modules/<cid>` and `GET /packages/pull`.

Those four gaps are written up as proposals in
[`docs/world/proposed/`](https://github.com/CrowdHailer/eyg-lang/blob/main/docs/world/proposed): `ir-version-attribute`,
`attestation-record`, `repository-architecture`, `publish-check-gate`, `origin-resolution`.

There is also no install step on the hub's own terms: `run`, `check` and `compile` write
nothing to disk. They resolve
references from an empty cache in the process that runs them, so the same module is fetched again
on the next invocation. The deliberate exception is `eyg packet procure <name>`: it resolves
a name from the directory and lands the module in the local block store, verified, so later
runs resolve offline from the store. `origin-resolution` proposes a content-addressed local store and a
`GET /modules/<cid>/releases` lookup, which is what an editor or language server would read.

## Finding the documentation today

There is no hub-side documentation, so the practice is:

1. `eyg fetch <cid>` to see the IR, and read the module's own labels - record field names and
   builtin names are the closest thing to a signature.
2. Find the repository by the packet name. For modules from this repository, that is
   `eyg_packages/<name>/`; each package has a README and tests.
3. Treat anything on the repository as **mutable**. It is not covered by the CID, and it can
   change after you install.

## Sending a fix back

The hub does not accept republishing a module under the same address
(`languages/gmo/packages/gleam_ir/src/eyg/ir/tree.gleam:49`). A fix is a new release:

1. Start from the CID you are using, so you know exactly which code you are changing.
2. Edit the source in your own checkout, and test it with [aok](/guides/writing-tests-with-aok).
3. Publish a new release under a packet you own (`eyg publish <packet> <file>`; see
   [`guides/use/managing_signatories.md`](/guides/managing-signatories) for the identity side).
4. Say what you changed, and against which CID. That is a `fixes: #baguq...` statement in the
   pull request description - the closest thing to a structured link that exists today. Once
   the ledger can carry attestations, this becomes a machine-readable edge instead of prose.
