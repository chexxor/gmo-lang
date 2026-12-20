// grout browser shell — a thin host over the pure Gleam core.
//
// The host owns only presentation and input routing: it renders the
// projection's shards, forwards clicks/keystrokes as Key values through
// commands.apply, and renders the derived result panel. Every edit, motion
// and refusal decision happens in packages/grout/src/grout/*.gleam — no
// editor logic lives here (PLAN.md D4: pure cores, hosts as shells).
//
// Run (from packages/grout, after `gleam build --target javascript`):
//   python3 -m http.server 8125
//   open http://127.0.0.1:8125/index.html

import { initial, apply, interpret, State$State } from "../build/dev/javascript/grout/grout/commands.mjs";
import { project, Projected$Projected$text, Projected$Projected$shards } from "../build/dev/javascript/grout/grout/projection.mjs";
import { run, render } from "../build/dev/javascript/grout/grout/result.mjs";
import { programs } from "../build/dev/javascript/grout/grout/corpus_snapshot.mjs";
import { WrapKind$WrapLambda$const, WrapKind$WrapList$const, WrapKind$WrapRecord$const, WrapKind$WrapLet$const, WrapKind$WrapApplyFun$const, WrapKind$WrapApplyArg$const, WrapKind$WrapMatch$const, MemberKind$MemberRecord$const, MemberKind$MemberList$const, MemberKind$MemberMatch$const, MemberKind$MemberArgument$const } from "../build/dev/javascript/grout/grout/create.mjs";
import { Key$KeyTab$const, Key$KeyShiftTab$const, Key$KeyEnter$const, Key$KeyEscape$const, Key$KeyExpand$const, Key$KeyShrink$const, Key$KeyArrowLeft$const, Key$KeyArrowRight$const, Key$KeyArrowUp$const, Key$KeyChar, Key$KeyWrap, Key$KeyMember, Key$KeyVariable, Key$KeyInteger, Key$KeyString, Key$KeyEmpty$const, Key$KeyNoCases$const, Key$KeyHole$const, Key$KeyElse$const, Key$KeyDelete$const, Key$KeyUndo$const, Key$KeyRedo$const, Key$KeyFillWith } from "../build/dev/javascript/grout/grout/commands.mjs";
import { Sel$Sel } from "../build/dev/javascript/grout/grout/cursor.mjs";
import { empty as historyEmpty } from "../build/dev/javascript/grout/grout/history.mjs";
import { empty as membraneEmpty } from "../build/dev/javascript/grout/grout/membrane.mjs";
import { Option$None$const } from "../build/dev/javascript/gleam_stdlib/gleam/option.mjs";
import { expect_all_with_types, render as renderExpectation, render_node_type as renderNodeType } from "../build/dev/javascript/grout/grout/expect.mjs";
import { render as renderMembrane } from "../build/dev/javascript/grout/grout/membrane.mjs";
import { save as storageSave, load_state as storageLoadState } from "../build/dev/javascript/grout/grout/storage.mjs";
import { to_list as dictToList } from "../build/dev/javascript/gleam_stdlib/gleam/dict.mjs";
import { Empty } from "../build/dev/javascript/grout/gleam.mjs";
import { parse as parseSource, to_ir } from "../build/dev/javascript/eyg_parser/eyg/parser/cst.mjs";
import { clear_annotation, children as irChildren, Expression$isVacant, Expression$isApply, Expression$isLet, Expression$isLambda, Expression$isVariable, Expression$isInteger, Expression$isString, Expression$isBuiltin, Expression$isTag, Expression$isCons, Expression$isExtend, Expression$isEmpty, Expression$isTail, Expression$isSelect, Expression$isCase, Expression$isBinary, integer as irInteger, string as irString } from "../build/dev/javascript/eyg_ir/eyg/ir/tree.mjs";

const $ = (sel) => document.querySelector(sel);
let state = initial();
let lastNote = "started from the empty root hole";

const WRAP_KINDS = { lambda: WrapKind$WrapLambda$const, list: WrapKind$WrapList$const, record: WrapKind$WrapRecord$const, let: WrapKind$WrapLet$const, apply_fun: WrapKind$WrapApplyFun$const, apply_arg: WrapKind$WrapApplyArg$const, match: WrapKind$WrapMatch$const };
const MEMBER_KINDS = { record: MemberKind$MemberRecord$const, list: MemberKind$MemberList$const, match: MemberKind$MemberMatch$const, argument: MemberKind$MemberArgument$const };

function listToArray(list) {
  const out = [];
  let node = list;
  while (node && !(node instanceof Empty)) { out.push(node.head); node = node.tail; }
  return out;
}

function countHoles(node) {
  const [exp] = node;
  let n = Expression$isVacant(exp) ? 1 : 0;
  for (const child of listToArray(irChildren(node))) n += countHoles(child);
  return n;
}

function countMembranes(membranes) {
  return listToArray(dictToList(membranes)).length;
}

// Selection-kind naming for the status line (T1A, host presentation only):
// the constructor kind of the node the focus shard addresses. Holes get
// the Hazel-style "Expression hole"; leaves name their literal kind.
function kindName(exp) {
  if (Expression$isVacant(exp)) return "Expression hole";
  if (Expression$isApply(exp)) return "Apply";
  if (Expression$isLet(exp)) return "Let expression";
  if (Expression$isLambda(exp)) return "Lambda";
  if (Expression$isVariable(exp)) return "Variable";
  if (Expression$isInteger(exp)) return "Integer literal";
  if (Expression$isString(exp)) return "String literal";
  if (Expression$isBuiltin(exp)) return "Builtin";
  if (Expression$isTag(exp)) return "Tag";
  if (Expression$isCons(exp)) return "List cons";
  if (Expression$isExtend(exp)) return "Record extend";
  if (Expression$isEmpty(exp)) return "Empty";
  if (Expression$isTail(exp)) return "List tail";
  if (Expression$isSelect(exp)) return "Field access";
  if (Expression$isCase(exp)) return "Match";
  if (Expression$isBinary(exp)) return "Binary";
  return "Expression";
}

// Display-only preview of token_commit's lexical shapes (create.gleam):
// digits -> Integer, quoted -> String, !name -> Builtin, identifier ->
// Variable, `todo` -> hole. Used solely for the red invalid preview.
function tokenLooksComplete(token) {
  if (token === "todo") return true;
  if (/^-?\d+$/.test(token)) return true;
  if (/^[A-Za-z_][A-Za-z0-9_]*$/.test(token)) return true;
  if (token.startsWith("!") && /^[A-Za-z_][A-Za-z0-9_]*$/.test(token.slice(1))) return true;
  if (token.length >= 2 && token.startsWith('"') && token.endsWith('"')) return true;
  return false;
}

function dispatch(key) {
  const step = apply(state, interpret(key));
  if (step.constructor.name === "Error") {
    lastNote = "REFUSED: " + (step[0].what ?? "(no reason)");
  } else {
    state = step[0];
    lastNote = "ok";
  }
  renderAll();
}

function goToShard(index) {
  // Clicking a shard moves the cursor through core motions, never by
  // constructing a Sel directly: the motion table stays the one vocabulary.
  for (let guard = 0; guard < 500; guard++) {
    const sel = state.sel;
    if (sel.anchor === index && sel.focus === index) break;
    dispatch(sel.focus < index ? Key$KeyArrowRight$const : Key$KeyArrowLeft$const);
    if (lastNote.startsWith("REFUSED")) break;
  }
}

function renderAll() {
  const doc = state.doc;
  const proj = project(doc);
  const canvas = $("#canvas");
  const status = $("#status");
  const panel = $("#panel");
  if (proj.constructor.name !== "Ok") {
    canvas.textContent = "projection refused: " + proj[0].what;
    status.textContent = "status: refused";
    return;
  }
  const text = Projected$Projected$text(proj[0]);
  const shards = listToArray(Projected$Projected$shards(proj[0]));
  // One checker run per render (T1B): expect_all_with_types gives both
  // the hole expectations (decorations + holes panel) and every node's
  // actual type (selection status) — index both, never re-run it.
  const expectations = expect_all_with_types(doc);
  const expectationByPath = new Map();
  const typeByPath = new Map();
  if (expectations.constructor.name === "Ok") {
    for (const [path, exp] of listToArray(expectations[0][0])) {
      expectationByPath.set(JSON.stringify(path), exp);
    }
    for (const [path, nodeType] of listToArray(expectations[0][1])) {
      typeByPath.set(JSON.stringify(path), nodeType);
    }
  }
  canvas.textContent = "";
  shards.forEach((shard, i) => {
    // Shard spans cover tokens only; emit the whitespace gap between the
    // previous shard's end and this shard's start, or the canvas glues
    // tokens together that the projected text separates.
    if (i > 0 && shard.span[0] > shards[i - 1].span[1]) {
      canvas.appendChild(document.createTextNode(text.slice(shards[i - 1].span[1], shard.span[0])));
    }
    const span = document.createElement("span");
    span.className = "shard";
    span.dataset.index = i;
    span.dataset.path = JSON.stringify(shard.path);
    // In-progress token (core §6b buffer): render it live on the cursor's
    // hole, so typing is visible before Enter commits it. Presentation
    // only — the core's token_commit remains the arbiter on commit; the
    // red preview class is a display hint, never a refusal.
    const isTokenHole = state.token !== "" && i === state.sel.focus && Expression$isVacant(docAt(shard.path)[0]);
    span.textContent = isTokenHole ? state.token : text.slice(shard.span[0], shard.span[1]);
    if (isTokenHole) {
      span.classList.add("token");
      if (!tokenLooksComplete(state.token)) span.classList.add("token-invalid");
    }
    if (i >= Math.min(state.sel.anchor, state.sel.focus) && i <= Math.max(state.sel.anchor, state.sel.focus)) span.classList.add("selected");
    const isHole = Expression$isVacant(docAt(shard.path)[0]);
    if (isHole) span.classList.add("hole");
    span.addEventListener("click", () => goToShard(i));
    canvas.appendChild(span);
    // Inline `? : T` decoration (T1A): a DOM sibling AFTER the hole shard,
    // outside its span — Projected.text, shard spans and Sel are untouched.
    // No click listener: clicking a decoration never moves the cursor.
    // The expectation is the hole's required type (Unknown stays honest).
    if (isHole && expectationByPath.has(JSON.stringify(shard.path))) {
      const deco = document.createElement("span");
      deco.className = "decoration";
      deco.textContent = "? : " + renderExpectation(expectationByPath.get(JSON.stringify(shard.path)));
      canvas.appendChild(deco);
    }
  });
  // Selection-kind status (T1A/T1B): EXP / <kind> : <type> for the focus
  // shard's node — the expected type for a hole, its actual (inferred)
  // type otherwise — plus the membrane verdict when the focus carries
  // one. Both come from the cached single checker run above.
  let selectionInfo = "";
  const focusShard = shards[state.sel.focus];
  if (focusShard) {
    const focusExp = docAt(focusShard.path)[0];
    selectionInfo = "EXP / " + kindName(focusExp);
    const focusKey = JSON.stringify(focusShard.path);
    if (Expression$isVacant(focusExp) && expectationByPath.has(focusKey)) {
      selectionInfo += " : " + renderExpectation(expectationByPath.get(focusKey));
    } else if (typeByPath.has(focusKey)) {
      selectionInfo += " : " + renderNodeType(typeByPath.get(focusKey));
    }
    const focusMembrane = listToArray(dictToList(state.membranes)).find(([path, _m]) => JSON.stringify(path) === JSON.stringify(focusShard.path));
    if (focusMembrane) selectionInfo += " | membrane: " + renderMembrane(focusMembrane[1]);
  }
  status.textContent = `status: ${countHoles(doc) === 0 ? "complete" : "editing"} | holes: ${countHoles(doc)} | sel ${state.sel.anchor}-${state.sel.focus} | membranes: ${countMembranes(state.membranes)}${state.token !== "" ? ` | token: ${JSON.stringify(state.token)}` : ""} | ${selectionInfo} | ${lastNote}`;
  try {
    panel.textContent = render(run(doc));
  } catch (e) {
    panel.textContent = "panel: " + String(e);
  }
  // Holes panel: one line per hole, expectation from the cached ONE
  // checker run above. A Lookup stops the map at an import — say so, never guess.
  const holesEl = $("#holes");
  if (expectations.constructor.name === "Ok") {
    const entries = listToArray(expectations[0][0]);
    holesEl.textContent = entries.length === 0
      ? "holes: none — the program is complete"
      : "holes:\n" + entries.map(([path, exp]) => `  [${listToArray(path).join(", ")}]: ${renderExpectation(exp)}`).join("\n");
  } else {
    holesEl.textContent = "holes: expectations unavailable (Lookup: " + JSON.stringify(expectations[0]) + ")";
  }
  // Membranes panel: the verdicts state.membranes already carries, rendered
  // by the core. Filling a hole (fill buttons) classifies through the core.
  const membranes = listToArray(dictToList(state.membranes));
  canvas.classList.toggle("has-membrane", membranes.length > 0);
  $("#membranes").textContent = membranes.length === 0
    ? "membranes: none"
    : "membranes:\n" + membranes.map(([path, m]) => `  [${listToArray(path).join(", ")}]: ${renderMembrane(m)}`).join("\n");
}

function docAt(path) {
  // Read-only walk for hole highlighting; editing never uses this.
  let node = state.doc;
  for (const step of path) {
    const kids = listToArray(irChildren(node));
    if (!kids[step]) return node;
    node = kids[step];
  }
  return node;
}

function bindButtons() {
  const motions = { left: Key$KeyArrowLeft$const, right: Key$KeyArrowRight$const, up: Key$KeyArrowUp$const, tab: Key$KeyTab$const, "shift-tab": Key$KeyShiftTab$const, expand: Key$KeyExpand$const, shrink: Key$KeyShrink$const, undo: Key$KeyUndo$const, redo: Key$KeyRedo$const, delete: Key$KeyDelete$const, hole: Key$KeyHole$const, empty: Key$KeyEmpty$const, nocases: Key$KeyNoCases$const, else: Key$KeyElse$const };
  document.querySelectorAll("[data-motion]").forEach((btn) => btn.addEventListener("click", () => dispatch(motions[btn.dataset.motion])));
  $("#insert-variable").addEventListener("click", () => dispatch(Key$KeyVariable($("#label").value)));
  $("#insert-integer").addEventListener("click", () => dispatch(Key$KeyInteger(parseInt($("#label").value, 10) || 0)));
  $("#insert-string").addEventListener("click", () => dispatch(Key$KeyString($("#label").value)));
  $("#fill-string").addEventListener("click", () => dispatch(Key$KeyFillWith(irString($("#label").value))));
  $("#fill-integer").addEventListener("click", () => dispatch(Key$KeyFillWith(irInteger(parseInt($("#label").value, 10) || 0))));
  $("#insert-member").addEventListener("click", () => dispatch(Key$KeyMember(MEMBER_KINDS[$("#member-kind").value], $("#label").value)));
  $("#wrap").addEventListener("click", () => dispatch(Key$KeyWrap(WRAP_KINDS[$("#wrap-kind").value], $("#label").value)));
  $("#new").addEventListener("click", () => { state = initial(); lastNote = "new document: empty root hole"; renderAll(); });
  // Persistence: storage.save/load_state only — the host moves text between
  // the document and localStorage / the textarea, nothing more. Ephemeral
  // state (history, membranes, token, backpack) is not persisted by design.
  const applyLoaded = (text) => {
    const loaded = storageLoadState(text);
    if (loaded.constructor.name === "Ok") { state = loaded[0]; lastNote = "loaded document"; }
    else lastNote = "REFUSED: load failed: " + JSON.stringify(loaded[0]);
    renderAll();
  };
  $("#save").addEventListener("click", () => { localStorage.setItem("grout-saved-doc", storageSave(state.doc)); lastNote = "saved document"; renderAll(); });
  $("#load").addEventListener("click", () => { const text = localStorage.getItem("grout-saved-doc"); if (!text) { lastNote = "REFUSED: nothing saved yet"; renderAll(); return; } applyLoaded(text); });
  $("#export").addEventListener("click", () => { $("#saved-text").value = storageSave(state.doc); lastNote = "exported document"; renderAll(); });
  $("#import").addEventListener("click", () => applyLoaded($("#saved-text").value));
  const corpus = $("#corpus");
  listToArray(programs).forEach(([name, source]) => {
    const opt = document.createElement("option");
    opt.value = name; opt.textContent = name; corpus.appendChild(opt);
  });
  $("#load-corpus").addEventListener("click", () => {
    const entry = listToArray(programs).find(([name]) => name === corpus.value);
    if (!entry) return;
    const parsed = parseSource(entry[1]);
    if (parsed.constructor.name !== "Ok") { lastNote = "REFUSED: corpus program does not parse"; renderAll(); return; }
    const maybe = to_ir(parsed[0]);
    if (maybe.constructor.name !== "Some") { lastNote = "REFUSED: corpus program does not convert to IR"; renderAll(); return; }
    state = State$State(clear_annotation(maybe[0]), Sel$Sel(0, 0), "", Option$None$const, membraneEmpty(), historyEmpty());
    lastNote = "loaded " + entry[0];
    renderAll();
  });
}

// Keyboard bindings (host input routing only): chords collect a label
// host-side, then dispatch an existing Key constructor. No document
// logic lives here — commands.apply decides. See USAGE-UI.md.
const WRAP_KEY_KINDS = { r: "record", l: "lambda", s: "list", t: "let", a: "apply_fun", g: "apply_arg", m: "match" };
const MEMBER_KEY_KINDS = { r: "record", l: "list", m: "match", a: "argument" };
let pending = null; // { family: "wrap"|"member"|"fill", kind: string|null, label: string }
function pendingPrompt() {
  return pending.family + (pending.kind ? " " + pending.kind : " (kind first)") + ": type label, Enter commits, Escape cancels";
}
function startPending(family) {
  pending = { family, kind: null, label: "" };
  lastNote = pendingPrompt(); renderAll();
}
function commitPending() {
  const p = pending; pending = null;
  if (p.family === "fill") {
    const parsed = parseSource(p.label);
    if (parsed.constructor.name !== "Ok") { lastNote = "REFUSED: fill text does not parse"; renderAll(); return; }
    const maybe = to_ir(parsed[0]);
    if (maybe.constructor.name !== "Some") { lastNote = "REFUSED: fill text does not convert to IR"; renderAll(); return; }
    dispatch(Key$KeyFillWith(maybe[0])); return;
  }
  if (!p.kind || p.label === "") { lastNote = "REFUSED: pending " + p.family + " needs a kind and a label"; renderAll(); return; }
  dispatch(p.family === "wrap" ? Key$KeyWrap(WRAP_KINDS[p.kind], p.label) : Key$KeyMember(MEMBER_KINDS[p.kind], p.label));
}

document.addEventListener("keydown", (event) => {
  if (event.target.matches("input, select, textarea")) return;
  const key = event.key;
  const chord = (event.ctrlKey || event.metaKey) && event.altKey;
  if (pending) {
    event.preventDefault();
    if (key === "Escape") { pending = null; lastNote = "pending gesture cancelled"; renderAll(); }
    else if (key === "Enter") commitPending();
    else if (key === "Backspace") { pending.label = pending.label.slice(0, -1); lastNote = pendingPrompt(); renderAll(); }
    else if (pending.kind === null && (pending.family === "wrap" || pending.family === "member")) {
      const kinds = pending.family === "wrap" ? WRAP_KEY_KINDS : MEMBER_KEY_KINDS;
      if (kinds[key]) { pending.kind = kinds[key]; lastNote = pendingPrompt(); renderAll(); }
      else { lastNote = "REFUSED: unknown " + pending.family + " kind key: " + key; renderAll(); }
    }
    else if (key.length === 1 && !event.ctrlKey && !event.metaKey && !event.altKey) { pending.label += key; lastNote = pendingPrompt(); renderAll(); }
    return;
  }
  if (chord) {
    event.preventDefault();
    const k = key.toLowerCase();
    if (k === "w") startPending("wrap");
    else if (k === "m") startPending("member");
    else if (k === "f") startPending("fill");
    else if (k === "e") dispatch(Key$KeyEmpty$const);
    else if (k === "h") dispatch(Key$KeyHole$const);
    else if (k === "n") dispatch(Key$KeyNoCases$const);
    else if (k === "o") dispatch(Key$KeyElse$const);
    else if (k === "d") dispatch(Key$KeyDelete$const);
    else if (key === ".") dispatch(Key$KeyExpand$const);
    else if (key === ",") dispatch(Key$KeyShrink$const);
    else lastNote = "REFUSED: unbound chord ctrl+alt+" + key;
    return;
  }
  if (key === "ArrowLeft") dispatch(Key$KeyArrowLeft$const);
  else if (key === "ArrowRight") dispatch(Key$KeyArrowRight$const);
  else if (key === "ArrowUp") dispatch(Key$KeyArrowUp$const);
  else if (key === "Tab") { event.preventDefault(); dispatch(event.shiftKey ? Key$KeyShiftTab$const : Key$KeyTab$const); }
  else if (key === "Enter") { event.preventDefault(); dispatch(Key$KeyEnter$const); }
  else if (key === "Escape") dispatch(Key$KeyEscape$const);
  else if (key === "Delete" || key === "Backspace") dispatch(Key$KeyDelete$const);
  else if ((event.ctrlKey || event.metaKey) && key.toLowerCase() === "z") { event.preventDefault(); dispatch(event.shiftKey ? Key$KeyRedo$const : Key$KeyUndo$const); }
  else if (key.length === 1 && !event.ctrlKey && !event.metaKey && !event.altKey) dispatch(Key$KeyChar(key));
});

bindButtons();
renderAll();
