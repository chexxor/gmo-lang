# Results: definition duplicate rate, eyg_packages corpus

Measured 2026-12-15, worktree `/home/chexxor/Git/eyg-pkg-mgr` @
`94c4f5bc`, harness `measure.mjs` (run twice, byte-identical output).
Methodology and caveats: `README.md`.

## Numbers

| measure | value |
| --- | --- |
| `.eyg` files scanned | 55 (0 parse failures) |
| spine bindings | 487 |
| import aliases (excluded from the rate) | 144 |
| vacant (skipped) | 0 |
| **content definitions** | **343** |
| distinct identity hashes | 328 |
| duplicates within a package | 2 |
| **duplicates across packages** | **13** |
| duplicate rate, whole corpus | 4.4% |
| **cross-package duplicate rate** | **3.8%** |
| unexported-helper proxy | 85.4% (293/343) |
| referenced packages (alias + content deps) | aok x27, standard x21, http x1, json x1 |

## Verdict (the roadmap's own thresholds)

**3.8% < 10% => "M5 is a compile-cache project wearing a storage
costume — ship M5.5 keyed on module CID instead."**

The roadmap's cheap-80% alternative applies with even more force at
this rate: **zstd with a trained dictionary over the container (~1 day,
no hash changes)** captures most of the storage win without any
definition-level machinery.

Both readings, stated plainly for the operator:

- **What the data says:** definition-level dedup has little to dedup.
  343 content definitions, 328 distinct — the entire cross-package
  duplication surface is 13 definitions. Building M5 (4–6 wk:
  definition blocks + alpha-normalisation + manifest v2 + dual reader)
  to remove 13 duplicates is the wrong trade; M5.5 keyed on module CID
  (3–5 wk, the "perfect compilation cache", the actual payoff) or the
  zstd dictionary (1 day) are the right-sized options.
- **What the data does NOT say:** the duplicates that exist are the
  pattern the roadmap warned about — vendored forks and shared helpers:
  `print_line` byte-identical in aok/eyg/fs; `escape`/`quote`/`field`
  mirrored between `eyg/json.eyg` and `json/encode.eyg`; `abort`/`fail`
  helpers copied across aok/codemode_policy/json/spotless. If the
  library keeps forking helpers, the rate grows — but at 3.8% there is
  headroom, and a lint ("these definitions are byte-identical, import
  instead") is cheaper than any storage machinery.

## Caveats that move the number (direction stated)

1. **Labels hash as-is** (no alpha-normalisation): LOWER bound. The
   normalised rate can only rise; it would need to more than double to
   reach the 10% threshold.
2. **Corpus is small and self-contained** (12 packages, thin dep graph):
   a larger downstream project with heavy vendoring could read higher;
   the harness re-runs on any tree.
3. **Unexported proxy is approximate** (label collisions inflate
   "exported"): the 85% figure says most definitions are file-local
   helpers — the surface M5 would newly expose — not a precise export
   count.

## What this closes

- task-m5-track's measurement-spike item: **recorded with threshold
  verdict** (the contract's first clause).
- The M5 go/no-go input: the roadmap's rule says ship M5.5 keyed on
  module CID instead of definition blocks. That is an operator-scale
  scope decision (M5.5 is still 3–5 wk; zstd is 1 day) — reported, not
  decided here.
- M6 stays dead: it existed "only if G1 forces it", and the G audit
  (G-audit.md) says G1 = no (top-level definitions cannot recurse; the
  definition graph is a DAG; the two new gleam_analysis tests pin it).

## Next candidate work (no operator input needed)

- If the operator picks the zstd-dictionary path: a prototype over the
  `.eygpkg` container (measured compression ratio, no hash changes).
- If M5.5 keyed on module CID: the compile cache `(moduleCID,
  compilerVersion, target)` — a design doc first (where the cache
  lives, invalidation, the `eyg compile` wiring).
- The duplicate lint above is a candidate for the hub/CLI once the
  store has a `list` surface (it does: `loam/store.gleam`).