# Spike: the interface-subtyping judgment (M2 `accepts`, version A)

The roadmap (review §4) splits the interface-diff estimate: the diff itself
is trivial, but `accepts` as a *subtyping judgment* over row-polymorphic
types is where 2 wk becomes 6. Its measurement instruction: implement
`iface(A) ⊑ iface(B)` for five real changes; if row polymorphism makes it
fiddly, don't build the judgment — ship set membership over signed
evidence. This spike is that measurement. **Result: version B — see
`results.md`.**

## The question

`iface(A) ⊑ iface(B)` means: B is a safe upgrade of A — a dependent
typechecked against A's interface still typechecks against B's. Per shared
name the rule is `T_B <: T_A` (the new type is a subtype of the old: it
fits every position the old type was used in — direct calls, returns,
passing the binding as a value). B may carry names A does not (width).

## The harness — and the trap in it

The judgment runs over types captured from the **real checker**, not
hand-typed types: `capture.mjs` parses each corpus module with the
gate-built `gleam_parser` JS and runs `gleam_analysis`'s
`inference/levels_j/contextual.check` over it, then reads each top-level
binding's generalized scheme from the innermost let's environment.

**The trap:** each package's JS build embeds its own copy of every
dependency. The parser-only build and the analysis-only build each carry
their own `eyg_ir/eyg/ir/tree.mjs` (different inodes), so `instanceof`
fails across them and `do_infer`'s case ladder falls through to its last
alternative — every non-Reference node becomes a `Lookup` with an
undefined reference. The spike imports everything from **one** build tree:
`packages/gleam_cli/build/dev/javascript/`, which contains consistent
copies of `eyg_parser`, `eyg_analysis` and `eyg_ir`. Rebuild with the gate
(`bin/agent/gate.sh gleam_cli`) or `cd packages/gleam_cli && gleam build
--target javascript`.

Other harness facts, all measured while building it:

- Lambdas need brace-delimited bodies (`(n) -> { … }`); a bare
  `(n) -> expr` is a partial parse (`MissingArrow`).
- Builtins are `!name` in source (`!int_multiply(n, 2)`); a bare name is a
  `Variable` and misses the environment.
- A module parsed with `all_from_string` must end with an expression (the
  CLI's check path uses the same parser entry); each corpus module ends
  with its interface record.
- `all_from_string` returns `Ok(node)`; pass `parsed[0]` (the node) to
  `check`, not the `Ok` wrapper — the wrapper falls through `do_infer`'s
  ladder the same way a foreign node does.
- The env lists are `NonEmpty`/`Empty` linked structures, not arrays.
- Corpus modules are self-contained (builtins only): imports raise `Lookup`
  steps this harness does not resolve. The real locate_me fences import
  `@standard`/`@json`; pair 1's old side is the real fence text anyway, and
  its new side is a shape-faithful standalone encoding (marked in the
  corpus file's header).

## The corpus

Five pairs plus one probe, in `corpus/`. Pair 1 is **real**: the locate_me
contract change of e786cbe0 — the old fence is the real text from
`git show e786cbe0^:guides/use/locate_me.md` (fence 0), which fails to parse
(`InsideOpen`); the new side is the shape-faithful standalone encoding of
the tag-shaped contract that landed. Pairs 2–6 are **constructed**: the
baseline type is what the real checker infers for the baseline module, the
change is documented in each file's header. They cover the roadmap's list
(new export; record field added; union variant; field renamed) and
STATE.md's list (export added; parameter case; narrowed return; field in
argument position — the contravariant case).

## Files

| file | what |
| --- | --- |
| `corpus/*.eyg` | the pairs; each header says what the change is and what it should decide |
| `capture.mjs` | real-checker capture → `captured.json` |
| `captured.json` | the captured types (frozen evidence; rerun to regenerate) |
| `judgment.mjs` | the judgment: `interfaceLe`, `subtype`, three tail policies |
| `measure.mjs` | 22 self-tests + the corpus run → `measurements.json` |
| `results.md` | numbers, the fiddliness inventory, the verdict |

## Run

```sh
# from the repository root; needs the CLI's JS build (the gate produces it)
node spike/iface-subtyping/capture.mjs spike/iface-subtyping/corpus/*.eyg
node spike/iface-subtyping/measure.mjs
```

The judgment is pure — no effects, no imports beyond `node:fs` in the
harness files. It operates on the tagged JSON of `captured.json`
(isomorphic.gleam's `Type(var)` ADT, serialized; `binding.gleam`'s
quantification: `Var(#(True, i))` generalized, `Var(#(False, i))` /
`Var(i)` existential).

## Status

Spike only. Nothing here lands without the operator's pick (M2-escalations
§6); the judgment is not wired into any package, and the interface block it
would serve (chunk d) stays unbuildable until the pick.