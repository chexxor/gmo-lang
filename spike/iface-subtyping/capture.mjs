// iface-subtyping spike — capture phase.
//
// Runs the REAL checker (the gate-built gleam_analysis JS inside the
// gleam_cli build tree — one consistent set of dependency copies; the
// parser-only and analysis-only build trees each embed their own eyg_ir
// and instanceof fails across them, see results.md "harness") over every
// corpus module, extracts each top-level binding's generalized type from
// the innermost let's environment, and freezes the result in captured.json.
//
// The corpus modules are self-contained (builtins only, `!name` form):
// imports would raise Lookup steps this harness does not resolve.
//
// Run:  node spike/iface-subtyping/capture.mjs
//       (from the repository root; needs the CLI's JS build — the gate
//        produces it; see README.md for the rebuild command)
const B = new URL("../../packages/gleam_cli/build/dev/javascript/", import.meta.url).pathname;
const { all_from_string } = await import(B + "eyg_parser/eyg/parser.mjs");
const ctx = await import(B + "eyg_analysis/eyg/analysis/inference/levels_j/contextual.mjs");
const t = await import(B + "eyg_analysis/eyg/analysis/type_/isomorphic.mjs");
import { readFileSync, writeFileSync } from "node:fs";
import { join, dirname } from "node:path";
import { fileURLToPath } from "node:url";

const CORPUS = join(dirname(fileURLToPath(import.meta.url)), "corpus");

// Gleam List -> JS array (the build's lists are NonEmpty/Empty linked structures).
function listToArray(list) {
  const out = [];
  let cur = list;
  while (cur && cur.constructor && cur.constructor.name === "NonEmpty") {
    out.push(cur.head);
    cur = cur.tail;
  }
  return out;
}

// Serialize a Type(var) value (isomorphic.gleam) to tagged JSON.
function typeToJson(type_) {
  if (type_ instanceof t.Var) {
    // Mono vars are Int keys; Poly vars are #(Bool, Int): [true, i] is
    // generalized, [false, i] existential (binding.gleam:60-107).
    return { tag: "Var", key: type_.key };
  }
  if (type_ instanceof t.Fun) {
    return { tag: "Fun", arg: typeToJson(type_[0]), eff: typeToJson(type_[1]), ret: typeToJson(type_[2]) };
  }
  if (type_ instanceof t.RowExtend) {
    return { tag: "RowExtend", label: type_[0], value: typeToJson(type_[1]), tail: typeToJson(type_[2]) };
  }
  if (type_ instanceof t.EffectExtend) {
    return {
      tag: "EffectExtend",
      label: type_[0],
      lift: typeToJson(type_[1][0]),
      reply: typeToJson(type_[1][1]),
      tail: typeToJson(type_[2]),
    };
  }
  if (type_ instanceof t.List) return { tag: "List", inner: typeToJson(type_[0]) };
  if (type_ instanceof t.Record) return { tag: "Record", rows: typeToJson(type_[0]) };
  if (type_ instanceof t.Union) return { tag: "Union", rows: typeToJson(type_[0]) };
  if (type_ instanceof t.Promise) return { tag: "Promise", inner: typeToJson(type_[0]) };
  for (const leaf of ["Binary", "Integer", "String", "Empty", "Never"]) {
    if (type_ instanceof t[leaf]) return { tag: leaf };
  }
  throw new Error("unknown type constructor: " + type_?.constructor?.name);
}

// Count Error verdicts in the inferred tree (every node meta is
// #(result, type, eff, env); result is Ok/Error).
function countErrors(node) {
  let n = 0;
  const meta = node[1];
  if (Array.isArray(meta) && meta[0] && meta[0].constructor && meta[0].constructor.name === "Error") n++;
  const expr = node[0];
  if (expr?.constructor?.name === "Let") {
    n += countErrors(expr.definition);
    n += countErrors(expr.body);
  } else if (expr?.constructor?.name === "Lambda") {
    n += countErrors(expr.body);
  } else if (expr?.constructor?.name === "Apply") {
    n += countErrors(expr.func);
    n += countErrors(expr.argument);
  }
  return n;
}

// Walk to the innermost body node and read the env from its meta: the env
// of the last let carries every top-level binding as a generalized scheme.
// A node is #(expr, meta); a Let's body field is the next node.
function innermostEnv(tree) {
  let node = tree;
  let guard = 0;
  while (node[0]?.constructor?.name === "Let" && guard++ < 1000) node = node[0].body;
  const env = node[1]?.[3];
  return Array.isArray(env) ? env : listToArray(env);
}

const modules = process.argv.slice(2);
if (modules.length === 0) {
  console.error("usage: node capture.mjs <module.eyg>...");
  process.exit(1);
}

const out = {};
for (const path of modules) {
  const code = readFileSync(path, "utf8");
  const entry = { file: path.split("/").pop() };
  const parsed = all_from_string(code);
  if (!parsed || parsed.constructor.name !== "Ok") {
    entry.parse = "fail";
    entry.reason = String(parsed?.[0]?.constructor?.name ?? parsed);
    out[entry.file] = entry;
    console.error(`${entry.file}: parse ${entry.parse} (${entry.reason})`);
    continue;
  }
  entry.parse = "ok";
  const step = ctx.check(ctx.pure(), parsed[0]);
  if (!ctx.Step$isDone(step)) {
    entry.check = "lookup"; // an import or reference this harness does not resolve
    out[entry.file] = entry;
    console.error(`${entry.file}: parse ok, check ${entry.check}`);
    continue;
  }
  const analysis = step[0];
  entry.check = "done";
  entry.errors = countErrors(analysis.tree);
  const bindings = {};
  for (const [label, poly] of innermostEnv(analysis.tree)) {
    // A Poly is a Type whose vars are #(Bool, Int); serialize as-is.
    bindings[label] = typeToJson(poly);
  }
  entry.bindings = bindings;
  out[entry.file] = entry;
  console.error(`${entry.file}: parse ok, check ${entry.check}, ${entry.errors} errors, bindings: ${Object.keys(bindings).join(", ")}`);
}

writeFileSync(join(dirname(fileURLToPath(import.meta.url)), "captured.json"), JSON.stringify(out, null, 2) + "\n");
console.error("wrote captured.json");