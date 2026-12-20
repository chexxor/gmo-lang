---
name: Comparing the package system to familiar package systems
description: How EYG publishing and name resolution compare to npm, PyPI and Cargo - a terminology table, what each system does that EYG deliberately does not, where the comparison breaks, and the open naming questions for the anchor and package tiers.
---

# Comparing the package system to familiar package systems

## Why this page exists

From a distance, EYG's sharing model reads as "npm, but decentralized".
That reading is wrong at the root, and the wrongness is the design. In
npm, PyPI and Cargo, the registry's database is what makes a name true.
In EYG, a module's identity is a content address, a name is a signed
claim anyone can check, and the central store is deliberately *not* an
authority. This page maps EYG's terms onto the systems people already
know, so a reader from npm, pip or cargo can translate - and it records
where the metaphors break, including the open question of what the
anchor tier should be called.

## 1. The short version

Three facts carry the whole model:

1. **Content identity.** A module is an IR document; its CID (the hash
   of its bytes) is its identity. "Verify the hash and you have verified
   the content, whoever served it" (`name_resolution.md`).
2. **Names are claims, not entries.** A name's evidence is a signed,
   sequenced **record chain** held at **anchors** you control. The hub
   at eyg.run is "gateway zero" by convention - "a gateway, not an
   authority - its disappearance must be a non-event".
3. **Check, never trust.** "You check the anchor; it never decides for
   you." Discovery and verification are separate rungs: an index, an
   anchor or a gateway "can mislead you about finding a name, never
   about verifying its content".

The sharing ladder has two rungs plus a carrier: `eyg publish` puts CID
+ IR text on the hub (a legacy name tier that refuses unsound modules
with `422 "unsound"`); `eyg cultivar` writes the signed record at your
directories; `eyg bundle` / `eyg add` move a module plus its import closure
across any channel - the bundle track in `uat/reports/bundle-track.md`
ran a whole transfer against a dead origin, no network at all.

## 2. Terminology comparison

| concept | EYG | npm | PyPI | Cargo |
| --- | --- | --- | --- | --- |
| unit of sharing | module - one IR document | package tarball | sdist or wheel | crate (`.crate`) |
| identity | CID - hash of the bytes | name@version + integrity hash | name@version + hash | name@version + checksum |
| central store | hub - "gateway zero", a name tier, never an authority | npm registry - the authority | PyPI - the authority | crates.io - the authority |
| evidence for a name | signed, sequenced record chain at anchors you control | the registry's database entry | the registry's database entry | the registry's database entry |
| who signs | a signatory - a named key pair | publish tokens; provenance attestations (Sigstore) | accounts + 2FA; trusted publishing (OIDC) | crates.io owners |
| pin / lock | trust pin + lockfile | `package-lock.json` | hash-pinned requirements (`--require-hashes`) | `Cargo.lock` |
| offline resolution | witness tier - the last-seen record answers | package cache | pip cache | vendored sources |
| first contact | fingerprint mode or direct key | TLS to the registry | TLS | TLS |
| versioning | release map (version token -> CID) on a sequenced chain | semver | PEP 440 | semver |

Git is the closest familiar relative of the identity row: commit SHAs
are content addresses exactly like CIDs, and signed tags resemble
records. But git has no name authority at all - a branch name is a
convention, not a claim - which is nearer EYG's "names are claims" than
the registries are.

**The columns are not equivalent.** The EYG column splits roles the
other systems collapse into one word - "the registry" is hub + database
+ authority at once, while EYG keeps hub (convenience), record (evidence)
and anchor (attachment) as three things. Translate the rows, not the
trust model.

## 3. What the familiar systems do that EYG deliberately does not

- **Make the registry the authority.** In npm/pip/cargo, if the registry
  says a name maps to a version, that is the end of the question. EYG's
  hub stores the CID and the IR text - not documentation, not a licence,
  not the inferred type - and is defined as never being an authority.
- **Keep one place to trust.** An EYG name resolves through anchors that
  are independently configured - DNS TXT, a well-known file, a git track,
  a gateway - "so no central name authority" decides. The design's
  lineage is the fediverse (FEP-ef61 portable objects) and did:webvh
  witnesses, not the package registries.
- **Let a name change silently.** A record "can change its mind only by
  publishing a new signed record; every change is sequenced and visible
  to anyone holding the old one".

## 4. What EYG does that they do not

- **Verify bytes, not sellers.** The CID is the proof throughout; a
  gateway "serving the wrong bytes is skipped, not trusted".
- **Resolve offline.** The witness tier - a subscriber's last-seen
  record - answers a resolve when every anchor has fallen through. The
  registries degrade to a stale cache; EYG degrades to verified evidence
  it already holds.
- **Share with no registry in the loop.** A bundle crosses a chat channel
  as a file; the receiving machine installs from the store and lockfile.
  npm can install from a tarball too, but the model assumes a registry;
  EYG's does not.
- **Separate "finding" from "checking".** Everything above follows from
  that one split - which is also where the operational cost lands (next
  section).

## 5. Where the comparison breaks

- **Operation.** `npm publish` / `cargo publish` is one command against
  one service. An EYG name "exists only where someone runs a service"
  (`running_name_services.md`): the publisher chooses anchors and runs
  them. That is the price of no authority, and the guides say so plainly.
- **Maturity.** The registries carry decades of tooling. On this branch
  the qualified name tiers (`@alice/hello`, `@hello.alice.net`) are
  decided but not yet syntax; the parser does not carry them today.
- **The table translates terms, not trust.** A reader who maps "hub"
  onto "registry" and then assumes registry-like authority has imported
  the one thing EYG removed.

## 6. Open naming questions: garden-theme alternatives to "anchor" and "package"

"Anchor" is the shipped term - the CLI carries `--anchor`, the guides
use it 88 times, and `name_resolution.md` gives its etymology ("a point
of attachment ... the way an anchor holds a floating hull"). Two rounds
of alternatives have been collected; the operator decides, if at all.

**Round 1 - the "name and its location" facet:**

- **trellis** - a name's record chain is a vine; the trellis supports it
  and orients its growth. Garden theme, chain-shaped, zero collisions.
- **stake** - plant stake (garden), surveyor's stake (marks the spot),
  stake a claim (name). Verb-able; the crypto "staking" reading is a
  double-edged familiarity.
- **signpost** - points a name to a location; self-explanatory; keeps
  "it points, you check".
- **beacon** - subscribers orient by it; implies reference, not decision.

Rejected in round 1: **locator** (already a defined term in the
three-tier model - "a name resolves by where its locator lives"),
**notary / signet / seal** (the anchor hosts signed evidence, it does
not sign - the name would misdescribe the role), **registry** (collides
with the hub-as-familiar-registry reading the guides work to avoid).

**Round 2 - the "index / dictionary / encyclopedia / address book"
facet, in the EYG garden-and-food theme** (collision-checked against
`guides/`, `packages/gleam_cli/src/`, `eyg_packages/` on 2026-12-17):

- **herbarium** - an indexed collection of labelled specimens; every
  sheet carries name, place and date, which is almost literally what an
  EYG record is. Zero collisions. The encyclopaedia facet's strongest
  candidate - but see the tension note below.
- **garden plan / plot map** - the address-book facet made literal: it
  shows where everything is planted, scales to many names (the fixture
  anchor serves `currency` and `hello` alike), and a map is a claim you
  verify against the territory. Zero collisions ("plot" itself is free).
- **seed catalog** - name -> what it grows into; matches the release
  map's shape. Mild collision: "seed" already appears in the crypto
  sense (private seed, lockfile seed).
- **cookbook / almanac / menu** - strong reference-vibe, weaker
  functional fit: a recipe is a procedure, an almanac is time-shaped,
  while a record is a sequenced pointer. All zero collisions.
- **plant label / marker** - the tiny-pointer match is real (the anchor
  "carries a deliberately tiny pointer"), but "label" is taken 33 times
  over (effect labels) and "marker" mildly (tar end marker, proof
  marker lines).

**The tension note.** Index and dictionary names carry an authority
connotation - an index *tells you what is true* - and EYG deliberately
demoted the hub from authority. Naming the anchor tier "herbarium" or
"cookbook" walks some of that demotion back. Address-book-shaped names
(garden plan, signpost) do not: nobody claims a map decides. And the
anchor's documented job is attachment, not lookup - "it never decides
for you" - so the facet-honest names are plan/signpost-shaped; the
index-facet names are evocative but slightly misdescribe.

**The lean (2026-12-17).** The operator likes **garden map** for this
tier: a map shows where named things live, and a map is a claim you
verify against the territory, which keeps "it points, you check" intact.
Still a lean, not a decision; the cost note stands.

**Round 4 - the connected system (2026-12-17, operator direction).**
The operator likes **cultivar** (for "package") and **garden map** (for
"anchor") and wants terminology that connects them - one system, not two
garden words. The connected set, collision-checked the same way:

- **cultivar** - the user-facing named unit (replaces "package"). The
  ICNCP etymology: a named variety maintained by propagation, its name
  part of its identity. Expert word - a general gardener says "variety".
- **garden map** - the lookup tier (replaces "anchor"). Shows each named
  cultivar's current claim; a map is verified against the territory.
- **planting** - the user-facing face of a **record** (the spec keeps
  "record"): a signed, sequenced statement - which cultivar, which
  planting number, propagated from the previous planting, which
  specimens it yields at each version. Free (the tree's only "planting"
  is this page).
- **specimen** - the user-facing face of a **module**: the bytes,
  verified by their own content (the CID) "whoever served it". Free.
- **bare-root** - the shape of a **bundle**: cuttings of a cultivar,
  wrapped, crossing any channel with no soil and no network. Free
  ("dispatch" has a TUI echo; "dispatch" stays out).
- **provenance** - no rename needed: already EYG vocabulary with exactly
  this meaning ("the provenance that vouched for it", `packages.md`),
  and already a garden/herbarium word. The bridge.
- **pin** - survives untouched: its shipped etymology is already "map
  pinning".

The story in one paragraph: you claim a **cultivar**; each **planting**
is a signed entry in its chain, and the chain is the cultivar's
**provenance**; the **garden map** shows each named cultivar's current
planting and never decides; **specimens** verify by their own content;
a **bundle** is a **bare-root** dispatch; you **pin** the map.

What the system deliberately does NOT rename: **record** (the spec
noun, by the two-noun design), **hub**, **gateway**, **witness**,
**signatory** - lineage-borrowed words whose etymologies are already
honest (FEP-ef61, did:webvh, ledger), and the vocabulary page's
discipline ("each earns its place by doing one job") says leave them
alone. A garden rename that forced theme onto lineage words would break
the very discipline `name_resolution.md` section 1 practices.

Status: direction recorded, not decided; the cost note stands.

**Round 5 - the botany/agriculture precision check (2026-12-17).**
Question: does moving from gardening to botany or agriculture give more
accurate terms? Collision-checked; verdict below.

- Botany sharpens the name-semantics layer - it is the science of plant
  naming, and its nomenclature machinery is about fixing what a name
  means: **protologue** (the publication that fixes a new name) ~ the
  genesis record; **accession** (a registered numbered entry with full
  provenance) ~ the record; **isotype** (the duplicate that verifies a
  name when the original is lost) ~ the witness tier; **pedigree** ~ the
  record chain. All free in the tree.
  - Cost: specialist vocabulary - deeper jargon than "cultivar". The
    vocabulary-page discipline ("each earns its place by doing one job")
    cuts against words a reader cannot parse.
  - Misdescription trap: in botany a name is anchored to a physical
    **type specimen** (bytes); EYG's anchor is a pointer and the CID is
    the verification - so "type" fits the module role, not the anchor's.
- Agriculture sharpens the ledger layer:
  - **field book / pedigree record** - the farmer's own dated ledger;
    honest about self-certification (no authority; others trust by
    checking the book). Fits EYG's self-signed record best of all.
  - **seed lot + certification tag** misdescribes: the tag is issued by
    a certifying authority - the authority model EYG deliberately
    removed.
  - **manifest** is taken (39 hits - EYG's own manifest concept); a bill
    of lading is paperwork, and a bundle carries bytes.
- Verdict: no wholesale switch. Keep the garden skeleton (cultivar,
  garden map, planting, bare-root, pin) as the comprehensible layer;
  adopt **pedigree** surgically - the cultivar's pedigree is its record
  chain - free and precise glue; consider **accession** if the record's
  user-facing face should read ledger-like rather than "planting".
  Note the **isotype ~ witness tier** analogy for the concept; keep the
  word "witness" (the did:webvh etymology is already honest).

**The summary table (2026-12-17).** Where the brainstorm lands, mapped
to the shipped terms:

| current term | role | best option | where it comes from | status |
| --- | --- | --- | --- | --- |
| package | the named unit | **cultivar** | garden - ICNCP: a named variety maintained by propagation; the record chain is its lineage | operator lean |
| anchor | lookup tier; holds the current claim; never decides | **garden map** | address book - shows where named things live; a map is verified against the territory | operator lean |
| record | the signed, sequenced claim | **planting** (event) or **accession** (ledger) | garden / botany precision | spec keeps "record"; user-facing face open |
| record chain | the lineage of claims | **pedigree** | botany - generation-by-generation lineage | proposed glue |
| module | the content-addressed bytes | **specimen** | botany - verified by its own content | proposed gloss |
| bundle | the closure shipment | **bare-root** | horticulture - cuttings shipped with no soil, no network | proposed gloss ("manifest" taken; bill of lading is paperwork) |
| pin | fixes one key as the only key | **pin** | shipped etymology is already "map pinning" | keep - connects to garden map for free |
| provenance | who vouched | **provenance** | already EYG vocabulary and a garden word | keep - the bridge |
| witness | the last-resort record | **witness** | did:webvh lineage; concept rhyme: **isotype** | keep word; note the analogy |
| gateway, hub, signatory | door / gateway zero / signing principal | keep all | lineage-borrowed, honest etymologies | keep |

Theme winners, one line each: name-and-location -> signpost / beacon /
trellis / stake (superseded by the garden-map lean); index / encyclopaedia
/ address book -> herbarium / garden plan (garden map won); package
alternatives -> cultivar / plot (cultivar won, precision over coherence);
precision check -> pedigree adopted, accession considered, isotype
footnote; rejected: seed lot (implies authority), manifest (taken),
protologue / holotype (jargon).

**Round 6 - horticulture deepened, and other fields (2026-12-17, after
the summary table).** Digging further into horticulture yields additions
that pass the vocabulary test (comprehensible + honest etymology + one
job); all collision-free:

- **transplant** ~ `eyg add` on a new machine; verb-able, familiar.
- **seed bank / gene bank** ~ the witness tier and the store: preserved
  verified copies that answer when the current source fails (rhymes with
  isotype).
- **heirloom** ~ the hub-legacy tier: heirloom varieties are the
  traditional, community-preserved ones - "legacy" made warm.
- **succession** ~ the record chain: plantings in sequence over time.
- **sport** (bud sport) ~ a fork: a mutation that becomes a named
cultivar of its own.
- **sowing / mother plant** ~ genesis: the first record is the sowing.
- **companion planting** ~ dependencies (weak, noted). **clone** is
  viticulturally precise but carries the software connotation - noted,
  not adopted.

Other fields worth a targeted look, ranked by expected value, each with
its standout find and its risk:

1. Legal / land records - **indenture**: a deed written twice and torn
   apart; verification by matching torn edges is signature verification.
   Risk: archaic, authority overtones.
2. Cartography / surveying - **gazetteer** (a dictionary of place names,
   literally name-and-location) and **plat** (a real term for a parcel
   map). Risk: gazetteer is obscure; benchmark and datum collide with
   software usage.
3. Archives / library science - **colophon** (the production statement
   carried beside the artifact) and **shelfmark** (a location id).
   Pairs with accession and provenance.
4. Metrology - a **traceability chain** back to a **primary standard**:
   the most precise account of verified lineage. Risk: jargon.
5. Viticulture / forestry - **cru** (a named site), seed provenance
   (already bridged), seed orchard. Horticulture's cousins.
6. Heraldry - **blazon** (a unique formal description). Obscure; low
   priority.

The distributed-ledger / fediverse etymologies are already in the
vocabulary (FEP-ef61, did:webvh, "logs and ledgers"); no research needed.
One rhyme to note: Certificate Transparency logs are append-only public
logs of signed entries - the record chain's structural twin.

Discipline verdict: other fields supply precision by analogy - isotype is
the model, keep the word and note the rhyme - not primary terms. The
garden skeleton stays the comprehensible layer; the strongest new
additions are horticultural: transplant, seed bank, heirloom, succession,
sport, sowing.

**Round 7 - the verb-and-noun pass (2026-12-17).** The operator liked
transplant, succession, seed bank (maybe), and asked for a pass over
verbs and nouns to adopt. Collision-checked against `guides/`, CLI source
and `eyg_packages/`.

Operations where EYG already owns a good native verb stay native; the
garden term enriches as analogy at most: verify/check, store, select,
resolve, publish, add, fork (sport/seedling are the analogy), merge
(graft/inosculation are the analogy), pin (already a garden word),
trace/follow/consult. Killed by EYG's own vocabulary: **lift** (effect-
lifting, 53 hits - the interpreter core), **divide** (int_divide),
**execute** (168 - program execution), **combine** (combinators),
**layer**, **pack**, **join**, **select**, **store**. fork and merge are
native CLI terms (fork refusal, lock --merge) - the garden words beside
them are analogies, not replacements.

Free verbs worth adopting, by operation:

- genesis / name registration: **sow** (the sowing is the first planting),
  **plot** (plot the name on the map); legal/archival variants **enrol**,
  **accession**, **indent** (the torn-deed ceremony - verification by
  matching edges).
- publish a version: **propagate** - the cultivar's core verb; free.
- install: **transplant** (operator-liked), bed in, pot.
- bundle / ship: dig, harvest (lift is taken).
- verify / mismatch / refuse: the idioms **true to type** (verified
  against the standard), **off-type** (a specimen that does not match -
  EYG's type mismatch), **rogue** (refuse the off-type). All free.
- fork: **sport**, **seedling** (a seedling is genetically distinct from
  its parent - the divergent fork).
- merge / key rotation: **graft** (a new scion onto the old rootstock),
  **inosculation** (trees grafting themselves - natural merge).
- retire: **deaccession** (precise archival term), uproot / deadhead /
  prune (harsher, ambiguous).
- trial / test: **trial** (near-free), **harden off** (free - no security
  usage in this tree; acclimatise before transplanting).
- preserve / witness: **bank** (seed-bank a verified copy).

The standout find is the idiom set: EYG's checker gains a complete
horticultural vocabulary - verify -> true to type; mismatch -> off-type;
refuse -> rogue. A specimen that is off-type is rogued out; a CID that
verifies is true to type.

Verdict: adopt as primary verbs - sow, plot, propagate, transplant,
graft, sport, bank, deaccession, rogue, harden off; as idioms - true to
type, off-type, indent, inosculation, isotype; everything else stays
native.

**The to-update list (2026-12-17).** Terms the operator has signalled
for change, each mapped to what it replaces. (garden map, planting,
chain, rootstock are NOT here - they are under active objection; see the
brainstorm that follows this list.)

| garden term | replaces | where it lands |
| --- | --- | --- |
| sow | genesis act | `eyg cultivar init` - the sowing is the first record |
| cultivar | package | the named unit; `eyg cultivar` family |
| succession | record-chain ordering | the seq ordering of a name's records |
| pedigree | record-chain lineage | the previous-record CID link |
| consumer | consumer/subscriber split | settle on ONE (guides say consumer, UAT says subscriber) |
| transplant | `eyg add` | install/acquire - SUPERSEDED by **procure** (operator pick, SBOM/vendor-trust rationale) |
| directory | anchor | the lookup tier - operator pick (plain, public-infrastructure framing) |
| bank | store/witness preservation | verb: bank a verified copy |
| verified copies | store blocks / witness records | the preserved, CID-checked artifacts |
| deaccession | (gap - no shipped term) | retiring a cultivar; closest today: "the name is frozen" |

**Round 8 - direction shifts (2026-12-17, under review, not final).**

- Anchor tier: **seed library** (garden-coherent, community-maintained
  catalog of named varieties) OR **directory** (plain, public-infrastructure
  framing, no theme). Operator likes both; pick on coherence-vs-clarity.
- Add step: drop **transplant** (ownership objection); a marketplace
  concept is preferred - candidates **acquire / check out / draw**.
  ("purchase" is wrong - EYG has no money; "fetch" is already an EYG term.)
- Record: **planting / field book** fails the first-contact test (needs the
  listener to accept the farming frame first). Likely keep **record**; the
  field book survives only as a deeper analogy, not a term.
- Rootstock / key rotation: garden terms are a stretch here; the precise
  frame is the **DID / verifiable-credential** model (a persistent
  identifier plus rotatable verification methods) - which is EYG's own
  did:webvh lineage - or plain "the name" + "key rotation".

**Round 9 - the naming principle, and decisions (2026-12-17).**

The naming principle (operator): **theme the high-level ideas; do not
theme established, precise computer-science terms.** "Package manager" is
not a precisely defined term with widely known best implementations, so
theming our conception of a package manager is suitable. EYG is not
inventing a new way to do public-private keys, so it should not invent
new terms for that - unless a technical term is relatively unknown or
hard to understand. Corollary: never pick a word so far from the target
domain that it confuses, especially where established CS vocabulary
already exists and is widely understood.

Under this principle:

- **Dropped** (stray too far / established terms exist): rootstock, graft
  as load-bearing terms for key rotation (public-private keys are an
  established domain - use "key rotation", "verification method", or
  plain "the name"); planting / field book (needs the farming frame first).
- **Validated** (package management is the loose domain, or the word is
  plain): cultivar, directory, chain, procure, succession, pedigree,
  deaccession, sow.
- **Boundary cases to watch**: bank (seed bank is garden, but "store" /
  "witness" are established-ish) and sow (near "genesis") - both sit
  close to the line and may be revisited under the principle.

Decisions: anchor tier -> **directory**; add step -> **procure**;
**chain** stays; **record** stays; rootstock/key rotation -> technical
terms.

Colloquial -> precise mapping: the docs should carry a mapping from the
approachable/themed words to the precise technical concepts, with precise
terms canonical for the CLI and spec and the approachable words as the
guide-level entry point.

**Round 3 - alternatives to "package"** (the named unit itself;
collision-checked the same way on 2026-12-17 - all zero except "patch",
which is out: 14 hits plus the software-patch echo):

- **cultivar** - the technically precise horticultural term: a named
  variety maintained by propagation, its name part of its identity. An
  EYG record chain is literally a propagation lineage - each record a
  signed taking from the previous - so this carries the deepest etymology
  of any candidate. Caveat: jargon, and clumsy in a command
  ("eyg cultivar init").
- **plot** - a named parcel of land; pairs directly with garden map,
  whose plots are exactly what a map would show. Registering a name reads
  as claiming a plot; the record chain reads as the plot's planting
  history. Caveat: a plot is a place, not a thing.
- **allotment** - a named, claimed, tended plot; the closest everyday
  match to what name registration is. Caveat: the UK welfare reading may
  land wrong.
- **crop** - what is grown and harvested; simple, food-and-garden.
  Caveat: a crop is a yield in time, not a standing lineage.
- **variety** - plain-language cultivar. Caveat: generic, carries no
  lineage meaning.
- **scion** - a graft cutting attached to a rootstock; obscure, but the
  graft image (a named cutting fixed to a base) is apt.
- **stock** - free of collisions, but the rootstock-and-inventory double
  reading collides with the store.

One design fact conditions any of these: the system already speaks two
nouns on purpose - "the command speaks the user's noun, the package you
are registering, while the artifact keeps the spec's noun, a record"
(`name_resolution.md`). A theme rename replaces the user-facing noun
only ("eyg plot init" while the spec keeps "record"), or both - a
decision of its own.

**The cost note.** Both renames are coordinated surface changes.
"Anchor" carries the `--anchor` flag, ~271 occurrences in the shipped
CLI binary's help surface, 88 guide occurrences, the world model, and
the UAT transcripts. "Package" is wired further: the `eyg package
init|publish|show` command family, the hub schema ("stores modules,
packages and signatories"), and the guides. Until the operator decides,
the shipped terms stay, and any chosen name should arrive with a
one-line etymology the way every word in `name_resolution.md` section 1
does.

**Round 10 - the settled plan (goal mxs25n1a-taux4m, 2026-12-17).**

The operator confirmed the scope and the shape of the reconceptualization
via questionnaire. Settled decisions:

- **Scope**: the full user-facing surface - CLI command and flag renames,
  help text, the six end-user guides, and the CLI tests. `spec/ns_format.md`
  is held for separate sign-off and is not part of this pass.
- **Command structure**: `cultivar procure <name>` is the user-facing
  sourcing command - resolve a name from the directory and land it.
  `add <file>` stays as the low-level file command. `trust` and `bundle`
  stay top-level.
- **Descriptor**: "cultivar (package)" annotated inline at first use and
  in key help lines, so newcomers always see the conceptual mapping.
- **CLI shape**: the `package` command group becomes `cultivar`
  (init / publish / show / resolve, plus procure); `--anchor` becomes
  `--directory`.
- `chain` and `record` stay as shipped.

The change table. Row 8 is held, not current; rows 1-7 and 9-10 are the
work. Each row carries one sample line from the user-facing material it
changes.

| # | Change | Where | Sample line |
| --- | --- | --- | --- |
| 1 | `package` group dispatch becomes `cultivar` | `packages/gleam_cli/src/eyg/cli/args.gleam` | `["cultivar", ..rest] -> record_args(rest)` |
| 2 | new `cultivar procure <name>` subcommand; `add` stays top-level | `packages/gleam_cli/src/eyg/cli/args.gleam` | `["cultivar", "procure", name, ..] -> procure_args(name, rest)` |
| 3 | usage/help strings renamed `package` -> `cultivar`, descriptor at first use | `record.gleam`, `add.gleam`, `resolve.gleam`, `args.gleam` | `"usage: eyg cultivar resolve <name> --directory <origin> ..."` |
| 4 | `--anchor` flag becomes `--directory` | `args.gleam` (flag parsing + help), `resolve.gleam`, `record.gleam` | `["--directory", directory, ..rest] -> resolve_flags_go(rest, ResolveFlags(..flags, anchor: Some(directory)))` |
| 5 | six guides: anchor -> directory, package -> cultivar, descriptor at first use | `guides/use/name_resolution.md`, `running_name_services.md`, `publishing_modules.md`, `packages.md`, `key_custody.md`, `consuming_shared_modules.md` | `A cultivar (package) is a named, propagated unit ...` |
| 6 | guide tests follow the renamed commands | `packages/gleam_cli/test/eyg/cli/package_cli_guide_test.gleam`, `command_guide_test.gleam` | `assert args == Cultivar(...)` |
| 7 | CLI tests follow the renamed commands and flags | `add_test`, `args_test`, `attest_test`, `blame_test`, `bundle_test`, `diff_show_test`, `ffi_test`, `library_team_test`, `lock_wiring_test`, `package_cli_guide_test` | `assert parse(["cultivar", "init", "hello"]) == Ok(...)` |
| 8 | ~~spec `ns_format.md` vocabulary~~ | `spec/ns_format.md` | HELD - separate sign-off, not part of this pass |
| 9 | the deaccession term added (a cultivar retired from the directory) | `guides/use/key_custody.md` + the guides that discuss retirement | `Retiring a cultivar is deaccession: ...` |
| 10 | consumer-vs-subscriber standardized (guides lean consumer; UAT transcripts use subscriber) | the six guides | `The consumer of a cultivar ...` |

## 7. Sources

EYG side, all on this branch as of 2026-12-17: `guides/use/publishing_modules.md`,
`guides/use/consuming_shared_modules.md`, `guides/use/name_resolution.md`,
`guides/use/running_name_services.md`, `guides/use/packages.md`,
`uat/reports/anchor-track.md`, `uat/reports/bundle-track.md`. Other
systems: their public documentation as of 2026-12-17 - npm's integrity
and provenance docs, PyPI's trusted publishing and 2FA docs, the Cargo
book's lockfile and publishing chapters. The comparison is a snapshot;
the systems evolve, and this page's date is part of its claim.