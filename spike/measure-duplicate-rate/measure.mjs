// M5 measurement spike: duplicate rate of top-level definitions.
//
// The roadmap's question ("Measure before deciding", definition-level
// addressing section): hash every definition in one real project and
// report the duplicate rate. <10% cross-package => M5 is "a compile-cache
// project wearing a storage costume" - ship M5.5 keyed on module CID
// instead; >=30% => the dedup case stands alone.
//
// Corpus: eyg_packages/ (the repository's own EYG package library).
// Identity: sha256 hex of dag_json.to_block(value) - the same canonical
// bytes the store hashes (verified byte-for-byte against a real store
// block, see README.md). Binder labels hash as-is: this is the UPPER
// bound on duplication (alpha-normalisation would merge more); M5's real
// pipeline normalises before serialising (G2 audit).
//
// Methodology (recorded in README.md):
//  - The corpus is the parser's own declaration view: the Let spine from
//    each file's root (do_gather in eyg/parser.mjs).
//  - A binding is an IMPORT ALIAS iff its value tree is built only from
//    {Reference, Select, Apply, Variable whose label is an earlier
//    alias}. Aliases are re-exports (`let list = @standard.list`,
//    `let reverse = list_helpers.reverse`): they carry no content, so
//    they are excluded from the duplicate rate and counted separately.
//    Everything else (lambdas, literals, builtins, effect expressions)
//    is a CONTENT DEFINITION - the units M5's definition blocks would
//    address and dedup.
//  - Vacant values (extern/todo) are skipped: no content.
//
// Run:  cd packages/gleam_parser && gleam build --target javascript
//       node spike/measure-duplicate-rate/measure.mjs
//       (paths resolve from the repository root)
import { all_from_string } from "../../packages/gleam_parser/build/dev/javascript/eyg_parser/eyg/parser.mjs";
import * as ir from "../../packages/gleam_parser/build/dev/javascript/eyg_ir/eyg/ir/tree.mjs";
import * as djson from "../../packages/gleam_parser/build/dev/javascript/eyg_ir/eyg/ir/dag_json.mjs";
import { createHash } from "node:crypto";
import { readFileSync, readdirSync, statSync } from "node:fs";
import { join } from "node:path";

const ROOT = "eyg_packages";

function walk(dir, out = []) {
  for (const name of readdirSync(dir).sort()) {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) walk(path, out);
    else if (name.endsWith(".eyg")) out.push(path);
  }
  return out;
}

function bytesOf(block) {
  if (block.bitOffset % 8 !== 0)
    throw new Error(`bitOffset ${block.bitOffset} is not byte-aligned`);
  const buf =
    block.rawBuffer instanceof Uint8Array
      ? block.rawBuffer
      : Uint8Array.from(Object.values(block.rawBuffer));
  const start = block.bitOffset >> 3;
  return buf.slice(start, start + block.byteSize);
}

// Is this value tree pure import plumbing? (see methodology above)
function isAliasShape(expr, aliasLabels) {
  if (Array.isArray(expr)) return isAliasShape(expr[0], aliasLabels);
  if (expr == null || typeof expr !== "object") return false;
  if (expr instanceof ir.Variable) return aliasLabels.has(expr.label);
  if (expr instanceof ir.Reference) return true;
  if (expr instanceof ir.Select) return true; // field getter: plumbing
  if (expr instanceof ir.Apply)
    return (
      isAliasShape(expr.func, aliasLabels) &&
      isAliasShape(expr.argument, aliasLabels)
    );
  return false; // Lambda, literals, builtins, effects, ... = content
}

// Package name(s) referenced anywhere in a value tree, for the deps view.
function referencedPackages(expr, out = new Set()) {
  if (Array.isArray(expr)) {
    referencedPackages(expr[0], out);
    return out;
  }
  if (expr == null || typeof expr !== "object") return out;
  if (expr instanceof ir.Reference) {
    const ref = expr.reference;
    if (ref instanceof ir.Package) out.add(ref.package);
    else if (ref instanceof ir.Version) out.add(ref.package);
    else if (ref instanceof ir.Pinned) out.add(ref.release?.package ?? "?");
  }
  for (const key of Object.keys(expr)) {
    const child = expr[key];
    if (child != null && typeof child === "object")
      referencedPackages(child, out);
  }
  return out;
}

// The parser's own declaration view: the Let spine from the root.
// Each spine binding gets a kind: "alias" (import plumbing), "vacant",
// or "content". aliasLabels grows in spine order (a name binds for the
// body, so alias references always point at earlier spine bindings).
function classifyBindings(node) {
  const bindings = [];
  const aliasLabels = new Set();
  let cur = node;
  while (cur[0] instanceof ir.Let) {
    const label = cur[0].label;
    const value = cur[0].definition;
    let kind;
    if (value[0] instanceof ir.Vacant) kind = "vacant";
    else if (isAliasShape(value, aliasLabels)) kind = "alias";
    else kind = "content";
    if (kind === "alias") aliasLabels.add(label);
    bindings.push({ label, value, kind, deps: referencedPackages(value) });
    cur = cur[0].body;
  }
  return bindings;
}

// Every label mentioned anywhere in a tree (Variable labels), for the
// unexported-helper proxy.
function mentionedLabels(node, out = new Set()) {
  if (Array.isArray(node)) {
    mentionedLabels(node[0], out);
    return out;
  }
  if (node == null || typeof node !== "object") return out;
  if (node instanceof ir.Variable) out.add(node.label);
  for (const key of Object.keys(node)) {
    const child = node[key];
    if (child != null && typeof child === "object") mentionedLabels(child, out);
  }
  return out;
}

function packageName(path) {
  const rel = path.slice(ROOT.length + 1);
  const slash = rel.indexOf("/");
  return slash === -1 ? "(root)" : rel.slice(0, slash);
}

const files = walk(ROOT);
const results = {
  corpus: ROOT,
  files: files.length,
  parseFailures: [],
  bindings: { total: 0, alias: 0, vacantSkipped: 0, content: 0 },
  referencedPackages: {},
  definitions: [],
};

for (const path of files) {
  let parsed;
  try {
    parsed = all_from_string(readFileSync(path, "utf8"));
  } catch (e) {
    results.parseFailures.push({ path, error: String(e) });
    continue;
  }
  if (parsed.constructor.name !== "Ok") {
    results.parseFailures.push({
      path,
      error: JSON.stringify(parsed[0])?.slice(0, 120),
    });
    continue;
  }
  const tree = parsed[0];
  if (tree == null) {
    results.parseFailures.push({ path, error: "empty result" });
    continue;
  }
  for (const b of classifyBindings(tree)) {
    results.bindings.total += 1;
    for (const pkg of b.deps)
      results.referencedPackages[pkg] = (results.referencedPackages[pkg] ?? 0) + 1;
    if (b.kind === "alias") {
      results.bindings.alias += 1;
      continue;
    }
    if (b.kind === "vacant") {
      results.bindings.vacantSkipped += 1;
      continue;
    }
    const bytes = bytesOf(djson.to_block(b.value));
    const hash = createHash("sha256").update(bytes).digest("hex");
    results.bindings.content += 1;
    results.definitions.push({ path, pkg: packageName(path), label: b.label, hash });
  }
}

// Duplicate analysis over CONTENT definitions
const byHash = new Map();
for (const d of results.definitions) {
  if (!byHash.has(d.hash)) byHash.set(d.hash, []);
  byHash.get(d.hash).push(d);
}
let withinPackageDups = 0;
let crossPackageDups = 0;
const dupExamples = [];
for (const [hash, defs] of byHash) {
  if (defs.length < 2) continue;
  const pkgs = new Set(defs.map((d) => d.pkg));
  if (pkgs.size === 1) withinPackageDups += defs.length - 1;
  else {
    crossPackageDups += defs.length - 1;
    if (dupExamples.length < 12)
      dupExamples.push({
        hash: hash.slice(0, 16),
        count: defs.length,
        where: defs.map((d) => `${d.pkg}:${d.label} (${d.path})`),
      });
  }
}
const withinExamples = [];
for (const [hash, defs] of byHash) {
  if (defs.length < 2) continue;
  const pkgs = new Set(defs.map((d) => d.pkg));
  if (pkgs.size === 1 && withinExamples.length < 6)
    withinExamples.push({
      hash: hash.slice(0, 16),
      count: defs.length,
      where: defs.map((d) => `${d.pkg}:${d.label} (${d.path})`),
    });
}

// Unexported-helper proxy: a content definition whose label is never
// mentioned as a Variable in any OTHER file of the same package.
// (Approximate: label collisions inflate "exported"; caveat recorded.)
const fileLabels = new Map(); // pkg -> Map(label -> Set(file))
for (const path of files) {
  let parsed;
  try {
    parsed = all_from_string(readFileSync(path, "utf8"));
  } catch {
    continue;
  }
  if (parsed.constructor.name !== "Ok" || parsed[0] == null) continue;
  const pkg = packageName(path);
  const set = fileLabels.get(pkg) ?? new Map();
  for (const label of mentionedLabels(parsed[0])) {
    if (!set.has(label)) set.set(label, new Set());
    set.get(label).add(path);
  }
  fileLabels.set(pkg, set);
}
let orphans = 0;
for (const d of results.definitions) {
  const set = fileLabels.get(d.pkg);
  const where = set?.get(d.label);
  const foreign = where ? [...where].some((f) => f !== d.path) : false;
  if (!foreign) orphans += 1;
}

const total = results.bindings.content;
const distinct = byHash.size;
const summary = {
  contentDefinitions: total,
  distinctHashes: distinct,
  withinPackageDuplicates: withinPackageDups,
  crossPackageDuplicates: crossPackageDups,
  duplicateRateCorpus: total ? (total - distinct) / total : 0,
  crossPackageRate: total ? crossPackageDups / total : 0,
  unexportedProxy: total ? orphans / total : 0,
  unexportedCount: orphans,
  verdict:
    total === 0
      ? "no data"
      : crossPackageDups / total < 0.1
        ? "<10%: M5 does not earn its keep - ship M5.5 keyed on module CID"
        : crossPackageDups / total >= 0.3
          ? ">=30%: the dedup case stands alone"
          : "10-30%: grey zone - report both readings to the operator",
};

console.log(
  JSON.stringify(
    {
      summary,
      bindings: results.bindings,
      referencedPackages: results.referencedPackages,
      parseFailures: results.parseFailures,
      dupExamples,
      withinExamples,
    },
    null,
    2,
  ),
);