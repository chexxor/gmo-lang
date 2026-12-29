// Run this tree's CLI straight from the Gleam dev build, without
// compiling a binary.
//
//   gleam build                     (in languages/gmo/packages/)
//   bun bin/eyg-dev.mjs eval -c '!int_add(2, 3)'
//
// It exists so a measurement or a check can run against the source at HEAD rather
// than against a release binary that lags behind it. The upstream
// reference binary is built separately from the pristine worktree at
// ~/Git/eyg-upstream (bin/agent/build-both.sh upstream).
import { main } from "../build/dev/javascript/eyg_cli/gmo_cli.mjs";

main();
