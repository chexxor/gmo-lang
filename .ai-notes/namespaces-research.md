---
name: namespaces-research
description: Research on namespaces in programming languages — concept, value, language evolution, pitfalls, the namespace-as-boundary dream, composition with EYG features, and a judgment on whether EYG should design for namespaces.
date: 2026-12-13
---

# Namespaces in programming languages — research note

Conventions: **[FACT]** verified against a cited source · **[INFERENCE]** our
reasoning · **[OPEN]** unresolved. Companion docs:
`spike/module-as-lambda/SURVEY.md` (prior art for externs),
`.ai-work/externs-effects-ffi.md` (externs vs effects vs FFI),
`.ai-work/module-import-system-analysis.md` (EYG distribution).

## 1. The academic concept and its value

A **namespace** is a named scope that partitions the global name space: names
live in `ns::name`, collisions between namespaces are impossible by
construction, and qualification disambiguates. **[FACT]**
(https://en.wikipedia.org/wiki/Namespace)

The canonical PL history is C++'s. C provides a single global namespace for
all names, which "causes problems with name clashes"; Stroustrup's original
fix (defaulting names to translation-unit-local) was rejected over ambiguities
with `::`. Namespaces were voted into C++ at the Munich meeting in July 1993,
after discussions of "the facilities offered by Modula-2 and Ada". The
original design included **namespace aliases** and using-declarations/directives;
the aliases were dropped "mostly related to lack of time". ADL (Koenig lookup)
was added three years later. Stroustrup's verdict: namespaces are "useful and
used but rarely loved". **[FACT]**
(https://www.stroustrup.com/hopl-almost-final.pdf §5.1.1)

Crucially, Stroustrup distinguishes namespaces from modules: "A namespace is
not a module; it is not an object. A namespace is a general scope mechanism."
Namespaces have no separate compilation and no opaque type checking. **[FACT]**
(https://www.stroustrup.com/oopsla.pdf)

The value namespaces provide, accumulated across the literature:

1. **Collision avoidance** — the original motivation (C's global namespace).
   **[FACT]** (hopl-almost-final.pdf §5.1.1)
2. **Separate compilation** — carried by *modules*, not namespaces: Ada
   packages split into a specification (the visible interface) and a body
   (hidden, separately recompilable); "as long as a package specification is
   not changed, the package body … can be redefined without affecting other
   units". Modula-2's definition/implementation modules are the same split.
   **[FACT]** (Ada '83 Rationale §9.2–9.3, §10, archive.adaic.com;
   https://www.astrobe.com/Modula2/ETH7286.pdf)
3. **Information hiding / encapsulation** — what a namespace exports is
   explicit; JPMS (Java 9) made this a runtime-enforced layer above packages:
   "only explicitly exported packages are" reachable. **[FACT]**
   (https://blog.joda.org/2017/04/java-9-modules-jpms-basics.html)
4. **Explicit dependencies** — the modern research line: SML functors take
   dependencies as named parameters with signatures (Madison, JFP 1993);
   implicit parameters (POPL 2000); modular implicits (arXiv:1512.01895);
   ENVCAP's "declare requirements rather than imports" (PLDI 2025). All
   summarised in `spike/module-as-lambda/SURVEY.md` §2. **[FACT]** (local)

**[INFERENCE]** The academic thread runs from *name partitioning* (C++
1993) → *interface/implementation separation* (Ada/Modula-2, ML signatures) →
*explicit dependency declaration* (functors, implicits, ENVCAP) → *boundary
contracts* (capability module systems, ECOOP 2017). "Namespace" as a word
covers the first; the things people actually want from namespaces are mostly
the latter three.

## 2. Real-world languages and their evolution

- **C++ (1993→)**: namespaces with `using` declarations/directives; no
  separate compilation; inline namespaces for ABI-compat layering. The
  using-directive (`using namespace std;`) imports *every* name and is
  "strongly discouraged by modern C++ style guides" because of
  non-obvious ambiguities. **[FACT]** (https://en.cppreference.com/cpp/language/namespace;
  https://stackoverflow.com/questions/1452721/)
- **Ada (1980) / Modula-2**: packages and definition modules — spec/body
  split, hidden bodies, separate compilation (§1 above). **[FACT]**
- **Java**: packages give qualified names; `import` is an *abbreviation*, not
  a scope — on-demand imports (`import pkg.*;`) can collide, and collisions
  fall back to fully-qualified names. Evolution: JPMS (Java 9) added a
  self-describing module layer with strong encapsulation and explicit
  `requires`/`exports`; adoption stayed uneven because isolation benefits
  need ecosystem-wide uptake. **[FACT]**
  (https://www.w3docs.com/learn-java/java-modules-intro;
  https://www.reddit.com/r/java/comments/1dxbag2/)
- **Python**: modules are the namespace unit; `import x as y` renames at the
  binding site; Python 2's implicit relative imports were removed in Python 3
  (absolute-by-default) to kill a class of ambiguity. No enforced boundary:
  any module can be monkey-patched. **[FACT]** for `as` and the Python 3
  import overhaul (https://docs.python.org/3/reference/import.html);
  **[INFERENCE]** for the monkey-patching characterisation.
- **Rust**: modules plus `use path::name as alias` — per-import renaming is
  a first-class, per-binding feature; privacy is per-module. **[FACT]**
  (https://doc.rust-lang.org/reference/names/use-declarations.html)
- **ML family**: signatures + functors make dependencies named parameters
  with interfaces; OCaml adds `module M = X` renames and module-type
  constraints. The 2025 **transparent ascription RFC** (merged 2025-12-12)
  redesigns exactly the boundary question: *static aliases* (`==`, name- and
  type-identity preserved across the boundary) vs *dynamic aliases* (coerced
  copies), plus transparent signatures (`:>`). The RFC documents that
  aliases to non-persistent modules are "inherently brittle" (bugs 13997,
  13979, 13897), and one motivation is reducing false ambiguities for
  modular implicits. **[FACT]** (https://github.com/ocaml/RFCs/pull/54)
- **Haskell / PureScript**: module system with `import M as N` /
  `hiding`, but **type-class instances live in a global space**. Coherence —
  "despite the nondeterminism, programs still behave predictably" — is
  guaranteed in elaboration-based languages (Haskell, Mercury, PureScript) by
  *requiring instances not to overlap* (Bottu, Xie, Marntirosian, Schrijvers,
  ICFP 2019, arXiv:1907.00844). GHC does not even enforce global uniqueness:
  imported instances are only checked for overlap at use, and orphan instances
  can make two modules disagree (ezyang, 2014). The 2025 survey "On the State
  of Coherence in the Land of Type Classes" (arXiv:2502.20546) confirms the
  use-site verification model Haskell adopted. **[FACT]**
  (https://arxiv.org/abs/1907.00844;
  https://blog.ezyang.com/2014/07/type-classes-confluence-coherence-global-uniqueness/;
  https://arxiv.org/pdf/2502.20546)
- **ES modules / C# / Go**: `import {x as y}` with live bindings (ES),
  `using Alias = Namespace.Type` (C#), package-per-directory with import
  aliases (Go) — renaming-at-import is universal once languages grew past a
  single global scope. **[FACT]** (https://developer.mozilla.org/en-US/docs/web/javascript/reference/statements/import;
  https://learn.microsoft.com/en-us/dotnet/csharp/language-reference/keywords/using-alias)

**[INFERENCE]** Evolution pattern: every language that started with one global
namespace eventually added (a) qualified names, (b) per-import renaming, and
(c) some boundary enforcement (privacy, JPMS, ML signatures). What they did
*not* converge on is making the namespace a semantic boundary that translations
can hang off — OCaml's alias redesign (2025) is the closest active attempt, and
it is still about *identity*, not *vocabulary*.

## 3. Pitfalls

1. **Namespaces don't remove collisions, they relocate them.** Qualified names
   still collide at merge points; `using namespace`-style bulk imports
   reintroduce exactly the ambiguity namespaces were invented to avoid.
   **[FACT]** (cppreference; SO 1452721)
2. **Namespace ≠ module.** No separate compilation, no opaque checking: two
   same-named entities in different namespaces remain two types, and interface
   changes still force recompilation. **[FACT]** (oopsla.pdf)
3. **Global instance spaces + coherence** (the user's Haskell/PureScript
   pain): overlap must be forbidden globally, orphan instances can make
   compilation units disagree, and the fix-up machinery (OverlappingInstances,
   IncoherentInstances) erodes the guarantee it exists to provide. Type-
   directed resolution (modular implicits) trades this for ambiguity,
   order-dependence and incomplete/unterminable uniqueness checking
   (`SURVEY.md` §6, arXiv:1512.01895 §5.1). **[FACT]** (arXiv:1907.00844;
   ezyang blog; local survey)
4. **Aliasing is brittle across substitutions.** OCaml's alias bugs (13997
   et al.) show that name-identity across functor applications and signature
   constraints is hard; the RFC's answer is to restrict static aliases to
   *persistent* modules. **[FACT]** (ocaml/RFCs#54)
5. **Hidden resolution.** Service-locator-style ambient lookup hides where
   implementations come from (Pryce; Laigner et al., JSS 2022 — catalogued in
   `SURVEY.md` §6). Any namespace design must keep resolution explicit.
   **[FACT]** (local survey)
6. **Diagnostics leaking internals.** Holes and elaboration that report in
   terms of compiler-internal names confuse users (Agda unsolved metas; Lean
   FPiTL §7.5; `SURVEY.md` §6). The counter-example that works is **hygiene**:
   macro systems that keep internal identifiers invisible and un-capturable
   (variable capture; hygienic macros —
   https://en.wikipedia.org/wiki/Hygienic_macro;
   https://courses.cs.umbc.edu/331/resources/lisp/onLisp/09variableCapture.pdf).
   **[FACT]** for the hygiene literature; **[INFERENCE]** the extension to
   diagnostics is §4 below.
7. **Unenforced boundaries rot.** Python/JS modules can be monkey-patched;
   JPMS shows enforcement requires ecosystem-wide uptake to pay off.
   **[INFERENCE]**

## 4. The "namespace as boundary" dream, assessed

The dream (user's words, 2026-12-13): treat a namespace as *the* boundary
between my code and the rest of the world — (a) rename imported code per
namespace (`Monad` external → `Context` internal), (b) error messages use my
names, not the third party's, (c) automated translations across the boundary
(build-time AST transformation or run-time function).

**(a) Per-import renaming — exists everywhere, in binding position.**
Python `import x as y`, Rust `use … as`, ES `import {x as y}`, C#
`using Alias = …`, OCaml `module M = X`. OCaml's *static alias* (`==`) goes
furthest: it preserves name-and-type identity across the boundary rather than
just abbreviating (§2). None of them renames *fields inside* an imported
structure or renames what *diagnostics* say. **[FACT]** (cited docs;
ocaml/RFCs#54)

**(b) Error messages in the importer's vocabulary — no full precedent found.**
The literature's answer to internal names is hygiene (they never surface), not
translation (they surface under my names). The closest engineering precedent is
**source maps**: build-time identity translation applied when rendering
diagnostics (JS tooling translates generated names/positions back to source
ones). **[FACT]** that source maps do exactly this for positions/names
(https://developer.mozilla.org/en-US/docs/Glossary/Source_map);
**[INFERENCE]** that "diagnostics in the reader's vocabulary" is a rendering
layer over an identity-preserving IR mapping, and is implementable in EYG
without language change — EYG diagnostics already render from IR + metadata,
so a surface-name map (external name ↔ internal name, per module) could be
carried alongside and consulted by the renderer.
**[OPEN]** whether such a map belongs to the module's content identity or to
the importing site's local context.

**(c) Boundary translations — the architect's precedent is exact.**
Domain-Driven Design's *bounded contexts* are namespaces-as-boundaries, and
Evans names the dream's mechanism directly: a **translation layer /
anticorruption layer** that "defends your system from having to adapt to a
divergent external model" (Evans 2003; dddcommunity.org ch14 interview). In
PL terms the same thing is: functor parameters (SML), ascriptions (OCaml),
newtype wrappers (Rust/Haskell), and — in EYG's own terms — **extern answers**:
a supplied implementation is ordinary code, so a translation function *is* an
extern answer, and an IR-level substitution pass *is* build-time translation
(`.ai-work/externs-effects-ffi.md` §2–§3; `PROPOSAL.md` §3 link = IR-level
substitution). **[FACT]** (Evans/dddcommunity; local anchors)

**Assessment:** the dream decomposes into three mechanisms of decreasing
precedent strength: (a) is solved and universal; (b) is a diagnostics-rendering
feature with source-map precedent but no language precedent — plausible for
EYG precisely because EYG separates IR from surface; (c) is DDD-standard and
already expressible in EYG as extern answers (run-time) or link-time
substitution (build-time). What no language provides — and EYG should not
expect to get cheaply — is a *single built-in concept* that delivers all three
at once. The dream is achievable as **composition**, not as a namespace system.

## 5. Composition with EYG's features

- **Current imports** are location/content-keyed (CIDs, `@name` hub
  resolution), single-expression modules; there is no language-level namespace
  hierarchy at all (`.ai-work/module-import-system-analysis.md` §2). A
  namespace layer would be *new surface*, not a rework of distribution.
  Renaming-at-import would stay surface sugar: CIDs are content addresses, so
  renames never change module identity. **[INFERENCE]**
- **Externs/link proposal** (`PROPOSAL.md`, on `feat/externs`): extern names
  are *module-local declarations* resolved by a name-keyed loader table. This
  is already the right granularity for the dream: the loader may supply an
  answer under any key, so per-namespace renaming is a loader choice, and
  keeping resolution name-keyed avoids the modular-implicits pitfalls
  (`SURVEY.md` §6). Namespaces would add nothing externs lack; they could only
  *qualify* extern names, which module-locality already does. **[INFERENCE]**
- **Type ascriptions** (v5/v6): ascriptions are the boundary *contract*. If
  boundary translations are added later, the ascription is where a translation
  would be declared (OCaml-signature analogue). No conflict. **[INFERENCE]**
- **Effects**: labels are a flat, global name space (one `handle` per label,
  host = outermost handler). A namespace system would tempt qualifying effect
  labels per namespace; EYG's deliberate single-label simplicity argues
  against. Extern answers that perform effects compose today but their effect
  profile is untyped (`externs-effects-ffi.md` §4–5, **[OPEN]**).
  **[INFERENCE]**
- **Classes-as-records (WIP)**: record fields are name-keyed selectors; a
  namespace layer would surface as field qualification in diagnostics at most.
  Composes trivially. **[INFERENCE]**
- **FFI two-axes (WIP)**: builtins resolve by CID with evidence tiers —
  identity-keyed, not name-keyed, so namespaces cannot interact (and must not
  be allowed to: a renamed builtin with swapped evidence would be a trust
  hole). **[INFERENCE]**
- **Coherence lesson**: EYG has no type classes, so the user's Haskell/
  PureScript pain point does not arise; the externs design already takes the
  anti-coherence stance (explicit, name-keyed, load-time-verified dependencies
  instead of a global implicit space). **[INFERENCE]** from
  `.ai-work/externs-effects-ffi.md` §1 and arXiv:1907.00844.

## 6. Judgment

**EYG should not design a namespace system.** The problem namespaces were
invented for (one global C namespace, collisions at scale) does not exist in
EYG's content-addressed, explicitly-imported module model, and the pain the
user actually carries (global instance space + coherence) is solved not by
namespaces but by *explicit, local, name-keyed dependency resolution* — which
is exactly what the externs proposal on `feat/externs` provides.

**The boundary dream should be pursued as composition, at this scope:**

1. **Per-import renaming**: already available for free in a value-only
   language (bind the import to any local name); externs extend it to
   loader-supplied keys. No new mechanism needed.
2. **Internal-name diagnostics**: a per-module surface-name map consulted by
   the diagnostics renderer (source-map precedent). Tooling-level, no IR or
   CID change; keep the map out of content identity initially. **[OPEN]**
3. **Boundary translations**: extern answers as translation functions
   (run-time) or IR substitution passes (build-time) — the DDD
   anticorruption-layer pattern, already inside the externs design space.

If a namespace-like feature is ever proposed again, the guardrails this
research supports: keep resolution name-keyed and explicit (never a locator);
keep names module-local rather than hierarchical; treat any alias across
substitution as suspect (OCaml bug precedent); and never let a namespace
qualify FFI/CID identities.

## Sources

- Stroustrup. "Evolving a language in and for the real world: C++ 1991–2006."
  https://www.stroustrup.com/hopl-almost-final.pdf (§5.1.1)
- Stroustrup. "Why C++ is not just an Object-Oriented Programming Language."
  https://www.stroustrup.com/oopsla.pdf
- Ada '83 Rationale §9.2, §9.3, §10. http://archive.adaic.com/standards/83rat/
- "Separate Compilation in Modula-2 and the Structure of the …"
  https://www.astrobe.com/Modula2/ETH7286.pdf
- Bottu, Xie, Marntirosian, Schrijvers. "Coherence of Type Class Resolution."
  ICFP 2019. https://arxiv.org/abs/1907.00844
- Racordon. "On the State of Coherence in the Land of Type Classes." 2025.
  https://arxiv.org/pdf/2502.20546
- ezyang. "Type classes: confluence, coherence and global uniqueness." 2014.
  https://blog.ezyang.com/2014/07/type-classes-confluence-coherence-global-uniqueness/
- OCaml RFC #54 "Transparent ascription" (merged 2025-12-12).
  https://github.com/ocaml/RFCs/pull/54
- Evans. "Domain-Driven Design." 2003; DDD Community ch14 (translation /
  anticorruption layer). https://www.dddcommunity.org/uncategorized/ch14/
- "Hygienic macro." https://en.wikipedia.org/wiki/Hygienic_macro;
  "Variable Capture." https://courses.cs.umbc.edu/331/resources/lisp/onLisp/09variableCapture.pdf
- cppreference "Namespaces"; Stack Overflow 1452721 (`using namespace std`).
- JPMS: https://blog.joda.org/2017/04/java-9-modules-jpms-basics.html;
  https://www.w3docs.com/learn-java/java-modules-intro
- Python import reference; Rust use declarations; MDN `import` / source maps;
  C# `using` alias (URLs in §2).
- Local: `spike/module-as-lambda/SURVEY.md`,
  `.ai-work/externs-effects-ffi.md`,
  `.ai-work/module-import-system-analysis.md`,
  `spike/module-as-lambda/PROPOSAL.md`.