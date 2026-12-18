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
const ir = await import(join(buildRoot, "eyg_ir", "eyg", "ir", "tree.mjs"));
const { Empty } = await import(join(buildRoot, "grout", "gleam.mjs"));

const wrapKinds = {
  lambda: c.WrapKind$WrapLambda$const,
  list: c.WrapKind$WrapList$const,
  record: c.WrapKind$WrapRecord$const,
  let: c.WrapKind$WrapLet$const,
  apply_fun: c.WrapKind$WrapApplyFun$const,
  apply_arg: c.WrapKind$WrapApplyArg$const,
  match: c.WrapKind$WrapMatch$const,
};
const memberKinds = {
  record: c.MemberKind$MemberRecord$const,
  list: c.MemberKind$MemberList$const,
  match: c.MemberKind$MemberMatch$const,
  argument: c.MemberKind$MemberArgument$const,
};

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

// ---------------------------------------------------------------------------
// running: a Gleam list of keys, folded by run_script; trace per keystroke
// ---------------------------------------------------------------------------

function toGleamList(items) {
  // Gleam lists are cons cells; build by prepending in reverse so the final
  // list is in script order.
  let list = EmptyList;
  for (let i = items.length - 1; i >= 0; i--) list = NonEmpty(items[i], list);
  return list;
}

const { List$Empty$const: EmptyList, List$NonEmpty: NonEmpty } =
  await import(join(buildRoot, "grout", "gleam.mjs"));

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

const result = c.run_script(toGleamList(keys));
const ctor = result.constructor.name;
if (ctor === "Error") {
  // The refusal happened somewhere in the fold; report it with the key count
  // the fold consumed is not recoverable from the surface, so report the
  // refusal and stop — the script must be edited.
  const refusal = result[0];
  console.log(`  ... REFUSED (${refusal.constructor.name}): ${refusal.what ?? "(no reason)"}`);
  console.log("---");
  console.log("status: refused");
  console.log(`reason: ${refusal.what ?? "(no reason)"}`);
  process.exit(1);
}

// Completed: re-fold key by key for the per-keystroke trace (the fold above
// is the truth; the trace is the same fold replayed for reporting).
let state = c.initial();
let lastText = "";
for (let i = 0; i < keys.length; i++) {
  const step = c.apply(state, c.interpret(keys[i]));
  if (step.constructor.name === "Error") {
    // Unreachable: run_script already completed. Reported if it ever fires.
    console.log(`  ${i + 1}. ${names[i]} -> REFUSED: ${step[0].what}`);
    console.log("---");
    console.log("status: refused");
    console.log(`reason: ${step[0].what}`);
    process.exit(1);
  }
  state = step[0];
  const doc = c.State$State$doc(state);
  const proj = projectText(doc);
  lastText = proj.text ?? "";
  console.log(`  ${i + 1}. ${names[i]} -> ok | ${JSON.stringify(lastText)}`);
}

const finalDoc = c.State$State$doc(state);
const holes = countHoles(finalDoc);
console.log("---");
console.log("status: complete");
console.log(`keys: ${names.length}`);
console.log(`holes: ${holes}`);
console.log(`text: ${JSON.stringify(lastText)}`);
process.exit(0);