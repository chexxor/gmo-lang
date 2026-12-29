# EYG Content Addressing vs Unison, and the Relative-Import Question

Audience: EYG maintainers and collaborators. Companion document to
`research/module-import-system-analysis.md` (distribution & registry research);
this document covers the *addressing model* questions.

Date: 2026-12-13. Codebase state: `origin/main` @ `619ecd59` unless noted.

Conventions: **[FACT]** = verified against the codebase or a linked source ·
**[INFERENCE]** = our reasoning, labeled as such · **[OPEN]** = unresolved.

The two questions this document answers:

1. How does EYG's content addressing relate to Unison's function-level
   content addressing — theoretically, roadmap-wise, and for an ideal EYG design?
2. Do file-path relative imports fit the "all EYG expressions are CIDs" model,
   should they stay supported, and what limitations must be documented if they do?

---

## 1. Baseline: verification of the prior research

Prior research is adopted as the baseline. Each major claim was
re-checked; status below.

| # | Prior claim | Status |
|---|---|---|
| 1 | Unison definitions are identified by a 512-bit SHA3 hash of their syntax tree, excluding all names | **Verified.** Unison docs: "a 512-bit SHA3 digest of a term or a type's internal structure, excluding all names" (<https://www.unison-lang.org/docs/language-reference/hashes/>). Minor precision: docs say "internal structure", not literally "syntax tree" — same substance |
| 2 | Named arguments become positional variable references (`#arg1`); dependencies replaced by their hashes; transitive closure baked into the address | **Verified** (<https://www.unison-lang.org/docs/the-big-idea/>) |
| 3 | Names are disposable metadata / "pointers to addresses"; re-pointable forever (refactoring model) | **Verified** (big-idea; <https://www.unison-lang.org/docs/tour/_big-technical-idea/>: names may change, "the definition associated with a hash never changes") |
| 4 | Payload is the AST, stored in a codebase database | **Verified** (LWN: "append-only, content-addressed database", <https://lwn.net/Articles/978955/>) |
| 5 | Philosophy post: "Hash references of AST fragments… closure serialization" | **Verified** (<https://crowdhailer.me/2025-01-24/eat-your-greens-a-philosophy-for-language-design/>). Note the original contains a typo ("fully described there dependencies"); quoted verbatim here |
| 6 | "A programming language for humans": dependencies "identified by the hash of the module's contents" | **Verified** (<https://crowdhailer.me/2026-06-08/a-programming-language-for-humans/>) — module granularity, stated plainly |
| 7 | Syntax guide: reference is "an immutable content-addressed module identifier" | **Verified** (`guides/syntax.md`, References section, on `origin/main`) |
| 8 | IR spec: IR is valid dag-json; "References are encoded as Content IDentifiers (CIDs)" | **Verified** (`spec/README.md:40-42`) |
| 9 | Roadmap: "Stable content address for expressions" (delivered 2025-03-10), DAG-JSON, IPFS, decentralised package management | **Verified** (<https://eyg.run/roadmap>) |
| 10 | Author keeps trusted central name-resolution as a security feature; `@bank` "should always point to the same code otherwise it's a security risk for users" | **Verified** — roadmap "Open source license decision", **Delivered 2026-03-19** (<https://eyg.run/roadmap>). The prior research lacked the date and delivery status |
| 11 | Pending "Sign package release" roadmap item: users sign releases with account keys; consumers verify "without relying on the authority of EYG" | **Verified**, status Pending (<https://eyg.run/roadmap>) |
| 12 | "Removing fragility" talk (2025-05-12): three pillars = effect types, structural typing, deterministic dependencies | **Verified** (<https://crowdhailer.me/2025-05-12/removing-fragility-with-eyg/>) |
| 13 | No place where the EYG author directly compares himself to Unison | **Still OPEN** — no such statement found in this research pass either |
| 14 | "Unison's hash is only meaningful inside Unison's codebase" | **[INFERENCE]** retained — well-supported by the bespoke-hash facts below, but it is interpretation |

---

## 2. Gap research: new findings

### 2.1 Unison hashing specifics (gap: "what exactly is hashed?")

- **[FACT]** Hash = 512-bit SHA3 digest of the *internal structure* of a term or
  type, excluding all names; textual form is **base32Hex** Unicode encoding
  (<https://www.unison-lang.org/docs/language-reference/hashes/>). (LWN's
  "base-32 hash format" description is imprecise; the docs are authoritative.)
- **[FACT]** Variable names never affect hashes because bound variables are
  referenced positionally; an earlier Unison writeup explains this as De Bruijn
  indices — `id x = x` and `identity a = a` hash identically
  (<https://www.unison-lang.org/blog/writeup-of-our-first-unison-meetup/>).
- **[FACT]** *Mutually recursive definitions* are the interesting edge case:
  Unison treats a recursion cycle as a single hashing unit — recursive calls
  inside the cycle are replaced by the cycle's De Bruijn index, elements are
  hashed individually, sorted into canonical order, the cycle structure is
  hashed, and each definition receives a positional hash like `#ccc.0`,
  `#ccc.1` (<https://www.unison-lang.org/docs/usage-topics/general-faqs/>).
  Any EYG design moving toward definition-level hashing must solve this same
  problem (EYG's IR uses `!fix` for recursion, which changes the shape of the
  problem but does not remove it).
- **[FACT]** Data constructors hash to `#typehash#constructor-index`
  (<https://www.unison-lang.org/docs/language-reference/literal-hash-references/>).

### 2.2 EYG author statements beyond the prior research

- **[FACT]** Roadmap "Stable IR format" (delivered 2025-03-10): the explicit
  rationale is "A stable encoding of the IR is required to give stable hash
  references", and the goal "any program will continue to work indefinitely"
  via backwards-compatible IR changes (<https://eyg.run/roadmap>). This is
  EYG's answer to Unison's "definitions never change" — achieved by IR stability
  rather than a hash database. Prior research had this right.
- **[FACT]** Roadmap also carries pending items directly relevant here:
  "Structural code diffs" (Pending), "Editor for large programs" (In progress),
  "Native runtime" (Pending; Rust or Zig, WASM-friendly). None announces
  definition-level addressing.
- **[FACT]** Philosophy post additionally lists "A minimal AST, it should be
  easy to re-implement interpreters or compilers" and "tierless programming" —
  goals that favour small, whole-document artifacts over fine-grained hash
  graphs.

### 2.3 Could EYG's dag-json support fragment/expression-level CIDs?

- **[FACT]** The IR already encodes references with CIDs inside the document:
  `{"0": "#", "l": cid}` for content references and
  `{"0": "#", "p": …, "r": …, "l": cid}` for releases (`spec/README.md` node
  table); the decoder maps `#`/`@` node keys to `Content`/`Package`/`Version`/
  `Pinned`/`Relative` (`languages/gmo/packages/gleam_ir/src/eyg/ir/dag_json.gleam:116-141`).
  So *the node format for "this child is elsewhere, by hash" already exists.*
- **[FACT]** EYG's own dag-json library already has IPLD's link primitive:
  `let link = (cid) -> { object([json.field("/", json.string(cid))]) }`
  (`eyg_packages/eyg/dag_json.eyg:53-54`). The building block for
  cross-block references is present.
- **[FACT]** But hashing today is block-level: a module is serialized to one
  dag-json block and hashed whole (`cid.from_block`,
  `languages/gmo/packages/gleam_cli/src/eyg/cli/share.gleam`; header in
  `eyg_packages/eyg/cid.eyg`). There is no chunking of a module into
  inter-linked blocks, and no encoding in the IR for "this subtree is its own
  addressed unit with its own hash field alongside its content".
- **[INFERENCE]** Fragment-level addressing is therefore *format-feasible but
  architecturally absent*: the dag-json codec and the `#` node exist, but
  moving to Unison-style definition hashing would require (a) a canonical
  extraction rule for hashable subgraphs (excluding locations/meta annotations,
  which EYG nodes carry), (b) recursion-cycle handling à la Unison's `#ccc.n`,
  (c) a store that persists and fetches sub-blocks (IPLD chunking), and (d) a
  migration of module CIDs, which are currently the published identifiers.
  The roadmap's phrase "content address for **expressions**" plus the
  philosophy post's "AST fragments" suggest direction of travel; nothing
  shipped states definition-level addressing as a plan. **[OPEN]**

### 2.4 Newer developments

- **[FACT]** Unison 1.0 released; runtime, distributed evaluation, and Unison
  Share stabilised (<https://www.unison-lang.org/unison-1-0/>). A third-party
  summary confirms "512-bit hash computed from its structure plus all its
  dependencies' hashes"
  (<https://byteiota.com/unison-1-0-content-addressed-code-hits-production/>).
- **[FACT]** EYG side: no definition-level addressing item on the roadmap as of
  this research pass; the addressing-related items are delivered (stable IR,
  stable content address) or hub-side (Sign package release, Pending).

---

## 3. Theory, roadmap, and ideal design

### 3.1 Where the models genuinely diverge

The prior research's bottom line survives verification, sharpened:

- **Atom of identity.** Unison: the *definition* (function/type), individually
  hashed, in a nameless global address space. EYG: the *module document* (a
  dag-json block), addressed by a standard CID; functions are nodes within it.
  Editing one function changes the whole module's CID in EYG; in Unison it mints
  one new definition hash and leaves callers untouched until refactoring.
- **Hash substrate.** Unison: bespoke SHA3-512 over nameless internal structure
  — meaningful only inside Unison tooling. EYG: CIDv1 + dag-json — a web-native,
  IPFS-routable, tool-agnostic address. **[INFERENCE]** This is a deliberate
  trade: EYG gives up zero-cost fine-grained sharing in exchange for
  interoperability and standards-based distribution.
- **Names.** Unison abolishes naming authority. EYG *preserves* it as a feature:
  the roadmap's licensing entry states `@bank` must always point to the same
  code "otherwise it's a security risk for users" (delivered 2026-03-19). CIDs
  provide integrity; the hub provides name stability; the pending signing item
  aims to let consumers verify releases "without relying on the authority of
  EYG". **[INFERENCE]** EYG's theory is defensive: content addressing as a
  confidence mechanism for small artifacts, not as an operating system for code.
- **What it buys.** Unison: no builds, no dependency conflicts, distributed
  computation, typed durable storage. EYG (author's stated use-cases): makers
  escaping dependency hell ("hash of the module's contents"), programs that work
  indefinitely (stable IR), closure serialization, supply-chain resilience.
  EYG's target user writes glue scripts, dashboards, automations — programs
  whose natural sharing unit really is a module, not a function.

### 3.2 What EYG's use-cases actually demand

**[INFERENCE]** From the "humans" post: EYG serves home-cooked software, single
maker, small programs. For that domain:

- Module-granularity addressing is *sufficient*: a script's dependencies change
  as a whole, and the pain point was version drift, not sharing individual
  functions.
- Function-level hashing would add cost (cycle handling, chunked storage,
  migration) with little benefit to the stated user — and would weaken the
  standards-based story (a bespoke definition-hash space is exactly what Unison
  has and EYG's CID choice avoids).
- Where finer granularity *would* pay: large shared libraries (`@standard`
  growth), faster incremental sync in a browser editor, and cheaper dependency
  updates. The roadmap's "Editor for large programs" (in progress) is the first
  place this pressure will show.

### 3.3 Ideal-design path if EYG ever goes finer-grained

**[INFERENCE]** If EYG moves toward definition/expression-level addressing, the
lowest-friction path — Unison's model grafted onto CIDs — would be:

1. Keep module CIDs as the published/package identity (no breaking change).
2. Add an optional IR node encoding: "this expression is *also* independently
   addressed", hashed as a canonical subgraph (strip locations/meta; handle
   `!fix` recursion cycles explicitly).
3. Use IPLD links (`{"/": cid}`, already constructible in `dag_json.eyg`) for
   cross-module fragment references, with an IPLD-aware store chunking modules
   into linked blocks.
4. Let tooling (editors, sync) fetch fragments opportunistically while the
   module CID remains the verification root.

This preserves every current invariant (`#cid` = module checksum; publish rules;
hub signing) while adding Unison-like ergonomics on top. Nothing on the current
roadmap commits to this; it is offered as the ideal-design answer to the
theoretical question, not a prediction.

---

## 4. Relative imports and the "everything is a CID" model

### 4.1 How relative imports work today (verified)

- **[FACT]** Text form: `import "path"` — string literal only, "no support for
  dynamic import" (`guides/syntax.md`, `guides/workspace_modules.md`).
- **[FACT]** IR: `ir.Relative(location: String)` — one of five reference kinds
  (`languages/gmo/packages/gleam_ir/src/eyg/ir/tree.gleam:53-60`); dag-json encoding carries
  the location string (`languages/gmo/packages/gleam_ir/src/eyg/ir/dag_json.gleam:141`).
- **[FACT]** Resolution: relative paths resolve from the directory of the
  importing file; inline (`-c`) sources resolve against CWD; absolute paths pass
  through; escapes are rejected ("invalid relative path outside filesystem")
  (`languages/gmo/packages/loam/src/loam/source.gleam`, `resolve_filepath`;
  `execute.lookup_relative`, `languages/gmo/packages/loam/src/loam/execute.gleam:191-192,296`).
- **[FACT]** Cycle-checked at load time (`share.gleam`, `check.cycle_check`).
- **[FACT]** `eyg share` rewrites every `Relative` reference into a `Content`
  reference and uploads the bundle (`share.gleam`, `do_load`); publishing
  requires content+pinned references only
  (`guides/workspace_modules.md`: "To publish an EYG module it must contain only
  content references and pinned releases").
- **[FACT]** The IR doc comment explicitly scopes `Relative` to "the workspace
  running the program… often the filesystem but can be other things i.e. the
  location can be cells in a spreadsheet" (`tree.gleam:51-52`).

### 4.2 Why they conflict with the "everything is a CID" model

- **[FACT→analysis]** A relative import is a *location*, not a *content*
  address: the same `import "./util.eyg"` denotes different bytes in different
  workspaces, and the same bytes have different addresses after a move or
  rename. Nothing verifies content at resolution time. So a program using
  relative imports does **not** "fully describe its dependencies" in the sense
  the philosophy post claims for hash references — the description is
  *deferred* to `eyg share`, which is when hashes enter.
- **[INFERENCE]** This is coherent, not broken: relative references are the
  *development-time* form and content references the *distribution-time* form.
  The IR keeps them distinct precisely so the transition is a rewrite, not an
  ambiguity. The conceptual model "all EYG expressions are CIDs" is really "all
  *published* EYG modules are CIDs"; relative imports live below that line.

### 4.3 Should they stay supported?

**[INFERENCE/PROPOSAL]** Yes — removing them would force every development loop
through share/publish round-trips, which contradicts the stated maker audience
(fast local iteration). The right move is to *keep and document the boundary*:
relative = workspace-local development; `#cid` = anything portable. The IR,
`share`, and the publish rules already enforce this; the docs understate it.

### 4.4 Limitations that should be documented (recommended additions to
`guides/syntax.md` / `guides/workspace_modules.md` — recommendations only, out
of scope to change)

1. **Non-portable by construction.** A module with relative imports cannot be
   run outside its workspace layout; moves/renames silently change meaning.
   **[FACT]** (resolution mechanics) + **[INFERENCE]** (silent-rewrite risk).
2. **Not publishable until rewritten.** `eyg share` must succeed (all relative
   imports resolvable) before content references exist; publishing rejects
   unpinned references. **[FACT]**
3. **No content verification.** Unlike `#cid`, a relative import never checks a
   digest — two workspaces with the same paths can behave differently.
   **[FACT→analysis]**
4. **Browser/compiled portability is absent today.** `eyg compile` renders JS
   only from a self-contained expression: the compiler takes
   `refs: dict.Dict(v1.Cid, binding.Poly)` and resolves **only** `Content` and
   `Pinned` references through it; `Package`, `Version`, and `Relative`
   references yield `MissingReference` errors
   (`languages/gmo/packages/gleam_analysis/src/eyg/analysis/inference/levels_j/contextual.gleam:108-120,486-500`),
   and the CLI passes an empty dict (`languages/gmo/packages/gleam_cli/src/eyg/cli/compile.gleam`).
   So a module using relative imports (indeed *any* reference) cannot be
   compiled to browser-runnable JavaScript as-is. This is the concrete answer to
   the "portability to a browser IDE" concern. **[FACT]**
5. **CWD dependence for inline sources.** The same import text means different
   things from a file vs `-c` code (resolved against CWD). **[FACT]**
6. **Non-filesystem workspaces define their own addressing.** Relative locations
   are workspace-defined (e.g. spreadsheet cells); the `import` keyword exists
   because path literals were unworkable. **[FACT]**
   (`guides/workspace_modules.md`)

---

## 5. Bottom lines

1. **Unison vs EYG:** convergent intent (programs fully describe dependencies
   by hash), divergent atom (definition vs module document), divergent substrate
   (bespoke SHA3-512 vs standard CID/dag-json), and opposite naming philosophy
   (nameless space vs deliberately trusted central names as a security feature).
   EYG's granularity gap is real, format-feasible to close (IPLD links + `#`
   nodes exist), and not currently on the roadmap — and EYG's stated use-cases
   don't obviously demand it.
2. **Relative imports:** they don't violate the CID model because they were
   never part of it — they are the development-time reference kind, explicitly
   excluded from publishing and rewritten to content references by `eyg share`.
   Keep them; document the six limitations above, especially the hard fact that
   `eyg compile` cannot compile any referenced module to JS today.

---

## References

Codebase (`origin/main` @ `619ecd59`):
`spec/README.md` · `guides/syntax.md` · `guides/workspace_modules.md` ·
`eyg_packages/eyg/cid.eyg` · `eyg_packages/eyg/dag_json.eyg` ·
`languages/gmo/packages/gleam_ir/src/eyg/ir/tree.gleam` ·
`languages/gmo/packages/gleam_ir/src/eyg/ir/dag_json.gleam` ·
`languages/gmo/packages/loam/src/loam/source.gleam` ·
`languages/gmo/packages/loam/src/loam/execute.gleam` ·
`languages/gmo/packages/gleam_analysis/src/eyg/analysis/inference/levels_j/contextual.gleam` ·
`languages/gmo/packages/gleam_cli/src/eyg/cli/compile.gleam` ·
`languages/gmo/packages/gleam_cli/src/eyg/cli/share.gleam` ·
`languages/gmo/packages/gleam_cli/src/eyg/cli/check.gleam`

Web:
- Unison hashes: <https://www.unison-lang.org/docs/language-reference/hashes/>
- Unison big idea: <https://www.unison-lang.org/docs/the-big-idea/>
- Unison hashing FAQ (cycles): <https://www.unison-lang.org/docs/usage-topics/general-faqs/>
- Unison literal hash references: <https://www.unison-lang.org/docs/language-reference/literal-hash-references/>
- Unison big technical idea: <https://www.unison-lang.org/docs/tour/_big-technical-idea/>
- Unison meetup writeup: <https://www.unison-lang.org/blog/writeup-of-our-first-unison-meetup/>
- Unison 1.0: <https://www.unison-lang.org/unison-1-0/>
- LWN, Programming in Unison: <https://lwn.net/Articles/978955/>
- byteiota, Unison 1.0: <https://byteiota.com/unison-1-0-content-addressed-code-hits-production/>
- EYG philosophy post: <https://crowdhailer.me/2025-01-24/eat-your-greens-a-philosophy-for-language-design/>
- EYG humans post: <https://crowdhailer.me/2026-06-08/a-programming-language-for-humans/>
- EYG removing-fragility talk: <https://crowdhailer.me/2025-05-12/removing-fragility-with-eyg/>
- EYG roadmap: <https://eyg.run/roadmap>