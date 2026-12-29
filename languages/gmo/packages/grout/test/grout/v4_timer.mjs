// Measurement FFI for the V4 reanalysis probe — the same primitive the perf
// harness uses (editors/perf/src/perf_ffi.mjs). Measurement infrastructure,
// never editor logic. Temporary; deleted with the probe before commit.
export function now_ms() {
  return performance.now();
}