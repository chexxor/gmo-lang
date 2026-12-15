// iface-subtyping spike — measurement.
//
// Runs the judgment over the corpus pairs captured by capture.mjs, after a
// self-test of the judgment on synthetic types. For each pair it reports:
// the verdict (strict and optimistic cut), the rules that fired, and whether
// the verdict matches what the change actually does to a dependent.
//
// Run:  node spike/iface-subtyping/capture.mjs spike/iface-subtyping/corpus/*.eyg
//       node spike/iface-subtyping/measure.mjs
import { readFileSync, writeFileSync } from "node:fs";
import { join, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { interfaceLe } from "./judgment.mjs";

const DIR = dirname(fileURLToPath(import.meta.url));
const captured = JSON.parse(readFileSync(join(DIR, "captured.json"), "utf8"));

// ---- self-test: the judgment on synthetic types (captured format) ----
const T = {
  int: { tag: "Integer" },
  str: { tag: "String" },
  never: { tag: "Never" },
  v0: { tag: "Var", key: [true, 0] },
  v1: { tag: "Var", key: [true, 1] },
  rec: (...fields) => ({
    tag: "Record",
    rows: fields.reduceRight((tail, [l, v]) => ({ tag: "RowExtend", label: l, value: v, tail }), { tag: "Empty" }),
  }),
  un: (...fields) => ({
    tag: "Union",
    rows: fields.reduceRight((tail, [l, v]) => ({ tag: "RowExtend", label: l, value: v, tail }), { tag: "Empty" }),
  }),
  openRec: (l, v) => ({ tag: "Record", rows: { tag: "RowExtend", label: l, value: v, tail: { tag: "Var", key: [true, 9] } } }),
  openUn: (l, v) => ({ tag: "Union", rows: { tag: "RowExtend", label: l, value: v, tail: { tag: "Var", key: [true, 9] } } }),
  fun: (arg, ret) => ({ tag: "Fun", arg, eff: { tag: "Empty" }, ret }),
  eff: (label, lift, reply) => ({ tag: "EffectExtend", label, lift, reply, tail: { tag: "Empty" } }),
  funEff: (arg, eff, ret) => ({ tag: "Fun", arg, eff, ret }),
};

const selfTests = [
  ["identity", T.int, T.int, "yes"],
  ["constructor mismatch", T.str, T.int, "no"],
  ["never is bottom", T.never, T.int, "yes"],
  ["only never is never", T.int, T.never, "no"],
  ["record wider is subtype", T.rec(["a", T.int], ["b", T.str]), T.rec(["a", T.int]), "yes"],
  ["record narrower is not", T.rec(["a", T.int]), T.rec(["a", T.int], ["b", T.str]), "no"],
  ["union narrower is subtype", T.un(["Ok", T.int], ["Error", T.int]), T.un(["Ok", T.int], ["Error", T.int], ["Timeout", T.int]), "yes"],
  ["union wider is not", T.un(["Ok", T.int], ["Error", T.int], ["Timeout", T.int]), T.un(["Ok", T.int], ["Error", T.int]), "no"],
  ["fun identical", T.fun(T.int, T.str), T.fun(T.int, T.str), "yes"],
  ["fun arg contravariant: new arg narrower breaks old callers", T.fun(T.rec(["a", T.int], ["b", T.int]), T.str), T.fun(T.rec(["a", T.int]), T.str), "no"],
  ["fun arg contravariant: new arg wider keeps old callers safe", T.fun(T.rec(["a", T.int]), T.str), T.fun(T.rec(["a", T.int], ["b", T.int]), T.str), "yes"],
  ["fun ret covariant: narrowed ret is subtype", T.fun(T.v0, T.un(["Ok", T.int])), T.fun(T.v0, T.un(["Ok", T.int], ["Error", T.int])), "yes"],
  ["poly identity matches poly identity", T.fun(T.v0, T.v0), T.fun(T.v0, T.v0), "yes"],
  ["poly identity is not the two-var type", T.fun(T.v0, T.v0), T.fun(T.v0, T.v1), "no"],
  ["poly vs mono is stuck (strict)", T.fun(T.int, T.int), T.fun(T.v0, T.v1), "stuck"],
  ["open tail vs closed is stuck (strict)", T.openRec("a", T.int), T.rec(["a", T.int]), "stuck"],
  // Conservative tail policy: the verdict depends on the policy, not the types.
  ["conservative: union new-open vs old-closed is no", T.openUn("Ok", T.int), T.un(["Ok", T.int], ["Error", T.int]), "no", "conservative"],
  ["conservative: record old-open vs new-closed is no", T.rec(["a", T.int]), T.openRec("a", T.int), "no", "conservative"],
  ["conservative: union old-open vs new-closed is yes", T.un(["Ok", T.int]), T.openUn("Ok", T.int), "yes", "conservative"],
  // Effect rows: the new function may raise no effect the old did not.
  ["effect subset: new raises nothing", T.funEff(T.int, { tag: "Empty" }, T.str), T.funEff(T.int, T.eff("Abort", T.str, T.never), T.str), "yes"],
  ["effect superset: new raises an unhandled effect", T.funEff(T.int, T.eff("Abort", T.str, T.never), T.str), T.funEff(T.int, { tag: "Empty" }, T.str), "no"],
  ["effect payload wider than old", T.funEff(T.int, T.eff("Abort", T.rec(["a", T.int]), T.never), T.str), T.funEff(T.int, T.eff("Abort", T.str, T.never), T.str), "no"],
];

let selfFail = 0;
console.log("== self-test ==");
for (const [name, tB, tA, expected, policy] of selfTests) {
  const r = interfaceLe({ x: tA }, { x: tB }, policy ? { tailPolicy: policy } : {});
  const ok = r.verdict === expected;
  if (!ok) selfFail++;
  console.log(`${ok ? "ok  " : "FAIL"} ${name}: ${r.verdict} (expected ${expected}${policy ? ", " + policy : ""})`);
}
console.log(selfFail === 0 ? "self-test: all pass" : `self-test: ${selfFail} FAILURES`);

// ---- the corpus ----
// expected: what the change actually does to a dependent written against
// the old interface (the ground truth the judgment is measured against).
const pairs = [
  {
    id: 1,
    name: "locate_me: record-error contract -> Ok/Error tags (REAL, e786cbe0)",
    old: "pair1-old-raw.eyg",
    new: "pair1-new.eyg",
    expected: "n/a",
    note: "the old fence does not parse: the old contract was never typecheckable",
  },
  {
    id: 2,
    name: "a new function added to the interface",
    old: "pair2-old.eyg",
    new: "pair2-new.eyg",
    expected: "yes",
    note: "old code never names the new export; width only",
  },
  {
    id: 3,
    name: "record field added in ARGUMENT position (contravariant)",
    old: "pair3-old.eyg",
    new: "pair3-new.eyg",
    expected: "no",
    note: "old callers pass {a}, the new label demands {a, b}",
  },
  {
    id: 4,
    name: "return union narrowed (Error variant gone)",
    old: "pair4-old.eyg",
    new: "pair4-new.eyg",
    expected: "no",
    note: "a dependent matching Error exhaustively breaks; the row rule alone says yes - the unsoundness case",
  },
  {
    id: 5,
    name: "field renamed in a struct",
    old: "pair5-old.eyg",
    new: "pair5-new.eyg",
    expected: "no",
    note: "the old field is missing from the new argument",
  },
  {
    id: 6,
    name: "union variant renamed Error -> Timeout (probe)",
    old: "probe6-old.eyg",
    new: "probe6-new.eyg",
    expected: "no",
    note: "exhaustive matchers on Error break; the judgment cannot see dependents' usage",
  },
];

console.log("\n== corpus ==");
const results = [];
for (const pair of pairs) {
  const oldCap = captured[pair.old];
  const newCap = captured[pair.new];
  const row = { id: pair.id, name: pair.name, expected: pair.expected, note: pair.note };

  if (!oldCap || oldCap.parse !== "ok") {
    row.strict = "n/a";
    row.optimistic = "n/a";
    row.rules = [`old side ${oldCap ? oldCap.parse : "missing"} (${oldCap?.reason ?? "-"}) - the judgment has no old type to compare against`];
    results.push(row);
    console.log(`pair ${pair.id}: ${row.strict} - ${row.rules[0]}`);
    continue;
  }

  const strict = interfaceLe(oldCap.bindings, newCap.bindings, { tailPolicy: "stuck" });
  const optimistic = interfaceLe(oldCap.bindings, newCap.bindings, { tailPolicy: "wave" });
  const conservative = interfaceLe(oldCap.bindings, newCap.bindings, { tailPolicy: "conservative" });
  row.strict = strict.verdict;
  row.optimistic = optimistic.verdict;
  row.conservative = conservative.verdict;
  row.rules = strict.rules;
  row.oldTypes = oldCap.bindings;
  row.newTypes = newCap.bindings;
  results.push(row);
  console.log(`pair ${pair.id} [${pair.name}]`);
  console.log(`  stuck=${strict.verdict} wave=${optimistic.verdict} conservative=${conservative.verdict} expected=${pair.expected}`);
  for (const line of strict.rules) console.log("  | " + line);
}

console.log("\n== summary ==");
for (const row of results) {
  const match =
    row.strict === row.expected ||
    row.conservative === row.expected ||
    (row.expected === "n/a" && row.strict === "n/a");
  console.log(`pair ${row.id}: stuck=${row.strict} wave=${row.optimistic} conservative=${row.conservative} expected=${row.expected} ${match ? "MATCH(some policy)" : "NO POLICY MATCHES"}`);
}

writeFileSync(join(DIR, "measurements.json"), JSON.stringify({ selfFail, results }, null, 2) + "\n");
console.log("\nwrote measurements.json");