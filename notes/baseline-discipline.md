---
name: baseline-discipline
description: Flux history is committed (556c9f75); future syntax goals need a real before/after packet diff against a committed baseline, not a modelled one.
date: 2026-12-30
---

`languages/flux` history is now committed (commit `556c9f75`, pushed
on `chexxor`). The Tier 1 + Tier 2 realignment goal had to prove
lowering identity with a *modelled* before-state (reversing every
Match's case list in `test/flux/packet_test.gleam`) because no
pre-realignment parser survived on disk — `languages/flux` was
untracked at the time.

Rule for future syntax goals: produce a real before/after packet
diff against a committed baseline — compile the previous commit's
fixtures and diff the IR — never a modelled before-state.
