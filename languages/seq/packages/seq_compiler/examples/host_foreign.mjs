// Host harness for examples/foreign.seq (Node/Bun).
//
// Installs the CounterApi record on globalThis.__seq_host — the one
// global a program with `host` declarations can see — then evaluates
// the compiled script and prints its value. Compile first:
//
//   seq js --out /tmp/foreign.mjs examples/foreign.seq
//   node examples/host_foreign.mjs /tmp/foreign.mjs   # prints 2
//
// The record's methods are plain JavaScript functions; SEQ's
// zero-argument convention means `make` takes the dummy unit
// argument first.
import { readFileSync } from "node:fs";

globalThis.__seq_host = {
  make: () => ({ n: 0 }),
  read: (c) => c.n,
  increment: (c) => ({ n: c.n + 1 }),
};

const text = readFileSync(process.argv[2], "utf8");
console.log(eval(text));
