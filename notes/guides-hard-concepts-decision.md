---
name: guides-hard-concepts-decision
description: The decision against splitting the hard concepts (IR, class dictionaries) into gentle intro + deep chapter - what was considered, why the split is not done now, and the named trigger that reopens it. Phase 2 skeleton record.
date: 2026-12-18
---

# Hard concepts: the split is decided against (for now)

The Phase 2 skeleton asks whether the hard concepts - the IR
(`guides/internals/ir.md`, `guides/internals/ir-semantics.md`) and class
dictionaries (`guides/internals/class_dictionaries.md`) - should be split into
a gentle intro and a later deep chapter. **Decision: not now.** The record
below is the reason, and the trigger that reopens it.

## What was considered

Splitting each hard concept into two pages: a gentle intro (the shape of the
idea, what it buys you, when you meet it) at a lower altitude, and the deep
chapter (the taxonomy, the rules, the pass) as it exists today. The intro
would carry the worked fences; the deep chapter would keep them.

## Why the split is not done

1. **The tier system is already the audience split.** Phase 1
   (notes/guides-tier-classification.md) grants access by tier: the Wielder
   personas read learn/ + use/ only; internals/ is the Formalist's. A gentle
   IR intro placed *inside* internals/ would not reach the gentler audience
   it is meant for - the tier grant decides who sees it, so a second altitude
   in the same directory serves nobody. A gentle intro placed in a *lower*
   tier would be a new tier classification, and would duplicate the concept
   in two tiers - two pages, one concept, guaranteed drift.

2. **Where a gentler audience genuinely needs the concept, the right-altitude
   page already exists.** `guides/build/ir_backends.md` gives an implementer
   exactly what the IR guarantees, what a backend must supply, and what may
   change - the concept at the altitude a builder needs, without the pipeline.
   And `guides/internals/understanding_the_formal_proof.md` is the split,
   already demonstrated: a gentle through-read ("Written for an EYG developer
   who has never written a tactic") onto the deep chapter (the Lean file).
   The pattern the split would create exists where the need is real.

3. **Class dictionaries are opt-in.** `guides/internals/class_dictionaries.md:10`
   - "no command runs the pass unless it is given a class table" - so the
   concept has exactly one audience: the person changing the language. There
   is no gentle-audience need to serve.

4. **The evidence does not exist yet.** Phase 3 runs the Wielder (mapping,
   outcome-only) and the Integrator briefs against these tiers. Whether a
   Wielder or an Integrator actually walls at a hard concept is exactly what
   those runs measure. Splitting before the runs would guess the gap; the
   runs and the gap register will state it if it is real.

## The trigger that reopens it

Any one of these:

- a Phase 3 run returns a DOC-MISSING verdict that names a hard concept as
  the wall - e.g. a Wielder task that cannot be completed without the IR, or
  an Integrator task that stops at `ir.md`'s altitude;
- a second reader (outside the runs) walls at the same concept;
- class dictionaries stop being opt-in (a flag becomes default or a command
  runs the pass unconditionally) - the audience changes overnight.

Walls are recorded in the documentation gap register at
`notes/docs-gap-register.md` (the next Phase 2 task creates it; the hard-
concept trigger is its first seed entry).

When the trigger fires, the split is the named remedy: the gentle intro takes
the tier of the audience that walled, the deep chapter stays in internals/,
and the intro's fences join the fence-gate suite (Phase 4) in the same commit.

## Trade-off recorded

The decision buys one page per concept (no drift) and waits for evidence
before creating pages. The cost: a reader who walls today gets a run-report
entry and a trigger, not a gentler page. That is the intended trade - the
gap register is where walls are recorded, and the stub pattern
(guides/use/playground.md and siblings) shows a registered gap is visible
work, not a shrug.