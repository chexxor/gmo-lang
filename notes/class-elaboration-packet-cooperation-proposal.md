---
name: class-elaboration-packet-cooperation-proposal
description: Hermetically sealed proposal for external review: what must survive publish/install for EYG class dictionaries, plus a generic bundle-attachments mechanism carrying classes, source, and source maps. Self-contained; no repository history assumed.
date: 2026-12-24
---

# Proposal: class-dictionary cooperation across packets, and bundle attachments

**Status:** proposal for expert review. No implementation has been done.
**How to review:** this document is self-contained. Terms are defined in §2,
current behaviour is stated as fact in §3 (each claim names the file that
proves it), and the design is in §5–§6. §9 asks the reviewer to flag
pitfalls and concerns. Where the proposal makes a choice, the rejected
alternatives are stated (§7), so a reviewer can disagree with evidence
rather than with silence.

---

## 1. The problem

EYG has an experimental, opt-in feature: *class dictionaries*. A
programmer writes a bare class name where a dictionary value belongs,
and a compiler pass ("elaboration") rewrites that name into the
dictionary appropriate for the type at the use site. The feature
works locally but breaks across package boundaries: the information
needed to fill a hole in one packet (package) may be defined in
another, and nothing currently guarantees that information survives
publishing and installation. Separately, published modules carry no
positions or source, so a diagnostic inside imported library code
cannot point at a line the subscriber can read.

This proposal fixes both with one mechanism: a generic,
content-addressed *attachment* system in the bundle format, whose
first tenants are class tables, source text, and source maps.

## 2. Glossary (everything below uses only these terms)

- **EYG** — a programming language whose intermediate representation
  (IR) is the stable interface; surface text is an adapter to IR.
  IR terms are encoded as JSON ("dag-json") and hashed.
- **Block** — the unit of content addressing: payload bytes plus a
  hash-schema *tag* (e.g. `eyg/ir/1`) saying how the bytes are
  decoded. For IR blocks the tag is *not* part of the hashed
  bytes, so identical bytes always have the same CID, forever.
  Attachment blocks (§6) bind the tag as a **CIDv1 codec field**
  (a private-use multicodec code, §6.1), not as hash input:
  `digest = multihash(payload)`, and the codec prefix is what
  distinguishes the same bytes under two tags. Verification is
  *re-hash the payload with the multihash algorithm named by
  the CID and compare*; decoding is per-tag. Because the codec
  is in the CID, unknown codecs verify and are retained, and the
  per-tag decode check is what stops a class table being read
  as source. The attachment index is keyed by `(for, cid)` and
  the tag is a function of the CID everywhere. The store
  re-hashes every block on landing.
- **Module** — a block whose tag is `eyg/ir/1`; its entry value is
  the program's value.
- **Bundle** — a tar archive of a manifest plus blocks. For
  transport a bundle is addressed by its *roots* (the CIDs it
  exists to deliver), never by a CID of the manifest itself.
  The manifest is an inventory and declaration layer, not
  content. A **release** — what a lockfile pins — is addressed
  by a *release descriptor* CID (§6.1): the descriptor binds the
  roots and the exact attachment set, so a lockfile cannot pin
  roots from one release and attachments from another.
- **Packet** — a published, named, versioned collection of modules,
  resolved by name (`@name:version`) to a module CID by the hub
  ("pinning"); lockfiles pin CIDs, not names.
- **Store** — the local, content-addressed cache of blocks landed
  by `eyg add`. The store is *data*, not a cache: when a bundle is
  gone, the store copy is the only copy. Lookups go store-first,
  hub on miss.
- **Hub** — the remote registry that serves modules by CID and
  resolves packet names to releases.
- **Class** — a record *type* shape, e.g. `add(a) = {add: (a, a) -> a}`.
  Classes have no surface syntax; they are declared as data in a JSON
  *class table* (label, parameter index, fields). A **dictionary**
  (or *instance*) is a value of that record type, conventionally
  named `<class>_<head>` (`add_int`, `add_string`), where *head* is
  the constructor head of the type at the use site.
- **Hole** — an unbound identifier named after a class, e.g. the
  `add` in `total(add, 3, 4)`. The elaboration pass infers the type
  at the hole, derives the head, and rewrites the hole to an
  in-scope binding or to a published module whose entry value is
  the dictionary. The pass runs on the *entry program only*, only
  when a class table is supplied with `--classes <table>`.
- **External** — a class-table entry naming a published instance
  module by name and reference. Today the reference must be a CID;
  `@packet:version` names are rejected.
- **Attachment** (proposed) — a non-program block (class table,
  source text, source map, …) carried in a bundle and pointed to
  from the manifest by `{for, tag, cid}`. Attachments are
  declarations, never executable content, never filesystem paths.
- **Source map** — a mapping from a node of a module to a span
  (byte offsets in a source text) in a source text. Nodes have
  no IDs, and a subtree hash is *not* a unique location: the same
  subterm occurs twice in `f(x, x)`. Maps therefore key on an
  **occurrence address**: `(module CID, structural path)` — a
  JSON-Pointer-like path through the term naming the exact
  occurrence. A map is tied to the exact module CID and the exact
  elaboration pass that produced it; a node produced by
  elaboration (e.g. a hole rewritten to a reference) has no
  source origin and degrades rather than pointing at the wrong
  place.

## 3. Current state (facts; file cited for each)

1. `eyg/pkg/1` manifest = exactly three fields, in order:
   `spec`, `roots`, `blocks` (`cid`, `dependencies`). No optional
   fields; packing the same tree is byte-identical.
   (`spec/pkg_format.md`; `languages/gmo/packages/gleam_cli/src/eyg/cli/internal/bundle.gleam`)
2. The store verifies every block as a `dag_json` IR term before
   trusting it, and module lookup returns an evaluated `Module`.
   (`languages/gmo/packages/loam/src/loam/execute.gleam`: `verify_store_block`,
   `lookup_reference`)
3. Elaboration builds its lookup state with `store: None`, unlike
   `check`/`run`/`eval`/`script`, which open the local store.
   (`languages/gmo/packages/gleam_cli/src/eyg/cli/internal/opt_in.gleam:110-135`)
4. Class tables accept instance entries by CID only.
   (`languages/gmo/packages/gleam_cli/src/eyg/cli/internal/class_table.gleam`)
5. Publishing (`eyg share`) parses source and uploads it; it
   never elaborates. Only `eyg bundle` runs the pass, on the entry
   module, and only when `--classes` is given.
   (`share.gleam`; `pack.gleam: elaborate_entry`)
6. Elaboration scope is flat and depth-blind; provenance (which
   packet declared the class or head) is not checked; two
   published entries under one name are reported `Ambiguous`.
   (`languages/gmo/packages/gleam_analysis/src/eyg/analysis/class_/elaborate.gleam`
   header)
7. IR encoding drops node positions: the encoder ignores node
   meta, so published modules carry no spans. A pre-existing
   proposal (`docs/world/proposed/ir-source-bridge.md`) costed
   four remedies and recommended: compute mappings locally first,
   then a content-addressed provenance record beside the term,
   then hub-side query. Putting positions *inside* the hashed
   document was rejected: a comment would change a module's CID.
8. `eyg/pkg/1` has not been publicly released: the format was
   frozen in the initial format-freeze commit, and every occurrence
   outside spec/tests is a local UAT run against a local build.
   (git history; `uat/` reports)
9. **Checked assumption (load-bearing for §5.2).** A dictionary
   parameter type such as `{add: (a, a) -> a}` has a free type
   variable `a`. Structural passing makes a polymorphic library
   function usable only if the checker **re-generalizes at the
   module boundary** (let-polymorphism on import), so one
   imported function can serve at `int` and at `string`. If
   EYG is monomorphic across module boundaries, structural
   passing still works, but only per-instantiation — and the
   guide's promise must say so. This must be verified against
   the checker before implementation, not assumed.

## 4. Goals and non-goals

**Goals**

- A subscriber can use a packet author's instance offline, from
  the local store, with no out-of-band files.
- A free, unbound identifier can never be published. A
  polymorphic library function is not published with a hole:
  its dictionary is an ordinary lambda parameter whose type is
  the class's record type (§5.2). Publishing a library therefore
  never requires elaborating it against one instance set, and
  no "constrained free name" exists to mark.
- Class definitions, source text, and source maps travel with
  the bundle, content-addressed, without changing any module CID.
- Diagnostics inside imported library code can point at source
  lines when a map and source are present, and degrade gracefully
  when they are not.
- The extension point is generic: future dialect features get an
  attachment tag, not a new manifest field each.

**Non-goals**

- No change to the IR, its encoding, or any module CID.
- No surface syntax for classes; the table remains JSON data.
- No new effect (the only channel programs have to the outside
  world). The hub's trust model *does* change: its
  name → descriptor-CID answer (§6.1) is part of the trust
  surface, and O1's signature policy applies there.
- No global-coherence or orphan rule yet (§7.4).

## 5. Design part 1 — fix the existing machinery (no format change)

1. **Open the local store in `elaborate_tree`.** One line:
   `store: Some(store.open(config.dirs))`. `lookup_reference`
   already consults the store before the hub. The store is a
   *fetch* mechanism, not a discovery mechanism (§5.5).
2. **Structural dictionary passing; publish gate rejects free
   names.** A polymorphic library function carries its dictionary
   as an ordinary parameter whose type is the class record,
   e.g. `(d: {add: (a, a) -> a}, x, y) -> d.add(x, y)`. The
   constraint *is* the parameter type, re-derivable from IR
   bytes (§7.5) — nothing is serialized, nothing is marked,
   and no coherence or orphan rule is needed. `eyg share`
   stays non-elaborating and takes no table: a free name is
   *always* a typo, so the publish gate is simply "reject free
   names", fail-closed, offline. The ergonomic sugar (writing
   a bare class name at a call site) applies **only where
   elaboration runs** (`run`, `eval`, `check`, `compile`,
   `script`, `bundle`, `elaborate`) — never in `share`, which
   takes no table and stays non-elaborating. In an elaborating
   command the dictionary source is the entry's own tables and
   override (§5.5) plus in-scope bindings; a bare name with no
   such source is `Undetermined`, not a guess. The adapter must
   propagate spans through the rewrite, or sugar-using files
   lose positions. The elaborated module's CID differs
   from the published module's; reproducibility therefore
   requires the module CIDs, table CIDs, override CID, *and
   the elaborator version* (§5.5).
3. **Accept `@packet:version` in instance entries.** Resolve
   names to CIDs at `add`/lock time, never at elaborate time.
   Elaborate offline from the lockfile, pinning the requested
   name, the resolved CID, and the class-table CID. An explicit
   `--classes` override is a build input: record its CID in the
   lockfile/attestation. No table and unresolved holes is an
   error, not a silent no-op. Keep raw `content` CIDs as an
   escape hatch. In v1 (bundle-only, §6.3) the payload for a
   `@packet:version` entry must have landed via a bundle; name
   resolution happens at `add`, and the payload has to come
   from a bundle — an acceptance test must not assume a hub
   fetch satisfies it.
4. **Document the precedence rule.** In-scope bindings win over
   published entries; an exact `<class>_<head>` hides the
   catch-all `<class>_any`; otherwise duplicate published entries
   are a hard `Ambiguous` error. This is a lexical/specificity
   rule (as in Scala 3's `given`s and Dreyer's `using`
   adoption), *not* a global-uniqueness or coherence guarantee.
5. **Explicit resolution environment.** "The entry packet's
   own tables" means exactly: the `eyg/classes/1` attachment
   entries with `for` = the entry module's CID **in the entry
   release descriptor** (§6.1), plus an explicit `--classes`
   override. Not "any attachment in the store whose `for` is
   the entry module" — a rogue bundle attaching a table for a
   module CID it does not own must not be picked up by sweeping
   the `(for, cid)` index. An attachment whose `for` names a
   module outside the bundle's own closure is retained but
   unreachable. Elaboration never scans the whole store for
   tables. (Direct-only visibility is load-bearing only for
   the entry program's own holes; a dependency's polymorphic
   functions take their dictionary as a parameter and need no
   table.) Record provenance for every selection in the build
   report (deterministic: canonical JSON, no timestamps, no
   absolute paths) and attestation, never in a bundle (it is a
   property of an elaboration run):

   ```json
   {"hole": <occurrence path>, "class": "add", "head": "int",
    "selected": {"packet": "@foo", "version": "1.2.0",
                 "module": "bafy…", "entry_path": ["…"],
                 "via": "table|override|in-scope",
                 "table_cid": "bafy…"},
    "declared_class_by": {"packet": "@foo", "version": "1.2.0"}}
   ```

   Sorted by occurrence address. The report also pins the
   elaborator version, so an elaborated CID is reproducible
   from module CIDs + table CIDs + override CID + tool version.

## 6. Design part 2 — generic attachments in `eyg/pkg/1`

### 6.1 Amending the format in place

Because `eyg/pkg/1` is unpublished (fact 8), the format is amended
rather than versioned. The manifest gains one **mandatory** field,
`attachments` (possibly empty), preserving the no-optional-fields
determinism invariant:

```json
{"spec": "eyg/pkg/1", "roots": ["bafy…"], "release": "bafy…",
 "blocks": [{"cid": "bafy…", "dependencies": []}, …],
 "attachments": [{"for": "bafy…", "tag": "eyg/classes/1", "cid": "bafy…"}, …]}
```

The manifest gains the `release` field (the descriptor CID)
in addition to `attachments`. The descriptor itself travels
as a `blocks/<cid>` tar entry but is **not** listed in the
`blocks` inventory (whose entries are the module closure);
`release` points at it, keeping the manifest the complete
inventory and making "hub `add` reads the descriptor before
fetching a payload" a pure manifest read. A descriptor
missing from a v1 tar, or disagreeing with the manifest's
`roots`/`attachments`, is refused by name.

Payloads travel as `blocks/<cid>` tar entries, decoded by the
tag derivable from the CID (§2). Attachment and descriptor
tags are allocated from the multicodec **private-use range
`0x300000 – 0x3FFFFF`** (never assigned a public meaning),
append-only and never reused, in a registry in
`spec/pkg_format.md`: `eyg/classes/1`, `eyg/source/1`,
`eyg/sourcemap/1`, and `eyg/release/1` are pre-allocated.
EYG attachment CIDs are not expected to decode under
third-party IPLD tooling (unknown codecs are errors there);
only EYG parses them. Ustar arithmetic: a 4-byte private-use
codec + sha2-256 is a 39-byte CIDv1, 63 base32 characters,
64 with the `b` prefix, 71 with `blocks/` — under the
100-character name limit; re-check if the unihash grows.
The manifest remains unhashed,
so no module CID or root changes — but the **attachment set
is authenticated by a release descriptor**: `eyg/release/1` is
a canonical-JSON block `{spec, roots, attachments}` (plus the
declared name/version and a per-packet-name sequence number
`seq`, strictly increasing; signing authenticates content,
`seq` orders releases — name/version alone does not, and
semver ordering is a convention, not a rule) whose CID is the
identity of the release.
The lockfile pins **one descriptor CID per release** (and one
per dependency edge), so roots and attachment set cannot be
mixed across releases. A signature, when present, is detached
over the descriptor CID, never over the content; signature
verification policy is explicit (see §9). `attachments` entries
are unique per `(for, tag)`; duplicates are refused. Entries
are sorted canonically, the JSON encoding is canonical (fixed
key order, no machine-dependent bytes), and the tar is
normalized (sorted entries, fixed mtime/mode, zeroed uid/gid,
no symlinks or path traversal; explicit caps on manifest
bytes, per-block bytes, entry count, and total uncompressed
bytes, with named errors on exceed. The caps are
transport-level: a module over the per-block cap must already
be in the store, not packed. `blocks/<cid>` must fit the
100-character `ustar` name field or the pack is refused).
The new parser rejects unknown top-level manifest fields with
a named error (`UnknownManifestField(name)`) — that strictness,
not the field requirement itself, is the guard against old/new
parser divergence. This is an explicit pair of rules, not a
contradiction: unknown *top-level* field is fatal; unknown
*attachment tag* is retained (verify by re-hash, §2).
Unknown tags are *retained* on `add` and by GC, but a semantic
attachment a module requires (e.g. its class table) must be
present and valid, or elaboration errors — it is not "ignored"
when the module needs it. A dialect that does not support
classes simply never reads `eyg/classes/1`.

### 6.2 First tenants

| Tag | Payload | Consumer |
|---|---|---|
| `eyg/classes/1` | class definitions + instance entries (`@packet:version` entries allowed, §5.3), canonically encoded per C4 so table CIDs are reproducible across machines | elaboration pass; `--classes` still overrides |
| `eyg/source/1` | the user-written bytes, unnormalized, of the block named by `for` (the text may have been transformed by sugar/elaboration; `for` is the IR module CID) | diagnostics, debuggers |
| `eyg/sourcemap/1` | occurrence-address → span entries (offset + length into the exact bytes of the named `eyg/source/1` block; header names the source CID; paths defined against the canonical dag-json encoding of the named module CID) | diagnostics, debuggers |

Source is **opt-in per publish**, never by default: source can
contain comments, secrets, third-party code, and licence
obligations an author cannot foresee. A source map may exist
without its source (it still gives line/column), but maps are
sanitized — no filesystem paths — and their presence is
warned about, since they leak identifiers and structure. A
missing map degrades to today's behaviour (no positions), never
an error. Maps key on occurrence addresses (§2), not subtree
CIDs.

### 6.3 Store and hub consequences

- Verification becomes tag-aware: the hash check is universal
  (and tag-bound for attachments); the decode check is per-tag.
  `verify_store_block` today requires `dag_json` terms and would
  reject every attachment.
- A new raw fetch, `lookup_attachment(for, cid) -> bytes`
  (the tag is a function of the CID, §2), distinct from module
  `lookup_reference` (which returns an evaluated `Module`). A
  persisted attachment index keyed by `(for, cid)` is required:
  a bare `cid` lookup loses which module the attachment
  belongs to, and GC needs the persisted attachment graph, not
  just the tar manifest. The hub needs a raw-bytes path; its
  current return path parses modules. In v1 (bundle-only),
  `eyg add` reads the descriptor first: if `attachments` is
  non-empty it refuses with a named error naming the packet
  and the offending attachment count, without fetching a
  single payload.
- `eyg add` lands attachments and their index entries; garbage
  collection's root set is the lockfile's pinned descriptor
  CIDs (plus explicitly kept entry modules), not "bundles";
  unknown tags are retained verbatim.
- **Association risk — addressed.** The descriptor (§6.1)
  binds the attachment set; the lockfile pins descriptor CIDs.
  A signature, when present, is detached over the descriptor
  CID. Verification policy for signatures is an open operator
  question (§9).

## 7. Alternatives considered and rejected

1. **Positions inside the hashed IR document** — rejected: any
   source edit changes the module's CID, invalidating every pin
   and cached block.
2. **`eyg/pkg/2` with a `classes` field** — rejected for now:
   the format is unpublished, so amending `pkg/1` costs nothing;
   and a classes-only field is not a generic extension point.
3. **Hub-side table attachment** — kept only as a bridge: it
   fails the offline case that part 1 exists to fix.
4. **Global coherence / orphan rule** (Rust-style: only the
   packet owning the class or head may define its instance) —
   deferred: `External` records only name + reference, not an
   owner. `Ambiguous` is the interim rule.
5. **Storing instance types alongside modules** — rejected: types
   are re-derivable from IR bytes; a stored copy invites drift.
6. **Inline `metadata` field instead of attachment blocks** —
   rejected: inline JSON cannot be independently fetched, cached,
   or verified by hash, and each feature would need its own
   field and freeze.
7. **Subtree-CID source maps** — rejected: the same subterm
   occurs twice in `f(x, x)`; a CID is not an occurrence address.
8. **Elaborate-time name resolution and whole-store table
   scanning** — rejected: non-reproducible, offline-hostile, and
   ambient. Resolution happens at `add`/lock time against an
   explicit resolution environment (§5.3, §5.5).
9. **Label-carrying constraints** (publishing a constraint as
   `(class label, defining packet)`) — rejected: it
   reintroduces table visibility, provenance rules, and the
   coherence question declined in B2. Structural dictionary
   passing (§5.2) needs none of them.

## 8. Implementation order and acceptance tests

1. Part 1 (store, publish gate, lock-time name resolution,
   resolution environment, precedence docs) — no format change.
2. Source-map keying, locally first: compute occurrence-address
   maps by re-parsing local source, before any format wiring.
   Independent of the class-table work.
3. `attachments` field: `bundle.gleam` writer/parser + agreement
   checks; tag-aware store verification; `lookup_attachment` +
   persisted attachment index; `add`/GC handling. Tests: pack
   with/without attachments is byte-identical across machines;
   unknown tag retained; wrong hash refused; attachment survives
   `add` offline; manifest attachment swapping refused;
   duplicate `(for, tag)` refused; same bytes under two tags
   get distinct CIDs; an uninstalled packet's table is invisible
   to elaboration; elaboration is reproducible offline from the
   lockfile *and* the elaborator version; GC after manifest
   loss retains indexed attachments; old-reader-meets-new-manifest
   is refused by name (unknown field); the lockfile records only
   the descriptor CID and roots + attachments derive from it;
   source offsets survive non-ASCII source; tar caps refuse
   with a named error; hub refusal names the packet and the
   offending attachment count; manifest/descriptor mismatch is
   refused; a rogue attachment for a foreign module is
   ignored; a sugar-using file keeps a span at the bare class
   name; one imported dictionary function is used at `int` and
   at `string` (re-generalization, §3.9); an unknown codec is
   retained *and* verified; with two releases of the same
   module in the store, only the descriptor's table is
   consulted; a descriptor missing from a v1 tar is a named
   error.
4. Tenants in order: `eyg/classes/1`, then `eyg/source/1` +
   `eyg/sourcemap/1` (diagnostic renders a caret inside an
   imported module; absent map → today's output, exit code
   unchanged; duplicate subtrees map to distinct occurrences).

## 9. Decisions and remaining open questions

Decisions C1–C5 and B1–B5 are recorded, with options and
rationale, in
`class-elaboration-packet-cooperation-decisions.md` (operator,
2026-12-24, as revised after the second critique): keep
`eyg/pkg/1`; source opt-in via separate flags; no elaborate-time
hub fallback; frozen canonical encoding; byte-offset spans;
direct-only table visibility with provenance; no coherence
claim; structural dictionary passing for polymorphic
libraries; bundle-only v1 with hub refusal; descriptor
mandatory, signature detached and optional. Decisions O1–O6
are recorded in
`class-elaboration-packet-cooperation-decisions-2.md`
(operator, 2026-12-24): trust root per packet name, verify
when configured, refuse unattested only when policy says so;
descriptor in the bundle as a `blocks/<cid>` entry and
served by name from the hub, same CID; build report in the
project directory, deterministic (canonical JSON, no
timestamps or absolute paths), attestation references its
CID; structural passing with the bare-name sugar desugared
in the source adapter, elaborating commands only, never
`share`; private-use codec registry `0x300000–0x3FFFFF`,
pre-allocating `eyg/classes/1`, `eyg/source/1`,
`eyg/sourcemap/1` and `eyg/release/1`; conservative tar
caps (manifest ≤ 64 KiB, per-block ≤ 16 MiB, entry count
≤ 512, total uncompressed ≤ 64 MiB) with named errors (§6.1).

Decisions Q1–Q3 are recorded in
`class-elaboration-packet-cooperation-decisions-3.md`
(operator, 2026-12-24): verify-first on re-generalization
(§3.9), the old-reader test as a hard gate before the
`attachments` field work, and the trust-root lifecycle in v1 — rotation,
revocation and `seq`-ordered rollback, with freshness
(withholding detection) deferred to a v2 gate
(superseding the earlier v2 deferral; mechanisms as
decided in
`class-elaboration-packet-cooperation-decisions-4.md`,
which also pre-commits monomorphisation-on-import if
the §3.9 check fails). No further operator decision
remains. Implementation may
proceed in the §8 order, with the sugar update in the same
wave as the structural-passing work (O4), subject to the
Q1 check before the `eyg/classes/1` tenant and the Q2
gate before step 3.

## 10. Evidence base

EYG facts: files cited inline in §3. Research grounding (for
the design choices in §5.4 and §7.4): Wadler & Blott, *How to
make ad-hoc polymorphism less ad hoc*, POPL 1989; Bottu,
*Coherence of Type Class Resolution*, ICFP 2019 (elaboration
coherence requires unique dictionaries in the intermediate
language); Dreyer et al., *Modular Type Classes*, 2007
(definition vs. adoption via `using`, non-overlap on adoption);
Rust Reference, Implementations (orphan rule / coherence);
Scala 3, Given instances (lexical scope, specificity); Idris 2,
Interfaces (non-overlap, constructor-headed instances); OCaml,
Functors (classes as signatures, instances as modules).
