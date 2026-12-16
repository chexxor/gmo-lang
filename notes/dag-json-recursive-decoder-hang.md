---
name: dag-json-recursive-decoder-hang
description: Live bug, not a trade-off - `dag_json.decoder` infinite-recurses on malformed input (bare JSON strings matching node keys, or IR documents missing recursive subfields); found while writing the W1 upgrade tests, fix shape is an operator decision.
date: 2026-12-16
---

# The IR decoder hangs on malformed input

**Status: found 2026-12-16 while writing `packages/gleam_cli/test/eyg/cli/upgrade_test.gleam`.
Unfixed; the fix shape is a language decision (escalation). Do not "fix" silently.**

## The bug

`eyg/ir/dag_json.gleam`'s `decoder` cases on the `"0"` field value, and three branches
(`"f"` Lambda, `"a"` Apply, `"l"` Let) recurse via `decoder(meta)`. `gleam_json`'s
parse runs `gleam/dynamic/decode`, whose `field` combinator COLLECTS errors: when the
field is missing or invalid it still runs the continuation with a placeholder value
(`continue_with_errors` in `dynamic/decode`). No combinator in that design
short-circuits (`then$`, `one_of`, `collapse_errors` all run the continuation too).

Two triggers:

1. **A JSON string whose content matches a recursive node key.** `source.parse("\"a\"")`
   - the data is the string `"a"`, `field("0")` fails (InvalidKey), the placeholder is
   the content `"a"`, the case matches the Apply branch, which runs
   `field("f", decoder(meta))` on the same string - `decode_field` re-runs the whole
   decoder, which matches Apply again: infinite recursion, stack overflow. Keys that
   trigger it: `"a"`, `"f"`, `"l"` (the recursive branches). `"text"`, `"2"`, `"b"`
   are safe (default branch, or a non-recursive branch).
2. **An IR document whose recursive node is missing its subfields.** `{"0": "a"}`
   without `"f"`/`"a"`: `field("f")` is Missing, `decode_field` runs the whole decoder
   on the same object, Apply dispatches again: same loop.

Reach: `source.parse` (every `eyg run`/`check`/`pack` of such a file), `dag_json.from_block`
(a malformed hub block or bundle entry), `decode_spanned`. The failure is a stack
overflow, not a decode error - a robustness hole, not a wrong answer.

Repro (JS target, this tree):

```
cd packages/gleam_cli && gleam test
```

with a probe test `source.parse("\"a\"", source.Inline)` - the suite hangs that test
with `RangeError: Maximum call stack size exceeded` (the probe was removed; the W1
tests use `"alpha"`/`"beta"`/`"text"` to stay clear of the keys).

## The fix shapes (operator decision)

- **A: shape-validating rewrite.** One custom decoder that inspects the `Dynamic`
  directly (object with string `"0"`, else fail; subfields walked recursively in pure
  Gleam, no error-collecting continuations). Correct by construction; a ~100-line
  rewrite of the wire-format decoder; needs the IR suite (`spec/ir_suite.json`) and
  every consumer re-run - escalation territory.
- **B: depth-capped recursion.** Thread a depth through `decoder`, fail past a cap.
  Bounded change, but adds an arbitrary limit to the wire format and the cap only
  converts the hang into a failure.

The W1 tests are green under either; nothing in the package manager depends on the
buggy behaviour.