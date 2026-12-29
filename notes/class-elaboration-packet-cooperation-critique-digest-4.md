---
name: class-elaboration-packet-cooperation-critique-digest-4
description: Digest of the specialist agent's design return on Q1–Q3: Q1/Q2 left explicitly unverified (no file/line evidence), Q3 lifecycle designed around a descriptor seq amendment, and the freshness deferral flagged against the operator's (c) choice.
date: 2026-12-24
---

# Specialist return digest — Q1–Q3

The specialist was asked to design solutions and an
implementation plan for Q1–Q3 (decisions-3). It hit its
tool budget before reading source, so it **did not discharge
the file/line-evidence requirement for Q1 and Q2**. Those two
remain open facts, not findings. This digest applies the
spec amendments that follow from the design regardless of
the experiment outcomes, records the Q3 design as a
proposal, and flags where the specialist's recommendation
softens the operator's Q3(c) choice.

## Verified this session (file existence only)

All eleven files the specialist named exist on this branch
(`chexxor`, not `modula`): the class machinery in
`languages/gmo/packages/gleam_analysis/src/eyg/analysis/class_/`
(`elaborate.gleam`, `canonical.gleam`), the inference
surface (`inference/levels_j/contextual.gleam`,
`type_/binding/unify.gleam`, `type_/isomorphic.gleam`,
`precondition.gleam`), the CLI (`languages/gmo/packages/gleam_cli/src/eyg/cli/{check,elaborate}.gleam`
and their tests), and
`languages/gmo/packages/gleam_analysis/test/eyg/analysis/class_/elaborate_test.gleam`.
The classes feature is an elaborated, tested subsystem.
Nothing about its *behaviour* was verified — Q1/Q2 below
are still open.

## Q1 — re-generalization: still unverified, test sharpened

The specialist splits the question into two facts that fail
differently: (1) generalisation at the definition — is a
module-level binding exported with a type scheme (∀a) or a
monomorphic variable frozen at module-check time? (2)
instantiation at the use site — is a fresh copy of the
quantified variables made per application? Generalisation
without re-instantiation is the classic failure mode, and
fails even for the explicit-dictionary form.

Test specification (adopted for §8): one imported module
exporting `total`; an importer calling `total(d_int, 1, 2)`
and `total(d_string, "a", "b")` in the same file, plus a
second importer at a third type. Assert check, elaboration,
and (int case) evaluation. Explicit-dictionary and sugared
forms as separate assertions: explicit-pass/sugar-fail
localises the fault to the adapter's desugaring, a cheaper
fix than the checker.

Fallback if it does not re-instantiate (adopted as the
contingency, not a decision): monomorphisation-on-import —
instantiate the imported body per use site, dictionary still
an ordinary parameter. Cost stated plainly: "written once"
becomes true only per instantiation, with duplication
proportional to the instantiation graph. Rejected as a
"fix": "the user passes the dictionary explicitly" — under a
(2)-failure the explicit form fails identically, because it
is the parameter type `a` that is frozen.

What proceeds regardless: Part 1, the `eyg/pkg/1` amendments,
the `eyg/release/1` descriptor, the four codecs, tar layout
and caps. Only the §8 item 4 sentence and the guide paragraph
are gated on Q1.

## Q2 — old-reader safety: still unverified, experiment specified

Three outcomes, each with a consequence, to be recorded
verbatim from running a canonical manifest with
`attachments`/`release` through the *pre-change* parser at
its real entry point (`eyg add`/unpack, not a decoder unit
test):

- Rejects (unknown-field / wrong-shape error) → C1 holds as
  written; gate passes; keep the fixture as regression test.
- Accepts and drops unknown fields → old clients silently
  lose `attachments`/`release`; C1's "strictness is the
  guard" is then false for today's reader and must be
  reworded to "strictness protects readers built from this
  point on".
- Accepts, then fails verifying a block (attachment or
  descriptor, which fails `dag_json` verification) → loud
  but at the wrong layer; record the actual user-visible
  message.

Adopted regardless: new parser makes unknown top-level
manifest fields a named error (`UnknownManifestField(name)`);
fixture checked in, never regenerated; gates the whole
`attachments` block. The explicit pair of rules is now in
§6.1: unknown *top-level* field is fatal; unknown
*attachment tag* is retained.

## Q3 — lifecycle design: `seq` adopted; rest is proposed design

Adopted now (small spec amendment, breaking later): the
descriptor gains `seq: <integer>`, per packet name,
strictly increasing. Signing authenticates content; `seq`
orders releases. Subscriber rule: refuse a release whose
`seq` is not greater than the highest `seq` recorded for
that name. This is offline-checkable and needs no hub
trust beyond the signature.

Proposed design (recorded here, not yet decided into
decisions-3, pending the operator's call on the freshness
point below):

- **What signs what.** Detached signature over the
  descriptor CID, by the key pinned for `<packet name>`;
  rotation/revocation statements signed by outgoing/new or
  successor keys; key id carried as signature metadata
  *outside* the descriptor (canonical, CID must not change).
- **Rotation.** `rotate` statement
  `signed_by(old_key) { name, old_key_id, new_key_id,
  effective_seq }`; subscribers move the pin when they accept
  a release with `seq ≥ effective_seq`. Two-key overlap
  window required (publish rotation before, sign with old
  until switch); the first release carrying the chain is
  how a subscriber learns of it. Record chains in the
  lockfile for offline verification.
- **Revocation.** `revoke` statement signed by the key or
  its successor, `effective_seq` onward. Policy: stops new
  installs/resolutions under that pin; does **not**
  invalidate an already-locked descriptor (a lockfile is a
  record of what was verified; retroactively breaking
  installed builds is worse). Offline machines are stale
  by necessity: revocation protects against the next fetch,
  not a build that never fetches.
- **Rollback.** On `add`, compare against highest `seq`
  recorded for the name; refuse lower. Also refuse a
  rotation whose `effective_seq` is below an accepted
  `seq`. Cannot see: a re-issued release signed by a
  compromised key with a higher `seq` — genuinely later
  work (threshold/delegated timestamp).
- **Cost, stated plainly.** A key store, a signing command,
  verification-by-default-with-configurable-trust-root,
  chain/revocation artifacts, and a local per-name state
  file for `seq` and pins. This is a small trust framework,
  not a signature check.

## B. Flagged against Q3(c) — operator call needed

The specialist's own recommendation is *not* full (c):
ship rotation chains + `seq` + revocation statements, and
treat **freshness** (withholding detection — the TUF
timestamp role's idea) as deferrable, because withholding
degrades to "you didn't get an update", not "you installed
something wrong". The operator chose (c) — full lifecycle
in v1. The specialist also flags the lifecycle work has
grown from "detached signature, optional" into a trust
framework landing in the same v1 as the format, and suggests
the same "defer, but design the gate to accept it" move used
for B3/B5. Whether freshness is inside or outside the
operator's (c) is now the one decision the specialist
return leaves open. Until it is answered, Q3's design
above is a proposal, and `seq` (adopted) is the only part
that is settled.

## Next, in order (specialist's, adopted)

1. Run the Q1 two-type import test and the Q2 fixture
   experiment; paste file/line evidence and verbatim parser
   output into a note. Gates, not reasoning.
2. `seq` and the unknown-field pair are in §6.1 (this
   digest). Nothing else in the spec changes yet.
3. Implement in §8 order; Q1 sentence and guide paragraph
   written last, once checker behaviour is a fact.
