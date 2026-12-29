#!/usr/bin/env bash
# run_uat.sh - docs-only acceptance run for the seq getting-started
# path. Exercises exactly what the brief promises a first-time user:
# every seq fence in the guides compiles through the real entry point,
# the entry point works from a shell, the package gate is green, and
# the linearity mutation proof holds. Captures uat/seq/getting-started-uat/transcript.txt.
# Usage: uat/seq/getting-started-uat/run_uat.sh
set -u

root="$(git rev-parse --show-toplevel)"
cd "$root"

out="uat/seq/getting-started-uat/transcript.txt"
{
  echo "# seq getting-started UAT transcript - $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "host: $(uname -srm)  gleam: $(gleam --version 2>/dev/null || echo missing)"
  echo
  echo "\$ node scripts/docs-fence-check.mjs"
  node scripts/docs-fence-check.mjs
  echo "docs-fence exit: $?"
  echo
  echo "\$ scripts/seq-cli-check.sh"
  scripts/seq-cli-check.sh
  echo "cli exit: $?"
  echo
  # Persona steps: follow only docs/. Extract the getting-started
  # guide's first seq fence (hello.seq) and compile it via the CLI,
  # then compile the to-do app the recommended next guide points at.
  pkg="languages/seq/packages/seq_compiler"
  awk '/^```seq$/{f=1;next} /^```$/{if(f) exit} f' "$pkg/docs/learn/getting_started_with_seq.md" > /tmp/hello.seq
  echo "\$ cd $pkg && gleam run -m seq_compiler/main -- /tmp/hello.seq"
  (cd "$pkg" && gleam run -m seq_compiler/main -- /tmp/hello.seq) >/dev/null
  echo "hello.seq CLI exit: $?"
  echo
  echo "\$ cd $pkg && gleam run -m seq_compiler/main -- check /tmp/hello.seq"
  (cd "$pkg" && gleam run -m seq_compiler/main -- check /tmp/hello.seq) >/dev/null
  echo "hello.seq check exit: $?"
  echo
  echo "\$ cd $pkg && gleam run -m seq_compiler/main -- check -c 'let greeting: Str = \"hello, seq\"; greeting'"
  (cd "$pkg" && gleam run -m seq_compiler/main -- check -c 'let greeting: Str = "hello, seq"; greeting') >/dev/null
  echo "hello.seq -c check exit: $?"
  echo
  echo "\$ cd $pkg && gleam run -m seq_compiler/main -- examples/todos.seq"
  (cd "$pkg" && gleam run -m seq_compiler/main -- examples/todos.seq) >/dev/null
  echo "todos.seq CLI exit: $?"
  echo
  # Run mode: the JS build evaluates IR through eyg_interpreter. The
  # artifact was built by scripts/seq-cli-check.sh above.
  artifact="$root/$pkg/build/dev/javascript/seq_compiler/gleam@@private_main_v1.19.2.mjs"
  node_bin="$(command -v node || true)"
  echo "\$ cd $pkg && $node_bin $artifact run --runtime node examples/todos.seq"
  (cd "$pkg" && "$node_bin" "$artifact" run --runtime node examples/todos.seq)
  echo "todos.seq run exit: $?"
  echo
  echo "\$ cd $pkg && $node_bin $artifact run --trusted -c '1 + 2 * 3'"
  (cd "$pkg" && "$node_bin" "$artifact" run --trusted -c '1 + 2 * 3')
  echo "-c trusted run exit: $?"
  echo
  echo "\$ cd $pkg && $node_bin $artifact run -c '1 + 2 * 3' (sandboxed by default)"
  (cd "$pkg" && "$node_bin" "$artifact" run -c '1 + 2 * 3')
  echo "-c sandboxed run exit: $?"
  echo
  # Canonical route: the launcher picks the first engine on PATH
  # (bun, then node, then quickjs) and runs the same artifact.
  echo "\$ cd $pkg && $node_bin bin/seq.mjs run --trusted -c '1 + 2 * 3'"
  (cd "$pkg" && "$node_bin" bin/seq.mjs run --trusted -c '1 + 2 * 3')
  echo "launcher run exit: $?"
  echo
  echo "\$ bin/agent/gate.sh seq_compiler"
  bin/agent/gate.sh seq_compiler
  echo "gate exit: $?"
  echo
  echo "\$ node scripts/mutation-check-seq.mjs"
  node scripts/mutation-check-seq.mjs
  echo "mutation exit: $?"
} | tee "$out"
