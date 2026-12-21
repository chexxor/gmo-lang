---
name: decodejson-spike
description: Pure EYG DecodeJSON handler spike - what was tried, what was rejected, and the host quirks it mirrors.
date: 2026-12-20
---

# DecodeJSON handler spike

`spike/decodejson/decode_json.eyg` re-implements `touch_grass/decode_json`
(`julienne.parse_bits` + `encode`) in pure EYG over a byte list, returning
the same flat `Ok(List({term, depth})) | Error(String)` shape. Every
`perform DecodeJSON` inside `with_decode_json` is answered by the parser,
so the handler runs under `eyg eval` (where unhandled effects are refused)
with no host call.

## Proof

- `eyg script spike/decodejson/host_conformance.eyg` (unhandled, host
  answers) and `eyg script spike/decodejson/handler_conformance.eyg`
  (handler answers) print one `render` line per case in `m.cases` and
  `diff` is empty: scalars, arrays, objects, nesting, number lexemes,
  strings/escapes, malformed input. 38 cases, both exit 0.
- `eyg eval -c` with `with_decode_json` returns the flat list; the same
  `perform` without the handler is refused by `eyg eval`.

## Tried and rejected

- **Reuse the todomvc byte parser / `@json` decoders.** Rejected: `@json`
  consumes the flat `{term, depth}` list produced by `DecodeJSON`; it is a
  consumer of the effect, not a parser. The spike has to produce the list.
- **Parse from a `String` instead of a `Binary`.** Rejected: the effect's
  lift is `Binary` (`touch_grass/decode_json.lift`), and `!string_to_binary`
  is only the call-site convenience. Parsing bytes keeps the handler
  faithful to the contract.
- **String-keyed mode dispatch in the `!fix` dispatcher.** Rejected: `match`
  deconstructs tagged values only. Modes are tagged values
  (`Value({})`, `Continue({})`, ...); byte dispatch goes through
  `!int_compare` / `!list_pop`. (The first draft used bare `_ ->` branches
  and `decimal.0` tuple access; both are not EYG syntax.)
- **Removing the host fallback.** Out of scope for the spike. Both
  implementations coexist, pinned together by the conformance pair.
- **Exact error strings for non-UTF-8 input.** Rejected as a goal: `render`
  diffs only on the conformance cases, all ASCII. `describe_bytes` falls
  back to a `<<...>>` byte dump instead of Gleam's `string.inspect`.

## Host quirks mirrored (found by the conformance diff)

- Julienne's `continue` at the top level accepts trailing junk:
  `"01"` decodes as `Integer(0)@0`. The spike's `Continue` returns
  `Ok(reverse(acc))` whenever the stack is empty, ignoring remaining bytes.
- A lone high surrogate reports the whole `\uXXXX` sequence
  (`Error(\uD834"`), not "unexpected end". `four_hex` now takes the
  original `\u` buffer for its error reports.

## What this does not prove

- Nothing about compiled JavaScript yet: `capability.unsupported` still
  refuses a `Handle(DecodeJSON)` because the label is not in
  `js.supported_effects()`. That is task 2 of the goal.
- Nothing about the other 22 effects; filesystem primitives in particular
  stay host-side until the FFI-sibling spike.
