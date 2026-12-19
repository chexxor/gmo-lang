// grout headless driver — the E2E agent's only interface to grout.
//
// Runs a keystroke script through grout's headless command surface
// (packages/grout/src/grout/commands.gleam: run_script, from the empty root
// hole) and reports what happened, per keystroke. The script format and the
// key table are documented in USAGE.md — this file is the harness, not the
// product; the agent never needs to read it.
//
// usage: bun driver.mjs <script-file>
// exit:  0 = the script ran to completion; 1 = a keystroke was refused;
//        2 = script parse error; 3 = grout build modules missing.

import { readFileSync, existsSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const here = dirname(fileURLToPath(import.meta.url));
const buildRoot = join(here, "..", "..", "packages", "grout", "build", "dev", "javascript");

if (!existsSync(join(buildRoot, "grout", "grout", "commands.mjs"))) {
  console.error("driver: grout build modules missing — run `gleam build --target javascript` in packages/grout first");
  process.exit(3);
}

const c = await import(join(buildRoot, "grout", "grout", "commands.mjs"));
const p = await import(join(buildRoot, "grout", "grout", "projection.mjs"));
const cr = await import(join(buildRoot, "grout", "grout", "create.mjs"));
const r = await import(join(buildRoot, "grout", "grout", "result.mjs"));
const ir = await import(join(buildRoot, "eyg_ir", "eyg", "ir", "tree.mjs"));
const cst = await import(join(buildRoot, "eyg_parser", "eyg", "parser", "cst.mjs"));
const dicts = await import(join(buildRoot, "gleam_stdlib", "gleam", "dict.mjs"));
const { Empty } = await import(join(buildRoot, "grout", "gleam.mjs"));

// The kind constructors live in create.mjs (WrapKind/MemberKind are create's
// types) — the UAT re-cut found the old map pointing at commands.mjs, where
// every entry was undefined: `wrap`/`member` had never worked (the E2E
// reference script never exercises them). Fixed here; recorded in the V7
// closure report.
const wrapKinds = {
  lambda: cr.WrapKind$WrapLambda$const,
  list: cr.WrapKind$WrapList$const,
  record: cr.WrapKind$WrapRecord$const,
  let: cr.WrapKind$WrapLet$const,
  apply_fun: cr.WrapKind$WrapApplyFun$const,
  apply_arg: cr.WrapKind$WrapApplyArg$const,
  match: cr.WrapKind$WrapMatch$const,
};
const memberKinds = {
  record: cr.MemberKind$MemberRecord$const,
  list: cr.MemberKind$MemberList$const,
  match: cr.MemberKind$MemberMatch$const,
  argument: cr.MemberKind$MemberArgument$const,
};

// Fail fast on a missing constructor: the map pointing at the wrong module
// once made every kind undefined, and the verbs failed with a misleading
// "needs a kind" (the V7 closure report records the fix).
for (const [name, value] of Object.entries({ ...wrapKinds, ...memberKinds })) {
  if (!value) {
    console.error(`driver: kind constructor missing: ${name} — the build module layout changed`);
    process.exit(3);
  }
}

// ---------------------------------------------------------------------------
// script parsing: one command per line; `#` starts a comment
// ---------------------------------------------------------------------------

function parseScript(text, path) {
  const keys = [];
  const names = [];
  const lines = text.split("\n");
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i].trim();
    if (line === "" || line.startsWith("#")) continue;
    const sp = line.indexOf(" ");
    const verb = sp === -1 ? line : line.slice(0, sp);
    const rest = sp === -1 ? "" : line.slice(sp + 1);
    const at = (key, name) => { keys.push(key); names.push(name); };
    switch (verb) {
      case "char":
        if (rest === "") fail(path, i + 1, "char needs text");
        for (const ch of Array.from(rest)) at(new c.KeyChar(ch), `char ${JSON.stringify(ch)}`);
        break;
      case "enter": at(new c.KeyEnter(), "enter"); break;
      case "escape": at(new c.KeyEscape(), "escape"); break;
      case "tab": at(new c.KeyTab(), "tab"); break;
      case "shift-tab": at(new c.KeyShiftTab(), "shift-tab"); break;
      case "expand": at(new c.KeyExpand(), "expand"); break;
      case "shrink": at(new c.KeyShrink(), "shrink"); break;
      case "left": at(new c.KeyArrowLeft(), "left"); break;
      case "right": at(new c.KeyArrowRight(), "right"); break;
      case "up": at(new c.KeyArrowUp(), "up"); break;
      case "string": if (rest === "") fail(path, i + 1, "string needs text"); at(new c.KeyString(rest), `string ${JSON.stringify(rest)}`); break;
      case "int": if (!/^-?\d+$/.test(rest.trim())) fail(path, i + 1, "int needs an integer"); at(new c.KeyInteger(parseInt(rest.trim(), 10)), `int ${rest.trim()}`); break;
      case "var": if (rest === "") fail(path, i + 1, "var needs a name"); at(new c.KeyVariable(rest), `var ${rest}`); break;
      case "builtin": if (rest === "") fail(path, i + 1, "builtin needs a name"); at(new c.KeyBuiltin(rest), `builtin ${rest}`); break;
      case "ref": if (rest === "") fail(path, i + 1, "ref needs a location"); at(new c.KeyReference(rest), `ref ${rest}`); break;
      case "tagged": if (rest === "") fail(path, i + 1, "tagged needs a label"); at(new c.KeyTagged(rest), `tagged ${rest}`); break;
      case "field": if (rest === "") fail(path, i + 1, "field needs a label"); at(new c.KeyFieldAccess(rest), `field ${rest}`); break;
      case "overwrite": if (rest === "") fail(path, i + 1, "overwrite needs a label"); at(new c.KeyOverwrite(rest), `overwrite ${rest}`); break;
      case "empty": at(new c.KeyEmpty(), "empty"); break;
      case "nocases": at(new c.KeyNoCases(), "nocases"); break;
      case "hole": at(new c.KeyHole(), "hole"); break;
      case "spread": at(new c.KeySpread(), "spread"); break;
      case "else": at(new c.KeyElse(), "else"); break;
      case "split": at(new c.KeySplit(), "split"); break;
      case "abstract": if (rest === "") fail(path, i + 1, "abstract needs a name"); at(new c.KeyAbstract(rest), `abstract ${rest}`); break;
      case "sibling": if (rest === "") fail(path, i + 1, "sibling needs a label"); at(new c.KeySibling(rest), `sibling ${rest}`); break;
      case "member": {
        const [kind, ...label] = rest.split(" ");
        if (!memberKinds[kind]) fail(path, i + 1, `member needs a kind (${Object.keys(memberKinds).join("|")}) and a label`);
        at(new c.KeyMember(memberKinds[kind], label.join(" ")), `member ${kind} ${label.join(" ")}`);
        break;
      }
      case "wrap": {
        const [kind, ...label] = rest.split(" ");
        if (!wrapKinds[kind]) fail(path, i + 1, `wrap needs a kind (${Object.keys(wrapKinds).join("|")}) and a label`);
        at(new c.KeyWrap(wrapKinds[kind], label.join(" ")), `wrap ${kind} ${label.join(" ")}`);
        break;
      }
      // V3-V6 verbs (the UAT re-cut, 2026-12-19): the repair family, the
      // backpack, the membrane fill and the history. `run` is NOT a keystroke
      // — the panel is derived, never stored (V5's posture); the marker
      // evaluates it at that point in the script and moves no state.
      case "delete": at(new c.KeyDelete(), "delete"); break;
      case "undo": at(new c.KeyUndo(), "undo"); break;
      case "redo": at(new c.KeyRedo(), "redo"); break;
      case "remove-member": at(new c.KeyRemoveMember(), "remove-member"); break;
      case "pickup": at(new c.KeyPickUp(), "pickup"); break;
      case "putdown": at(new c.KeyPutDown(), "putdown"); break;
      case "fill": {
        if (rest === "") fail(path, i + 1, "fill needs a term body");
        const body = parseBody(rest);
        if (!body) fail(path, i + 1, `fill body does not parse: ${JSON.stringify(rest)}`);
        at(new c.KeyFillWith(body), `fill ${JSON.stringify(rest)}`);
        break;
      }
      case "run": at({ runMarker: true }, "run"); break;
      default:
        fail(path, i + 1, `unknown command ${JSON.stringify(verb)} — see USAGE.md for the key table`);
    }
  }
  return { keys, names };
}

function fail(path, line, why) {
  console.error(`driver: ${path}:${line}: ${why}`);
  process.exit(2);
}

// The fill body arrives parsed (the KeyFillWith contract — a TUI binding
// parses the typed term first). A body that does not parse is a script error,
// not a runtime refusal.
function parseBody(text) {
  const parsed = cst.parse(text);
  if (parsed.constructor.name !== "Ok") return null;
  const maybe = cst.to_ir(parsed[0]);
  if (maybe.constructor.name !== "Some") return null;
  return ir.clear_annotation(maybe[0]);
}

// ---------------------------------------------------------------------------
// running: one fold through apply; trace per keystroke; the `run` marker
// evaluates the result panel where it sits in the script
// ---------------------------------------------------------------------------

function countMembranes(membranes) {
  let n = 0;
  let items = dicts.to_list(membranes);
  while (items && !(items instanceof Empty)) {
    n += 1;
    items = items.tail;
  }
  return n;
}

function projectText(doc) {
  const proj = p.project(doc);
  if (proj.constructor.name === "Ok") return { text: proj[0].text };
  return { error: proj[0].what ?? "projection refused" };
}

function countHoles(node) {
  const [exp] = node;
  let n = ir.Expression$isVacant(exp) ? 1 : 0;
  let kids = ir.children(node);
  while (kids && !(kids instanceof Empty)) {
    n += countHoles(kids.head);
    kids = kids.tail;
  }
  return n;
}

const scriptPath = process.argv[2];
if (!scriptPath) {
  console.error("usage: bun driver.mjs <script-file>");
  process.exit(2);
}
if (!existsSync(scriptPath)) {
  console.error(`driver: no such script file: ${scriptPath}`);
  process.exit(2);
}
const { keys, names } = parseScript(readFileSync(scriptPath, "utf8"), scriptPath);
console.log(`grout driver: ${scriptPath} (${names.length} keystrokes)`);

// One fold through apply — the same fold run_script performs (run_script is
// go_script over initial). A `run` marker evaluates the result panel at that
// point in the script and moves no state (V5: the panel is derived, never
// stored — it is not a Command). A refusal stops the script: a script must
// all land, and the refusal is reported, never swallowed.
let state = c.initial();
let lastText = "";
for (let i = 0; i < keys.length; i++) {
  const item = keys[i];
  if (item && item.runMarker === true) {
    const doc = c.State$State$doc(state);
    const panelText = r.render(r.run(doc));
    console.log(`  ${i + 1}. run -> panel ${JSON.stringify(panelText)}`);
    continue;
  }
  const step = c.apply(state, c.interpret(item));
  if (step.constructor.name === "Error") {
    const refusal = step[0];
    console.log(`  ${i + 1}. ${names[i]} -> REFUSED (${refusal.constructor.name}): ${refusal.what ?? "(no reason)"}`);
    console.log("---");
    console.log("status: refused");
    console.log(`reason: ${refusal.what ?? "(no reason)"}`);
    process.exit(1);
  }
  state = step[0];
  const doc = c.State$State$doc(state);
  const proj = projectText(doc);
  lastText = proj.text ?? "";
  const sel = c.State$State$sel(state);
  console.log(`  ${i + 1}. ${names[i]} -> ok | ${JSON.stringify(lastText)} | sel ${sel.anchor}-${sel.focus}`);
}

const finalDoc = c.State$State$doc(state);
const holes = countHoles(finalDoc);
console.log("---");
console.log("status: complete");
console.log(`keys: ${names.length}`);
console.log(`holes: ${holes}`);
console.log(`membranes: ${countMembranes(c.State$State$membranes(state))}`);
console.log(`text: ${JSON.stringify(lastText)}`);
process.exit(0);