// Host harness for examples/foreign.seq (QuickJS).
//
// QuickJS has no node:fs, so the compiled script is read with
// std.open. Everything else matches host_foreign.mjs: install the
// CounterApi record on globalThis.__seq_host and eval the script.
//
//   seq js --out /tmp/foreign.mjs examples/foreign.seq
//   qjs --std examples/host_foreign_qjs.mjs /tmp/foreign.mjs
globalThis.__seq_host = {
  make: () => ({ n: 0 }),
  read: (c) => c.n,
  increment: (c) => ({ n: c.n + 1 }),
};

const handle = std.open(scriptArgs[1], "r");
const text = handle.readAsString();
handle.close();
console.log(eval(text));
