---
name: Naming principles
description: The standing rules EYG uses to choose vocabulary - when a theme is appropriate and when established technical terms must stand. The seed of the principles collection.
date: 2026-12-17
---

# Naming principles

## Why this doc exists

EYG is coining a package-sharing vocabulary - cultivar, directory, procure,
chain, succession, pedigree, deaccession - and more naming decisions will
follow. Without a standing rule, every one re-litigates the same question.
This doc is the single place those rules live, so future naming work
inherits them instead of re-deriving them. It is a **seed**: principles
developed elsewhere should be collected here as they emerge.

## Principle 1 - theme the high-level ideas, not the established terms

Theme the high-level ideas; do not theme established, precise
computer-science terms. "Package manager" is not a precisely defined term
with widely known best implementations, so theming our conception of a
package manager is suitable. EYG is not inventing a new way to do
public-private keys, so it must not invent new terms for that - unless a
technical term is relatively unknown or hard to understand.

### The domain test

Before theming a concept, ask: does this domain have canonical,
widely-understood technical vocabulary?

- **No canonical vocabulary** (package management) -> theming is fair game.
- **Canonical vocabulary** (public-key cryptography, content addressing,
  type systems) -> use the established terms; do not theme.

### The confusion guard (corollary)

Never pick a word so far from the target domain that it confuses,
especially where established CS vocabulary already exists and is widely
understood.

### The first-contact test

If a metaphor requires explaining the source domain before it makes sense
("planting" needs the farming frame first), it fails for first contact.
Keep such metaphors as deeper analogies in guides, not as vocabulary.

## Principle 2 - layering: precise for the machine, approachable for the reader

Precise technical terms are canonical for the CLI, the spec, and the IR.
Approachable/themed words are the guide-level entry point. The docs carry
a colloquial -> precise mapping so nothing is lost between the two.

| approachable | precise concept or operation |
| --- | --- |
| cultivar | package - named unit with a record chain |
| directory | anchor / name-resolution service (the lookup tier) |
| procure | resolve a name from the directory and land it |
| chain | record chain (chain of custody) |
| succession | the seq ordering of a name's records |
| pedigree | the previous-record-CID lineage |
| deaccession | retire / unpublish a name |
| sow | `cultivar init` - the genesis record |

Content-verification idioms (true to type, off-type, rogue) and the
crypto idioms (graft, rootstock) are **analogy-only glosses**, not
vocabulary - content addressing and public-key crypto are established
areas, so under Principle 1 they keep their technical terms.

## Approved terms (initial roster, 2026-12-17)

The operator approved these for initial change planning; the full change
surface is in `guides/use/comparing_package_systems.md` section 6 (the
to-update list and Rounds 8-9):

- **cultivar** replaces *package* (the named unit).
- **directory** replaces *anchor* (the lookup tier).
- **procure** replaces the *add* step (`eyg cultivar procure`).
- **sow**, **succession**, **pedigree**, **deaccession**, **verified
  copies**, **consumer** (settling consumer-vs-subscriber) as guide
  vocabulary.
- **chain** and **record** stay as shipped.
- Boundary cases to revisit under the principle: **bank** (seed bank is
  garden, but store/witness are established-ish) and **sow** (near
  genesis).

## Status

Seed. Principles developed elsewhere should be collected here.