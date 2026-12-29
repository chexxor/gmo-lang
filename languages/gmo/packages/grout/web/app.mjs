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

import { initial, apply, interpret, Command$MoveNext$const, Command$MovePrevious$const, Command$MoveUp$const, Command$MoveVisualDown$const, Command$EditNode$const, State$State } from "../build/dev/javascript/grout/grout/commands.mjs";
import { project, Projected$Projected$text, Projected$Projected$shards } from "../build/dev/javascript/grout/grout/projection.mjs";
import { run, render, stepper as makeStepper, step_forward as stepperForward, step_backward as stepperBackward, restart as stepperRestart, render_stepper as renderStepper, steps_at as stepperStepsAt } from "../build/dev/javascript/grout/grout/result.mjs";
import { programs } from "../build/dev/javascript/grout/grout/corpus_snapshot.mjs";
import { WrapKind$WrapLambda$const, WrapKind$WrapList$const, WrapKind$WrapRecord$const, WrapKind$WrapLet$const, WrapKind$WrapApplyFun$const, WrapKind$WrapApplyArg$const, WrapKind$WrapMatch$const, MemberKind$MemberRecord$const, MemberKind$MemberList$const, MemberKind$MemberMatch$const, MemberKind$MemberArgument$const } from "../build/dev/javascript/grout/grout/create.mjs";
import { Key$KeyTab$const, Key$KeyShiftTab$const, Key$KeyEnter$const, Key$KeyEscape$const, Key$KeyExpand$const, Key$KeyShrink$const, Key$KeyArrowLeft$const, Key$KeyArrowRight$const, Key$KeyArrowUp$const, Key$KeyArrowDown$const, Key$KeyShiftArrowLeft$const, Key$KeyShiftArrowRight$const, Key$KeyShiftArrowUp$const, Key$KeyShiftArrowDown$const, Key$KeyChar, Key$KeyWrap, Key$KeyMember, Key$KeyVariable, Key$KeyInteger, Key$KeyString, Key$KeyEmpty$const, Key$KeyNoCases$const, Key$KeyHole$const, Key$KeyElse$const, Key$KeyDelete$const, Key$KeyBackspace$const, Key$KeySetCaret, Key$KeySelectTo, Key$KeyUndo$const, Key$KeyRedo$const, Key$KeyFillWith, Key$KeyToggleProbe$const, Key$KeyBuiltin, Key$KeyTagged, Key$KeyFieldAccess, Key$KeyOverwrite, Key$KeySibling, Key$KeyAbstract, Key$KeySplit$const, Key$KeySpread$const, Key$KeyRemoveMember$const, Key$KeyPickUp$const, Key$KeyPutDown$const } from "../build/dev/javascript/grout/grout/commands.mjs";
import { Sel$Sel } from "../build/dev/javascript/grout/grout/cursor.mjs";
import { empty as historyEmpty } from "../build/dev/javascript/grout/grout/history.mjs";
import { empty as membraneEmpty } from "../build/dev/javascript/grout/grout/membrane.mjs";
import { empty as probeEmpty, Probe$Probe$mode, ProbeMode$ShowOne$const } from "../build/dev/javascript/grout/grout/probe.mjs";
import { Option$None$const, Option$Some } from "../build/dev/javascript/gleam_stdlib/gleam/option.mjs";
import { highlights_for, rows_of_range, highlights_of, highlights_of_each } from "../build/dev/javascript/grout/grout/highlight.mjs";
import { expect_all_with_types, render as renderExpectation, render_node_type as renderNodeType } from "../build/dev/javascript/grout/grout/expect.mjs";
import { render as renderMembrane } from "../build/dev/javascript/grout/grout/membrane.mjs";
import { suggest, Suggestion$Suggestion$name, Suggestion$Suggestion$body } from "../build/dev/javascript/grout/grout/suggest.mjs";
import { save as storageSave, load_state as storageLoadState } from "../build/dev/javascript/grout/grout/storage.mjs";
import { decode as decodeLesson, grade as gradeLesson, passes as gradePasses, render as renderGrade, Lesson$Lesson$prompt, Lesson$Lesson$code, Lesson$Lesson$hints, Lesson$Lesson$solution, Lesson$Lesson$id } from "../build/dev/javascript/grout/grout/exercise.mjs";
import { lessons as exerciseLessons } from "../build/dev/javascript/grout/grout/exercises_snapshot.mjs";
import { probe_all, render as renderProbe } from "../build/dev/javascript/grout/grout/probe.mjs";
import { to_list as dictToList } from "../build/dev/javascript/gleam_stdlib/gleam/dict.mjs";
// Side effect only: installs globalThis.measureFontMetrics, the
// single FontMetrics source (web/font_metrics.mjs, AI-7).
import "./font_metrics.mjs";
import { Empty } from "../build/dev/javascript/grout/gleam.mjs";
import { parse as parseSource, to_ir } from "../build/dev/javascript/eyg_parser/eyg/parser/cst.mjs";
import { clear_annotation, children as irChildren, Expression$isVacant, Expression$isApply, Expression$isLet, Expression$isLambda, Expression$isVariable, Expression$isInteger, Expression$isString, Expression$isBuiltin, Expression$isTag, Expression$isCons, Expression$isExtend, Expression$isEmpty, Expression$isTail, Expression$isSelect, Expression$isCase, Expression$isBinary, integer as irInteger, string as irString } from "../build/dev/javascript/eyg_ir/eyg/ir/tree.mjs";

const $ = (sel) => document.querySelector(sel);
let state = initial();
let lastNote = "started from the empty root hole";
// T3C host-side cycling state (presentation only): the suggestions for
// the current hole and the index Ctrl+Alt+; selected. Recomputed in
// renderAll from grout/suggest; Enter fills the selected one through
// the existing KeyFillWith — no new Key, no new command.
let currentSuggestions = [];
let suggestIndex = -1;
let suggestHoleKey = null;
// T2B host mode: "scratch" (the original shell) or "exercise". The host
// only loads lessons, counts revealed hints and renders `grade`'s
// verdict — all grading decisions live in grout/exercise.gleam.
let mode = "scratch";
let currentLesson = null;
let hintsRevealed = 0;
let lastGrade = null;
// Host presentation flag only: #probe-all renders the whole probe_all
// listing into #probes without attaching state probes; state probes
// (state.probes) always take precedence in the panel.
let probesPanelAll = false;
// Round 4, Milestone 3: the evaluation stepper is a view cursor over
// the materialized trace (plan §3a) — host state only, recomputed
// whenever the document changes; step/pause/resume move the cursor,
// never the document (D4: no editor decision here).
let stepperState = null;
let stepperDocKey = null;

// Chrome variations (host presentation only, D4): A collapsible panels,
// B grouped toolbar, C mode-scoped chrome, "all" legacy. Default is
// "g" (studio): canvas + attached result + slim status only — no
// h1/intro/switcher/toggle rows; everything else sits in the one
// drawer (#drawer) or behind the Ctrl+K palette. "docs" is G plus a
// feature/lesson launcher in the palette. "quiet" remains the
// A + B combined variation (five secondary panels collapsed and all
// button groups folded; status+result and palette always shown).
// applyChrome runs at the end of renderAll and only flips display /
// class / details state — it never resets the user-opened panel set
// except when the variation itself changes, and never touches the
// prompt/grade exercise rendering above it.
const SECONDARY_PANELS = ["holes", "membranes", "suggestions", "probes", "stepper"];
let variation = "g";
let lastVariation = null;
const openPanels = new Set();
let activePanelTab = null; // F only: exactly one secondary panel shown, none by default
function scopeVisible(scope) {
  if (scope === "exercise-only") return mode === "exercise";
  if (scope === "scratch-only") return mode === "scratch";
  if (scope === "text-only") return editMode === "text";
  if (scope === "node-only") return editMode === "node";
  return true;
}
// G/docs: the one drawer. Entering G moves every chrome-group and
// the panel toggles into #drawer (closed by default); leaving G
// moves them back to their original spots, in order. Host DOM only.
let chromeHome = null; // { after: Node, groups: Element[], toggles: Element|null }
function setGChrome(next) {
  const drawer = document.getElementById("drawer");
  const drawerBody = document.getElementById("drawer-body");
  if (!drawer || !drawerBody) return;
  if (next && !chromeHome) {
    chromeHome = { after: drawer, groups: [...document.querySelectorAll("details.chrome-group")], toggles: document.getElementById("panel-toggles") };
    chromeHome.groups.forEach((g) => { g.open = false; drawerBody.appendChild(g); });
    if (chromeHome.toggles) drawerBody.appendChild(chromeHome.toggles);
    drawer.open = false;
  } else if (!next && chromeHome) {
    let ref = chromeHome.after;
    if (chromeHome.toggles) { ref.insertAdjacentElement("afterend", chromeHome.toggles); ref = chromeHome.toggles; }
    chromeHome.groups.forEach((g) => { ref.insertAdjacentElement("afterend", g); ref = g; });
    chromeHome = null;
  }
}
function applyChrome() {
  if (variation !== lastVariation) {
    lastVariation = variation;
    setGChrome(variation === "g" || variation === "docs");
    if (["a", "quiet", "d", "e", "g", "docs"].includes(variation)) openPanels.clear();
    if (variation === "f") activePanelTab = null;
    // Groups are open only in A/C/all; quiet, B, D, E and F fold
    // them, so F is no louder than quiet by default (groups folded,
    // zero panels open) and only differs by tabbing the panels.
    // In G/docs the groups live in the drawer, whose own open state
    // governs them, so applyChrome leaves their `open` alone.
    document.querySelectorAll("details.chrome-group").forEach((d) => { if (variation !== "g" && variation !== "docs") d.open = ["a", "c", "all"].includes(variation); });
    // Quiet keeps the export/import field visible exactly as before
    // (it was a standalone textarea); folded variations fold it too,
    // still reachable via its summary.
    const textIo = document.getElementById("group-text-io");
    if (textIo) textIo.open = variation === "quiet" || ["a", "c", "all"].includes(variation);
  }
  document.body.dataset.variation = variation;
  document.body.classList.toggle("variation-a", variation === "a");
  document.body.classList.toggle("variation-b", variation === "b");
  document.body.classList.toggle("variation-c", variation === "c");
  document.body.classList.toggle("variation-d", variation === "d");
  document.body.classList.toggle("variation-e", variation === "e");
  document.body.classList.toggle("variation-f", variation === "f");
  document.body.classList.toggle("variation-g", variation === "g");
  document.body.classList.toggle("variation-docs", variation === "docs");
  const toggles = $("#panel-toggles");
  if (toggles) toggles.classList.toggle("chrome-hidden", ["b", "c", "all"].includes(variation));
  document.querySelectorAll("[data-panel-toggle]").forEach((btn) => {
    btn.setAttribute("aria-expanded", String(variation === "f" ? activePanelTab === btn.dataset.panelToggle : openPanels.has(btn.dataset.panelToggle)));
  });
  const drawerOpen = variation === "g" || variation === "docs" ? document.getElementById("drawer")?.open === true : false;
  for (const id of SECONDARY_PANELS) {
    const el = document.getElementById(id);
    if (!el) continue;
    if (variation === "g" || variation === "docs") { el.style.display = drawerOpen && openPanels.has(id) ? "" : "none"; }
    else if (variation === "f") { el.style.display = activePanelTab === id ? "" : "none"; }
    else if (["a", "quiet", "d", "e"].includes(variation)) { el.style.display = openPanels.has(id) ? "" : "none"; }
    else if (variation === "c") { el.classList.toggle("chrome-hidden", !scopeVisible(el.dataset.chromeScope)); }
    else { el.style.display = ""; el.classList.remove("chrome-hidden"); }
  }
  // C only: hide mode-irrelevant groups; A/B/all leave every group reachable.
  document.querySelectorAll("[data-chrome-scope]").forEach((el) => {
    if (SECONDARY_PANELS.includes(el.id)) return;
    el.classList.toggle("chrome-hidden", variation === "c" && !scopeVisible(el.dataset.chromeScope));
  });
}
function setVariation(next) { variation = next; renderAll(); }

// Round 4, Milestone 4: command palette (host-only). Every entry
// dispatches an existing Key const through dispatch()/commands.apply
// — the palette adds no Key, Command or core decision (D4). Label
// entries read the host's #label field, like the insert buttons.
const label = () => $("#label").value;
const PALETTE_COMMANDS = [
  ["next-hole", "Go to next hole", "Tab", () => Key$KeyTab$const],
  ["prev-hole", "Go to previous hole", "Shift+Tab", () => Key$KeyShiftTab$const],
  ["expand", "Expand selection (own node first)", "Ctrl+Alt+.", () => Key$KeyExpand$const],
  ["shrink", "Shrink selection", "Ctrl+Alt+,", () => Key$KeyShrink$const],
  ["move-left", "Caret left", "Left arrow", () => Key$KeyArrowLeft$const],
  ["move-right", "Caret right", "Right arrow", () => Key$KeyArrowRight$const],
  ["move-up", "Caret up", "Up arrow", () => Key$KeyArrowUp$const],
  ["caret-left", "Caret one grapheme left", "Shift+Left", () => Key$KeyShiftArrowLeft$const],
  ["caret-right", "Caret one grapheme right", "Shift+Right", () => Key$KeyShiftArrowRight$const],
  ["caret-up", "Visual row up (target column)", "Shift+Up", () => Key$KeyShiftArrowUp$const],
  ["caret-down", "Visual row down (target column)", "Shift+Down", () => Key$KeyShiftArrowDown$const],
  ["commit", "Commit token / suggestion", "Enter", () => Key$KeyEnter$const],
  ["abandon", "Abandon token (Escape)", "Escape", () => Key$KeyEscape$const],
  ["backspace", "Backspace (delete grapheme before caret)", "Backspace", () => Key$KeyBackspace$const],
  ["delete", "Delete (clear node to hole)", "Delete", () => Key$KeyDelete$const],
  ["undo", "Undo", "Ctrl+Z", () => Key$KeyUndo$const],
  ["redo", "Redo", "Ctrl+Shift+Z", () => Key$KeyRedo$const],
  ["insert-hole", "Insert hole", "Ctrl+Alt+H", () => Key$KeyHole$const],
  ["insert-empty", "Insert empty record", "Ctrl+Alt+E", () => Key$KeyEmpty$const],
  ["insert-nocases", "Insert empty match chain", "Ctrl+Alt+N", () => Key$KeyNoCases$const],
  ["insert-else", "Insert else branch", "Ctrl+Alt+O", () => Key$KeyElse$const],
  ["insert-spread", "Insert spread (list tail)", "Ctrl+Alt+.", () => Key$KeySpread$const],
  ["toggle-probe", "Toggle probe at cursor", "Ctrl+Alt+P", () => Key$KeyToggleProbe$const],
  ["split", "Split", "Ctrl+Alt+K", () => Key$KeySplit$const],
  ["remove-member", "Remove chain member", "Ctrl+Alt+-", () => Key$KeyRemoveMember$const],
  ["pick-up", "Pick up selection into backpack", "Ctrl+Alt+P", () => Key$KeyPickUp$const],
  ["put-down", "Put backpack down at cursor", "Ctrl+Alt+L", () => Key$KeyPutDown$const],
  ["insert-variable", "Insert variable", "label", () => Key$KeyVariable(label())],
  ["insert-integer", "Insert integer", "label", () => Key$KeyInteger(parseInt(label(), 10) || 0)],
  ["insert-string", "Insert string", "label", () => Key$KeyString(label())],
  ["insert-builtin", "Insert builtin", "label", () => Key$KeyBuiltin(label())],
  ["insert-tagged", "Insert tagged value", "label", () => Key$KeyTagged(label())],
  ["insert-field-access", "Insert field access", "label", () => Key$KeyFieldAccess(label())],
  ["insert-overwrite", "Insert record overwrite", "label", () => Key$KeyOverwrite(label())],
  ["insert-sibling", "Insert sibling hole", "label", () => Key$KeySibling(label())],
  ["abstract", "Extract let (abstract)", "label", () => Key$KeyAbstract(label())],
  ["insert-member", "Insert chain member", "label + member-kind", () => Key$KeyMember(MEMBER_KINDS[$("#member-kind").value], label())],
  ["wrap", "Wrap", "label + wrap-kind", () => Key$KeyWrap(WRAP_KINDS[$("#wrap-kind").value], label())],
  ["fill-with", "Fill hole with label text", "label (parsed)", () => {
    const parsed = parseSource(label());
    if (parsed.constructor.name !== "Ok") { lastNote = "REFUSED: fill text does not parse"; renderAll(); return null; }
    const maybe = to_ir(parsed[0]);
    if (maybe.constructor.name !== "Some") { lastNote = "REFUSED: fill text does not convert to IR"; renderAll(); return null; }
    return Key$KeyFillWith(maybe[0]);
  }],
  // Host-only palette entries (studio load/save research, demo/
  // studio-load-save-research.md): the host moves text over
  // storage.save/load_state; no Key/Command or core decision is
  // added. Registered in bindButtons via PALETTE_HOST_ACTIONS.
  ["open-file", "Open file…", "File System Access", null],
  ["save-file", "Save file…", "File System Access / download", null],
  ["load-url", "Load from URL…", "fetch text", null],
  ["new", "New document", "", null],
  ["save-local", "Save to browser storage", "", null],
  ["load-local", "Load from browser storage", "", null],
  ["drawer", "Toggle drawer", "G/docs only", null],
  // Docs-embed preset: feature/lesson launcher, docs variation only.
  // Loaders are registered in bindButtons like the other host actions.
  ["lesson-add-one", "Lesson: add one", "docs", null, "docs"],
  ["lesson-double", "Lesson: double", "docs", null, "docs"],
  ["lesson-greet", "Lesson: greet", "docs", null, "docs"],
  ["feature-canvas", "Feature: canvas (focus)", "docs", null, "docs"],
  ["feature-palette", "Feature: command palette", "docs", null, "docs"],
  ["feature-drawer", "Feature: drawer", "docs", null, "docs"],
];
// Host actions for palette entries with a null Key function, keyed by
// entry id; filled in bindButtons (where applyLoaded lives).
const PALETTE_HOST_ACTIONS = {};
// P2-2 drag selection host state (presentation only): the anchor shard
// of an in-progress drag and whether it moved; the selection itself
// moves only through KeySelectTo / commands.apply.
let dragAnchor = null;
let dragMoved = false;
let suppressNextClick = false;
document.addEventListener("mouseup", () => {
  // The trailing click fires synchronously after mouseup; clear the
  // suppression on a macrotask so it cannot leak into the next click.
  if (dragAnchor !== null && dragMoved) {
    suppressNextClick = true;
    setTimeout(() => { suppressNextClick = false; }, 0);
  }
  dragAnchor = null;
});

let paletteOpen = false;
let paletteActive = 0;
function paletteMatches() {
  const q = $("#palette-filter").value.trim().toLowerCase();
  return PALETTE_COMMANDS.filter((entry) => entry[4] !== "docs" || variation === "docs").filter(([, name]) => !q || name.toLowerCase().includes(q));
}
function renderPalette() {
  const panel = $("#palette"); if (!panel) return;
  document.body.classList.toggle("palette-open", paletteOpen);
  panel.style.display = paletteOpen ? "" : "none";
  if (!paletteOpen) return;
  panel.textContent = "";
  const matches = paletteMatches();
  if (paletteActive >= matches.length) paletteActive = Math.max(0, matches.length - 1);
  matches.forEach(([id, name, hint], i) => {
    const btn = document.createElement("button");
    btn.className = "palette-entry" + (i === paletteActive ? " palette-active" : "");
    btn.dataset.paletteId = id;
    btn.textContent = name + "  ·  " + hint;
    btn.addEventListener("click", () => runPalette(id));
    panel.appendChild(btn);
  });
  if (!matches.length) panel.textContent = "no commands match";
}
function openPalette() { paletteOpen = true; paletteActive = 0; renderPalette(); $("#palette-filter").focus(); $("#palette-filter").select(); }
function closePalette() { paletteOpen = false; renderPalette(); }
function runPalette(id) {
  const entry = PALETTE_COMMANDS.find(([e]) => e === id); if (!entry) return;
  closePalette();
  if (PALETTE_HOST_ACTIONS[id]) { PALETTE_HOST_ACTIONS[id](); return; }
  const key = entry[3]();
  if (key !== null && key !== undefined) dispatch(key);
}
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

// P2-2 smart-rounded display: true while the last motion was a
// Shift+Arrow caret motion. The overlay then rounds a single-shard
// selection's display to the whole shard (piece) boundary; the
// core's grapheme caret underneath is untouched.
// Edit modes (host-only routing; the Gleam core is mode-blind).
// text — Hazel-like: arrows move the grapheme caret, typing edits
// leaves in place, the `|` caret shows. node — arrows move between
// shards, typing is refused until Enter seeds an EditNode edit.
let editMode = "text";
function setEditMode(next) {
  editMode = next;
  document.body.classList.toggle("mode-node", next === "node");
  document.body.classList.toggle("mode-text", next === "text");
  lastNote = "edit mode: " + next;
  renderAll();
}
let smartRounded = false;

// Crash recovery (round-3 #13, host-only): every successful edit
// autosaves the document under its own draft key, so a reload or a
// crashed tab restores the last edited document instead of the empty
// root hole. Drafts use the same storage.save encoding as Save; the
// explicit "grout-saved-doc" is untouched, and ephemeral state
// (history, membranes, token) is not persisted, as with Save.
function autosaveDraft() {
  try { localStorage.setItem("grout-draft", storageSave(state.doc)); } catch { /* private mode: no draft, edits still work */ }
}
function restoreDraft() {
  try {
    const text = localStorage.getItem("grout-draft");
    if (!text) return;
    const loaded = storageLoadState(text);
    if (loaded.constructor.name === "Ok") { state = loaded[0]; lastNote = "restored unsaved draft from previous session"; }
  } catch { /* unreadable draft: start from the empty root hole */ }
}

function dispatch(key) {
  smartRounded = [Key$KeyShiftArrowLeft$const, Key$KeyShiftArrowRight$const, Key$KeyShiftArrowUp$const, Key$KeyShiftArrowDown$const].includes(key);
  const step = apply(state, interpret(key));
  if (step.constructor.name === "Error") {
    lastNote = "REFUSED: " + (step[0].what ?? "(no reason)");
  } else {
    state = step[0];
    lastNote = "ok";
    autosaveDraft();
  }
  renderAll();
}

// Apply a command directly (clicks, drags): plain Arrow keys now
// move the grapheme caret, so shard motions go through the
// MoveNext/MovePrevious commands, not the key bindings.
function dispatchCommand(cmd) {
  smartRounded = false;
  const step = apply(state, cmd);
  if (step.constructor.name === "Error") {
    lastNote = "REFUSED: " + (step[0].what ?? "(no reason)");
  } else {
    state = step[0];
    lastNote = "ok";
    autosaveDraft();
  }
  renderAll();
}

function goToShard(index) {
  // Clicking a shard moves the cursor through core motions, never by
  // constructing a Sel directly: the motion table stays the one vocabulary.
  // Apply the motions directly and render ONCE at the end — one
  // dispatchCommand per step re-rendered the whole canvas (project +
  // analysis) per shard, so a far click cost N renders.
  smartRounded = false;
  for (let guard = 0; guard < 500; guard++) {
    const sel = state.sel;
    if (sel.anchor === index && sel.focus === index) break;
    const step = apply(state, sel.focus < index ? Command$MoveNext$const : Command$MovePrevious$const);
    if (step.constructor.name === "Error") {
      lastNote = "REFUSED: " + (step[0].what ?? "(no reason)");
      break;
    }
    state = step[0];
    lastNote = "ok";
  }
  autosaveDraft();
  renderAll();
}

// P2-2 spike: Hazel-style SVG highlight overlay, driven by the pure
// grout/highlight pipeline (rows -> groups -> outline path). The
// DOM `.selected` class stays as the baseline; this layer is measured
// against it. Char metrics are measured from the rendered canvas, not
// assumed. Selection is char-clipped at the focus caret when the
// selection is a single shard (Hazel's clip_char_selection).
function renderHighlightOverlay(text, shards, gleamShards) {
  const canvas = $("#canvas");
  // Highlights live in an underlay layer behind the shard text
  // (z-index 0; .shard is z-index 1), so fills never occlude the
  // text they annotate. Rebuilt each render; shards are untouched.
  canvas.querySelectorAll(".highlight-underlay").forEach((el) => el.remove());
  const underlay = document.createElement("div");
  underlay.className = "highlight-underlay";
  canvas.insertBefore(underlay, canvas.firstChild);
  // One measured FontMetrics (web/font_metrics.mjs): column/row
  // units from Gleam convert through this, never through a second
  // probe or computed-style read.
  const {
    col_width: charW,
    row_height: rowH,
    pad_left: padL,
    pad_top: padT,
  } = globalThis.measureFontMetrics(canvas);
  const pathD = (cmds) => listToArray(cmds).map((c) => {
    switch (c.constructor.name) {
      case "Move": return `M ${c.x} ${c.y}`;
      case "Line": return `L ${c.x} ${c.y}`;
      case "H": return `H ${c.x}`;
      default: return "Z";
    }
  }).join(" ");
  const draw = (rows, className, each = false) => {
    // Underlines, not chevron outlines: one line per row at the
    // row's baseline (y 0.88 in row units), spanning the row's
    // columns exactly. Var-highlight is Hazel's dotted underline
    // under each other occurrence of the selected name; let-underline
    // is the same line, solid, under a whole `let` wrapper.
    if (className === "var-highlight" || className === "let-underline") {
      for (const r of listToArray(rows)) {
        const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
        svg.setAttribute("class", "highlight-overlay " + className);
        svg.setAttribute("viewBox", `0 0 ${r.right_col - r.left_col} 1`);
        svg.setAttribute("preserveAspectRatio", "none");
        svg.style.cssText = `position:absolute;left:${padL + r.left_col * charW}px;top:${padT + r.row * rowH}px;width:${(r.right_col - r.left_col) * charW}px;height:${rowH}px;pointer-events:none;z-index:1;`;
        const p = document.createElementNS("http://www.w3.org/2000/svg", "path");
        p.setAttribute("d", `M 0 0.88 H ${r.right_col - r.left_col}`);
        p.setAttribute("class", "hl-underline");
        // True-pixel stroke (not row-unit-scaled), as Hazel's:
        // 1px for the let-underline, 2px for the dashed var-highlight.
        p.setAttribute("vector-effect", "non-scaling-stroke");
        svg.appendChild(p);
        underlay.appendChild(svg);
      }
      return;
    }
    // `each`: one outline per row (var-highlight occurrences are
    // independent; consecutive rows must not fuse into one span).
    for (const g of listToArray(each ? highlights_of_each(rows, [className]) : highlights_of(rows, [className]))) {
      const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
      const classes = Array.isArray(g.classes) ? g.classes : listToArray(g.classes);
      svg.setAttribute("class", "highlight-overlay " + classes.join(" "));
      const w = (g.max_col - g.min_col) * charW;
      const h = (g.max_row - g.min_row + 1) * rowH;
      svg.setAttribute("viewBox", `0 0 ${g.max_col - g.min_col} ${g.max_row - g.min_row + 1}`);
      svg.setAttribute("preserveAspectRatio", "none");
      svg.style.cssText = `position:absolute;left:${padL + g.min_col * charW}px;top:${padT + g.min_row * rowH}px;width:${w}px;height:${h}px;pointer-events:none;z-index:1;`;
      const p = document.createElementNS("http://www.w3.org/2000/svg", "path");
      p.setAttribute("d", pathD(g.path));
      p.setAttribute("class", "hl-path");
      svg.appendChild(p);
      underlay.appendChild(svg);
    }
  };
  canvas.style.position = "relative";
  // One Gleam entry point builds all four highlight row sets and clips
  // the selection once (smart-rounded displays the whole focus shard;
  // a plain click clips at the measured grapheme caret).
  const all = highlights_for(
    text, gleamShards, state.sel, Option$Some(state.caret), smartRounded,
  );
  draw(all[0], "selected");
  draw(all[1], "indicated");
  draw(all[2], "var-highlight", true);
  // selected-expanded: the enclosing node's outline as a context ring
  // (empty when the selection already covers its node).
  draw(all[3], "selected-expanded");
  // Solid underline under the whole level when `let`/`=` is selected
  // (core `let_underline`); replaces the border outlines there.
  draw(all[4], "let-underline");
  // Error highlights: shards at a membrane hole get a dashed-stroke
  // outline (membranes are the document's type errors, V4). Warnings
  // share the styling family; holes themselves keep their hexagon.
  for (const [path, _m] of listToArray(dictToList(state.membranes))) {
    const pathKey = JSON.stringify(listToArray(path));
    shards.forEach((shard, i) => {
      if (JSON.stringify(listToArray(shard.path)) === pathKey) draw(rows_of_range(text, gleamShards, i, i), "error");
    });
  }
}

// The grapheme offset of a click inside a rendered shard span,
// measured from the layout: a Range ending at each grapheme boundary
// is measured, and the boundary whose midpoint is nearest the click
// wins. Falls back to a grapheme-proportional estimate only if Range
// measurement throws.
function measuredCaretOffset(span, clientX) {
  // The shard's text is split around the blinking caret span into
  // text-node segments, so map each grapheme boundary to the
  // (text node, UTF-16 offset) it falls in — never span.textContent,
  // and never assume the first text node holds the whole token
  // (at caret 0 it is empty).
  const segments = [...span.childNodes].filter((n) => n.nodeType === 3)
    .map((node) => ({ node, graphemes: Array.from(node.data) }));
  const graphemeCount = segments.reduce((sum, s) => sum + s.graphemes.length, 0);
  const boundaryAt = (k) => {
    let seen = 0;
    for (const seg of segments) {
      if (k <= seen + seg.graphemes.length) {
        const utf16 = seg.graphemes.slice(0, k - seen).reduce((a, g) => a + g.length, 0);
        return [seg.node, utf16];
      }
      seen += seg.graphemes.length;
    }
    const last = segments[segments.length - 1];
    return last ? [last.node, last.node.data.length] : [span, 0];
  };
  try {
    let best = 0;
    let bestDist = Infinity;
    for (let k = 0; k <= graphemeCount; k++) {
      const [startNode, startOff] = boundaryAt(0);
      const [endNode, endOff] = boundaryAt(k);
      const range = document.createRange();
      range.setStart(startNode, startOff);
      range.setEnd(endNode, endOff);
      const rect = range.getBoundingClientRect();
      const dist = Math.abs((rect.left + rect.right) / 2 - clientX);
      if (dist < bestDist) { bestDist = dist; best = k; }
    }
    return best;
  } catch (_e) {
    const rect = span.getBoundingClientRect();
    return Math.max(0, Math.min(graphemes.length, Math.round(((clientX - rect.left) / Math.max(1, rect.width)) * graphemes.length)));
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
  const syntaxClass = (shard, text) => {
    const role = shard.role.constructor.name;
    const token = text.slice(shard.span[0], shard.span[1]);
    switch (role) {
      case "KeywordLet":
      case "KeywordMatch":
      case "KeywordImport":
      // `=` is highlighted identically to the `let` keyword.
      case "Equals": return "syn-keyword";
      case "Binder": return "syn-pat";
      case "Key": return "syn-label";
      case "Bang": return "syn-drv";
      case "Leaf":
        if (token.startsWith('"')) return "syn-string";
        if (/^[A-Z]/.test(token)) return "syn-tag";
        return "syn-exp";
      default: return "syn-exp";
    }
  };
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
  // One traced run per render for probe cells/panel (opt-in path:
  // probe_all only runs here, never on the result panel's run).
  // Gleam lists are linked-list objects: JSON.stringify collapses them
  // to "{}", so keys are built from listToArray first.
  const probeKey = (path) => JSON.stringify(listToArray(path));
  const probesByPath = new Map();
  for (const [path, probe] of listToArray(dictToList(state.probes))) {
    probesByPath.set(probeKey(path), probe);
  }
  // probe_all executes the whole document (traced) and is quadratic
  // in the grouping folds — on large documents it hangs a render.
  // Only run it when its values are actually displayed: an attached
  // state probe, or the ShowAll panel. A plain click pays neither.
  const probeValuesByPath = new Map();
  if (probesByPath.size > 0 || probesPanelAll) {
    for (const [path, values] of listToArray(probe_all(doc))) {
      probeValuesByPath.set(probeKey(path), { path, values });
    }
  }
  // Delimiters sharing a path wash together when either is in
  // the selection (presentation only; the selection itself stays
  // on the single shard, as on Hazel): `let`/`=` (a level), a
  // record member's `Key`/`Colon`, and a record's `{`/`}`.
  // Per-type path sets: the record's braces and its first
  // member share a path, so path alone would wash across pairs.
  // Paths that really pair a `Key` with a `:` (a record member),
  // and paths carrying a `KeywordLet` (a let header, whose pattern
  // keys are binding names, not member pairs — pattern keys share
  // the header path with each other, so path alone would wash
  // them all together).
  const colonPaths = new Set();
  const letPaths = new Set();
  shards.forEach((shard) => {
    const k = JSON.stringify(shard.path);
    if (shard.role.constructor.name === "Colon") colonPaths.add(k);
    if (shard.role.constructor.name === "KeywordLet") letPaths.add(k);
  });
  const kwWashPaths = new Set();
  const labelWashPaths = new Set();
  // Bracket pairs keyed by path *and* bracket kind: a lambda's
  // `(x) -> { ... }` stamps both its parens and its braces at the
  // outermost lambda's path, so path alone would wash across pairs.
  const braceWashPaths = new Set();
  const bracketKind = (token) => ({ "(": "paren", ")": "paren", "{": "brace", "}": "brace", "[": "bracket", "]": "bracket" })[token] ?? "";
  shards.forEach((shard, i) => {
    if (i < Math.min(state.sel.anchor, state.sel.focus) || i > Math.max(state.sel.anchor, state.sel.focus)) return;
    switch (shard.role.constructor.name) {
      case "KeywordLet":
      case "Equals": kwWashPaths.add(JSON.stringify(shard.path)); break;
      case "Key":
      case "Colon": {
        const k = JSON.stringify(shard.path);
        if (colonPaths.has(k)) labelWashPaths.add(k);
        break;
      }
      case "Open":
      case "Close": {
        const kind = bracketKind(text.slice(shard.span[0], shard.span[1]));
        if (kind) braceWashPaths.add(JSON.stringify(shard.path) + ":" + kind);
        break;
      }
    }
  });
  shards.forEach((shard, i) => {
    // Shard spans cover tokens only; emit the whitespace gap between the
    // previous shard's end and this shard's start, or the canvas glues
    // tokens together that the projected text separates.
    if (i > 0 && shard.span[0] > shards[i - 1].span[1]) {
      canvas.appendChild(document.createTextNode(text.slice(shards[i - 1].span[1], shard.span[0])));
    }
    const span = document.createElement("span");
    span.className = "shard";
    // Syntax highlighting (presentation only): Hazel colors a token
    // by the sort its form belongs to (editor.css `.token.Exp/Pat/…`,
    // theme-generated.css `--token-*`). Grout has no sort per shard,
    // so the role is the proxy: binders are patterns (Pat, blue),
    // keys are labels (teal), keywords are bold Drv green, builtins are
    // Drv (green), and a Leaf is a string literal (amber), a tag
    // (Typ purple, by initial capital) or an expression atom (Exp
    // slate, the default ink). Delimiters/operators stay Exp.
    const syn = syntaxClass(shard, text);
    if (syn) span.classList.add(syn);
    span.dataset.index = i;
    span.dataset.path = JSON.stringify(shard.path);
    // In-progress token (core §6b buffer): render it live on the cursor's
    // hole, so typing is visible before Enter commits it. Presentation
    // only — the core's token_commit remains the arbiter on commit; the
    // red preview class is a display hint, never a refusal.
    const isTokenHole = state.token !== "" && i === state.sel.focus && Expression$isVacant(docAt(shard.path)[0]);
    const isRenameEdit = state.token !== "" && i === state.sel.focus && state.edit && state.edit.constructor.name === "Some";
    // The caret (blinking `|`) sits inside the focus shard at the
    // grapheme offset state.caret — where the next keystroke lands.
    // It is a sibling text-node split, presentation only: the core's
    // caret stays in grapheme units and measuredCaretOffset reads
    // the text node, never this span.
    const shardText = (isTokenHole || isRenameEdit) ? state.token : text.slice(shard.span[0], shard.span[1]);
    const caretHere = i === state.sel.focus;
    const caretGraphemes = (() => {
      try {
        return [...new Intl.Segmenter().segment(shardText)].map((s) => s.segment);
      } catch (_e) {
        return Array.from(shardText);
      }
    })();
    const caretAt = caretHere ? Math.max(0, Math.min(caretGraphemes.length, state.caret)) : 0;
    span.appendChild(document.createTextNode(caretGraphemes.slice(0, caretAt).join("")));
    if (caretHere) {
      // A zero-width bar (CSS border), not a `|` character, so the
      // shard's textContent stays exactly the token.
      const caretEl = document.createElement("span");
      caretEl.className = "shard-caret";
      span.appendChild(caretEl);
    }
    span.appendChild(document.createTextNode(caretGraphemes.slice(caretAt).join("")));
    if (isTokenHole || isRenameEdit) {
      span.classList.add("token");
      if (!tokenLooksComplete(state.token)) span.classList.add("token-invalid");
    }
    // DOM `.selected` wash only for multi-shard selections: a
    // single-shard click is already drawn by the `indicated` SVG
    // outline, and the wash on top of it read as two highlights.
    if (state.sel.anchor !== state.sel.focus && i >= Math.min(state.sel.anchor, state.sel.focus) && i <= Math.max(state.sel.anchor, state.sel.focus)) span.classList.add("selected");
    // Pair the sibling delimiter at the same path (the selected
    // The focused delimiter washes via its own pair-wash class below.
    const pathKey = JSON.stringify(shard.path);
    // A single binding-name click (Leaf/Binder, or a destructuring
    // pattern key) washes just its own span — right-edge shadow +
    // bottom border — instead of an indicated chevron box.
    if (state.sel.anchor === state.sel.focus && i === state.sel.focus && !Expression$isVacant(docAt(shard.path)[0])) {
      const roleName = shard.role.constructor.name;
      if (roleName === "Leaf" || roleName === "Binder" || (roleName === "Key" && letPaths.has(pathKey))) {
        span.classList.add("name-indicated");
      }
    }
    switch (shard.role.constructor.name) {
      case "KeywordLet":
      case "Equals": if (kwWashPaths.has(pathKey)) span.classList.add("kw-wash"); break;
      case "Key":
      case "Colon": if (labelWashPaths.has(pathKey)) span.classList.add("label-wash"); break;
      case "Open":
      case "Close": {
        const kind = bracketKind(text.slice(shard.span[0], shard.span[1]));
        if (kind && braceWashPaths.has(pathKey + ":" + kind)) span.classList.add("brace-wash");
        break;
      }
    }
    const isHole = Expression$isVacant(docAt(shard.path)[0]);
    if (isHole) span.classList.add("hole");
    // P2-2 drag selection: mousedown collapses to the anchor shard
    // (the existing goToShard motion vocabulary), mouseenter extends
    // the focus through KeySelectTo, and the trailing click is
    // suppressed after a real drag so it cannot reset the range.
    span.addEventListener("mousedown", () => {
      dragAnchor = i;
      dragMoved = false;
    });
    span.addEventListener("mouseenter", () => {
      if (dragAnchor !== null && dragAnchor !== i) {
        // Collapse to the anchor only on the first drag step, so a
        // plain click (no mouseenter on another shard) keeps its
        // click-handler path untouched.
        if (!dragMoved) goToShard(dragAnchor);
        dragMoved = true;
        dispatch(Key$KeySelectTo(i));
      }
    });
    span.addEventListener("click", (event) => {
      if (suppressNextClick) { suppressNextClick = false; return; }
      // P2-2 measured click caret: measure every grapheme boundary of
      // the rendered shard with a Range and pick the boundary whose
      // midpoint is nearest the click — exact in grapheme units, never
      // a byte-proportional estimate. Measured before any motion, so
      // the offset is taken from the shard actually clicked.
      const offset = measuredCaretOffset(span, event.clientX);
      goToShard(i);
      // P2-2 (operator, 2026-12-21): clicking indicates just that
      // shard, as on Hazel's site — `let`, binder or `=` alike. Growing
      // the selection stays the expand button's job (header-first,
      // then whole node).
      // Round 4, Milestone 1: a click carries an intra-shard offset, sent
      // through the core's SetCaret (presentation only — the core clamps).
      dispatch(Key$KeySetCaret(offset));
    });
    canvas.appendChild(span);
    // Inline `? : T` decoration (T1A): a DOM sibling AFTER the hole shard,
    // outside its span — Projected.text, shard spans and Sel are untouched.
    // No click listener: clicking a decoration never moves the cursor.
    // The expectation is the hole's required type (Unknown stays honest).
    // While a token is in progress on this hole the typed preview IS
    // the hole's content: suppress the `? : T` decoration, or the
    // preview reads as a still-hole (the token only becomes a node
    // on Enter, and the decoration must not hide that distinction).
    if (isHole && !isTokenHole && expectationByPath.has(JSON.stringify(shard.path))) {
      const deco = document.createElement("span");
      deco.className = "decoration";
      deco.textContent = "? : " + renderExpectation(expectationByPath.get(JSON.stringify(shard.path)));
      canvas.appendChild(deco);
    }
    // Probe cells (T4C): a right-aligned row beside the probed shard,
    // presentation only — values come from the cached probe_all above
    // and state.probes. ShowOne shows the first sample; double-click
    // cycles the probe through KeyToggleProbe (core decides).
    const activeProbe = probesByPath.get(probeKey(shard.path));
    if (activeProbe) {
      const entryForShard = probeValuesByPath.get(probeKey(shard.path));
      const values = entryForShard ? listToArray(entryForShard.values) : [];
      const shown = Probe$Probe$mode(activeProbe) === ProbeMode$ShowOne$const ? values.slice(0, 1) : values;
      const cells = document.createElement("span");
      cells.className = "probe-cells";
      if (shown.length === 0) {
        const empty = document.createElement("span");
        empty.className = "probe-cell probe-empty";
        empty.textContent = "no value";
        cells.appendChild(empty);
      }
      shown.forEach((value) => {
        const cell = document.createElement("span");
        cell.className = "probe-cell";
        cell.textContent = value;
        cell.addEventListener("dblclick", () => { goToShard(i); dispatch(Key$KeyToggleProbe$const); });
        cells.appendChild(cell);
      });
      canvas.appendChild(cells);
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
  status.textContent = `status: ${countHoles(doc) === 0 ? "complete" : "editing"} | holes: ${countHoles(doc)} | sel ${state.sel.anchor}-${state.sel.focus} | caret: ${state.caret} | membranes: ${countMembranes(state.membranes)} | mode: ${editMode} | probes: ${probesByPath.size}${state.token !== "" ? ` | token: ${JSON.stringify(state.token)} (Enter commits)` : ""}${state.edit && state.edit.constructor.name === "Some" ? " | renaming" : ""} | ${selectionInfo} | ${lastNote}`;
  // Focus readout (T4C): the selected node's type — expected for a
  // hole, inferred otherwise — and its probe value when the traced
  // run produced one. Always visible (G included); Ctrl+Alt+p
  // attaches a probe to this node, the readout shows its samples.
  const focusProbeEl = $("#focus-probe");
  if (focusProbeEl) {
    if (!focusShard) {
      focusProbeEl.textContent = "";
    } else {
      const focusPath = listToArray(focusShard.path).join(", ");
      const focusExp = docAt(focusShard.path)[0];
      const focusKey = JSON.stringify(focusShard.path);
      // A pattern key (`let {name, age} = …`) takes the destructuring
      // head's path, whose type is the whole record and whose trace
      // step never lands there. Resolve it to the field-extraction
      // binding (`Apply(Select(name), Variable("$"))`) so the readout
      // shows the field's own type and value — the mirror of
      // ToggleProbe's pattern resolution in commands.gleam.
      let lookupPath = focusShard.path;
      if (focusShard.role.constructor.name === "Key" && Expression$isLet(focusExp) && focusExp.label === "$") {
        const field = focusShard.role[0];
        let bodyPath = listToArray(focusShard.path).concat([1]);
        for (;;) {
          const bindingNode = docAt(bodyPath);
          if (!bindingNode || !Expression$isLet(bindingNode[0])) break;
          const exp = bindingNode[0];
          const defNode = exp.definition;
          const isFieldExtraction = defNode && Expression$isApply(defNode[0])
            && Expression$isSelect(defNode[0].func[0]) && defNode[0].func[0].label === field
            && Expression$isVariable(defNode[0].argument[0]) && defNode[0].argument[0].label === "$"
            && exp.label === field;
          if (isFieldExtraction) { lookupPath = bodyPath.concat([0]); break; }
          bodyPath = bodyPath.concat([1]);
        }
      }
      const lookupKey = JSON.stringify(listToArray(lookupPath));
      const focusEntry = probeValuesByPath.get(probeKey(lookupPath));
      const focusValues = focusEntry ? listToArray(focusEntry.values) : [];
      const focusType = Expression$isVacant(focusExp) && expectationByPath.has(focusKey)
        ? renderExpectation(expectationByPath.get(focusKey))
        : typeByPath.has(lookupKey) ? renderNodeType(typeByPath.get(lookupKey))
        : typeByPath.has(focusKey) ? renderNodeType(typeByPath.get(focusKey)) : "Unknown";
      focusProbeEl.textContent = `▸ [${focusPath}] ${kindName(focusExp)} : ${focusType} — value: ${focusValues.length ? focusValues.join(", ") : "no value (run broke or node not evaluated)"}`;
    }
  }
  try {
    panel.textContent = render(run(doc));
  } catch (e) {
    panel.textContent = "panel: " + String(e);
  }
  // Round 4, Milestone 3: stepper panel over the materialized trace.
  const docKey = storageSave(doc);
  if (stepperState === null || docKey !== stepperDocKey) {
    stepperState = makeStepper(doc);
    stepperDocKey = docKey;
  }
  let stepperText = renderStepper(stepperState);
  const filterInput = $("#stepper-path");
  if (filterInput && filterInput.value.trim() !== "") {
    const path = filterInput.value.trim().split(".").map((part) => parseInt(part, 10));
    const matches = stepperStepsAt(stepperState, path);
    stepperText += "\nfilter at " + filterInput.value.trim() + ": " + (matches.length ? matches.map((entry) => "#" + entry.ordinal + ": " + entry.value).join(" | ") : "(no evaluations)");
  }
  const stepperEl = $("#stepper");
  if (stepperEl) stepperEl.textContent = stepperText;
  // Exercise mode (T2B): prompt above the canvas, grade verdict below
  // the result panel. Scratch mode hides both.
  const promptEl = $("#prompt");
  const gradeEl = $("#grade");
  if (mode === "exercise" && currentLesson) {
    promptEl.style.display = "";
    promptEl.textContent = "exercise " + Lesson$Lesson$id(currentLesson) + ": " + Lesson$Lesson$prompt(currentLesson);
    gradeEl.style.display = "";
    gradeEl.textContent = lastGrade ? renderGrade(lastGrade) : "grade: not graded yet — fill the holes, then press grade";
  } else {
    promptEl.style.display = "none";
    gradeEl.style.display = "none";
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
  renderHighlightOverlay(text, shards, Projected$Projected$shards(proj[0]));
  canvas.classList.toggle("has-membrane", membranes.length > 0);
  $("#membranes").textContent = membranes.length === 0
    ? "membranes: none"
    : "membranes:\n" + membranes.map(([path, m]) => `  [${listToArray(path).join(", ")}]: ${renderMembrane(m)}`).join("\n");
  // Probes (T4C): state probes first (state.probes, values from the
  // cached probe_all); the ShowAll fallback panel only when no state
  // probes are attached. Decisions live in grout/probe.gleam.
  const probesEl = $("#probes");
  if (probesByPath.size > 0) {
    probesEl.textContent = [...probesByPath.keys()]
      .map((key) => {
        const entry = probeValuesByPath.get(key);
        return renderProbe(entry ? entry.path : new Empty(), entry ? entry.values : new Empty());
      })
      .join("\n");
  } else if (probesPanelAll) {
    const all = [...probeValuesByPath.values()];
    probesEl.textContent = all.length === 0
      ? "probes: none (run broke or no values)"
      : all.map((entry) => renderProbe(entry.path, entry.values)).join("\n");
  } else {
    probesEl.textContent = "probes: none — Ctrl+Alt+p toggles a probe at the cursor";
  }
  // Suggestions (T3C): for the focus hole, or the membrane's hole when
  // the focus is elsewhere. `suggest` keeps only bodies the core's
  // membrane.classify verdicts Fits; buttons dispatch KeyFillWith.
  const suggestionTarget = focusShard && Expression$isVacant(docAt(focusShard.path)[0])
    ? focusShard.path
    : (membranes.length > 0 ? membranes[0][0] : null);
  const suggestionKey = suggestionTarget ? JSON.stringify(suggestionTarget) : null;
  if (suggestionKey !== suggestHoleKey) { suggestHoleKey = suggestionKey; suggestIndex = -1; }
  let suggestionList = [];
  if (suggestionTarget) suggestionList = listToArray(suggest(doc, suggestionTarget));
  currentSuggestions = suggestionList;
  if (suggestIndex >= suggestionList.length) suggestIndex = -1;
  const suggestionsEl = $("#suggestions");
  suggestionsEl.textContent = "";
  if (suggestionList.length === 0) {
    suggestionsEl.textContent = "suggestions: none for this hole";
  } else {
    suggestionsEl.appendChild(document.createTextNode("suggestions (Ctrl+Alt+; cycles, Enter fills): "));
    suggestionList.forEach((s, i) => {
      const btn = document.createElement("button");
      btn.className = "suggestion" + (i === suggestIndex ? " suggestion-selected" : "");
      btn.textContent = Suggestion$Suggestion$name(s);
      btn.addEventListener("click", () => { suggestIndex = -1; dispatch(Key$KeyFillWith(Suggestion$Suggestion$body(s))); });
      suggestionsEl.appendChild(btn);
    });
  }
  applyChrome();
}

function shardsAtFocus() {
  const proj = project(state.doc);
  if (proj.constructor.name !== "Ok") return null;
  return listToArray(Projected$Projected$shards(proj[0]))[state.sel.focus] ?? null;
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

// Load an exercise lesson by id through the same parseSource + to_ir
// path as the corpus; shared by the lessons group button and the
// docs preset's palette launcher (host-only, no core decision).
function loadLessonById(id) {
  const entry = listToArray(exerciseLessons).find(([lessonId]) => lessonId === id);
  if (!entry) { lastNote = "REFUSED: unknown lesson " + id; renderAll(); return; }
  const decoded = decodeLesson(entry[0], entry[1]);
  if (decoded.constructor.name !== "Ok") { lastNote = "REFUSED: lesson does not decode: " + JSON.stringify(decoded[0]); renderAll(); return; }
  const parsed = parseSource(Lesson$Lesson$code(decoded[0]));
  if (parsed.constructor.name !== "Ok") { lastNote = "REFUSED: lesson starter does not parse"; renderAll(); return; }
  const maybe = to_ir(parsed[0]);
  if (maybe.constructor.name !== "Some") { lastNote = "REFUSED: lesson starter does not convert to IR"; renderAll(); return; }
  mode = "exercise"; currentLesson = decoded[0]; hintsRevealed = 0; lastGrade = null;
  state = State$State(clear_annotation(maybe[0]), Sel$Sel(0, 0), "", Option$None$const, membraneEmpty(), historyEmpty(), probeEmpty(), 0, Option$None$const);
  lastNote = "loaded exercise " + entry[0];
  renderAll();
}
function bindButtons() {
  // Chrome variations: switcher + A panel toggles (host-only).
  $("#chrome-variation").addEventListener("change", (e) => setVariation(e.target.value));
  document.querySelectorAll("[data-panel-toggle]").forEach((btn) => btn.addEventListener("click", () => {
    const id = btn.dataset.panelToggle;
    if (variation === "f") activePanelTab = activePanelTab === id ? null : id; // F: one tab at a time, re-click closes it
    else openPanels.has(id) ? openPanels.delete(id) : openPanels.add(id);
    renderAll();
  }));
  // Milestone 4 palette: open, filter, arrows + Enter in the filter.
  $("#palette-open").addEventListener("click", openPalette);
  $("#palette-close").addEventListener("click", closePalette);
  const filter = $("#palette-filter");
  filter.addEventListener("input", () => { paletteActive = 0; renderPalette(); });
  filter.addEventListener("keydown", (event) => {
    if (event.key === "Escape") { event.preventDefault(); closePalette(); }
    else if (event.key === "ArrowDown") { event.preventDefault(); paletteActive = Math.min(paletteActive + 1, paletteMatches().length - 1); renderPalette(); }
    else if (event.key === "ArrowUp") { event.preventDefault(); paletteActive = Math.max(paletteActive - 1, 0); renderPalette(); }
    else if (event.key === "Enter") { event.preventDefault(); const m = paletteMatches(); if (m[paletteActive]) runPalette(m[paletteActive][0]); }
  });
  const motions = { tab: Key$KeyTab$const, "shift-tab": Key$KeyShiftTab$const, expand: Key$KeyExpand$const, shrink: Key$KeyShrink$const, undo: Key$KeyUndo$const, redo: Key$KeyRedo$const, delete: Key$KeyDelete$const, hole: Key$KeyHole$const, empty: Key$KeyEmpty$const, nocases: Key$KeyNoCases$const, else: Key$KeyElse$const };
  // The arrow buttons are shard motions (the Ctrl+Alt+arrows chord);
  // plain Arrow keys move the caret, so buttons must not reuse them.
  const shardMotions = { left: Command$MovePrevious$const, right: Command$MoveNext$const, up: Command$MoveUp$const };
  document.querySelectorAll("[data-motion]").forEach((btn) => btn.addEventListener("click", () => shardMotions[btn.dataset.motion] ? dispatchCommand(shardMotions[btn.dataset.motion]) : dispatch(motions[btn.dataset.motion])));
  $("#insert-variable").addEventListener("click", () => dispatch(Key$KeyVariable($("#label").value)));
  $("#insert-integer").addEventListener("click", () => dispatch(Key$KeyInteger(parseInt($("#label").value, 10) || 0)));
  $("#insert-string").addEventListener("click", () => dispatch(Key$KeyString($("#label").value)));
  $("#fill-string").addEventListener("click", () => dispatch(Key$KeyFillWith(irString($("#label").value))));
  $("#fill-integer").addEventListener("click", () => dispatch(Key$KeyFillWith(irInteger(parseInt($("#label").value, 10) || 0))));
  $("#insert-member").addEventListener("click", () => dispatch(Key$KeyMember(MEMBER_KINDS[$("#member-kind").value], $("#label").value)));
  $("#wrap").addEventListener("click", () => dispatch(Key$KeyWrap(WRAP_KINDS[$("#wrap-kind").value], $("#label").value)));
  $("#new").addEventListener("click", () => { try { localStorage.removeItem("grout-draft"); } catch { /* no draft to clear */ } state = initial(); lastNote = "new document: empty root hole"; renderAll(); });
  // Round 4, Milestone 3: stepper view cursor over the materialized
  // trace — host state only, never a document decision.
  $("#step-forward").addEventListener("click", () => { stepperState = stepperForward(stepperState); renderAll(); });
  $("#step-backward").addEventListener("click", () => { stepperState = stepperBackward(stepperState); renderAll(); });
  $("#step-restart").addEventListener("click", () => { stepperState = stepperRestart(stepperState); renderAll(); });
  $("#stepper-path").addEventListener("input", () => renderAll());
  // Exercise mode (T2B): load a lesson through the same parseSource +
  // to_ir path as the corpus; hints are revealed one at a time and
  // counted; grade calls the core and renders its verdict (plus the
  // solution only once the grade passes).
  const lessonSelect = $("#lesson");
  listToArray(exerciseLessons).forEach(([id, _text]) => {
    const opt = document.createElement("option");
    opt.value = id; opt.textContent = id; lessonSelect.appendChild(opt);
  });
  $("#load-lesson").addEventListener("click", () => loadLessonById(lessonSelect.value));
  $("#hint").addEventListener("click", () => {
    if (mode !== "exercise" || !currentLesson) { lastNote = "REFUSED: no exercise loaded"; renderAll(); return; }
    const hints = listToArray(Lesson$Lesson$hints(currentLesson));
    if (hintsRevealed >= hints.length) { lastNote = "no more hints"; renderAll(); return; }
    hintsRevealed += 1;
    lastNote = "hint " + hintsRevealed + "/" + hints.length + ": " + hints[hintsRevealed - 1];
    renderAll();
  });
  $("#grade-btn").addEventListener("click", () => {
    if (mode !== "exercise" || !currentLesson) { lastNote = "REFUSED: no exercise loaded"; renderAll(); return; }
    lastGrade = gradeLesson(currentLesson, state.doc, countMembranes(state.membranes), hintsRevealed);
    lastNote = gradePasses(lastGrade) ? "exercise passed" : "exercise not passed yet";
    if (gradePasses(lastGrade)) {
      const solution = Lesson$Lesson$solution(currentLesson);
      if (solution.constructor.name === "Some") lastNote += " — solution: " + solution[0];
    }
    renderAll();
  });
  // Probes (T4C): the buttons dispatch KeyToggleProbe (the focus
  // shard's probe); #probe-all is presentation-only, listing the
  // cached probe_all. No evaluation logic in the host.
  $("#probe-one").addEventListener("click", () => {
    const shard = shardsAtFocus();
    if (!shard) { lastNote = "REFUSED: no focus shard to probe"; renderAll(); return; }
    probesPanelAll = false;
    dispatch(Key$KeyToggleProbe$const);
  });
  $("#probe-all").addEventListener("click", () => {
    probesPanelAll = true;
    lastNote = "probes shown for every node";
    renderAll();
  });
  $("#mode-text").addEventListener("click", () => setEditMode("text"));
  $("#mode-node").addEventListener("click", () => setEditMode("node"));
  $("#mode-scratch").addEventListener("click", () => { mode = "scratch"; currentLesson = null; lastGrade = null; lastNote = "scratch mode"; renderAll(); });
  $("#mode-exercise").addEventListener("click", () => { mode = "exercise"; lastNote = currentLesson ? "exercise mode" : "exercise mode — load a lesson"; renderAll(); });
  // Persistence: storage.save/load_state only — the host moves text between
  // the document and localStorage / the textarea, nothing more. Ephemeral
  // state (history, membranes, token, backpack) is not persisted by design.
  const applyLoaded = (text) => {
    const loaded = storageLoadState(text);
    if (loaded.constructor.name === "Ok") { state = loaded[0]; lastNote = "loaded document"; autosaveDraft(); }
    else lastNote = "REFUSED: load failed: " + JSON.stringify(loaded[0]);
    renderAll();
  };
  $("#save").addEventListener("click", () => { localStorage.setItem("grout-saved-doc", storageSave(state.doc)); lastNote = "saved document"; renderAll(); });
  $("#load").addEventListener("click", () => { const text = localStorage.getItem("grout-saved-doc"); if (!text) { lastNote = "REFUSED: nothing saved yet"; renderAll(); return; } applyLoaded(text); });
  $("#export").addEventListener("click", () => { $("#saved-text").value = storageSave(state.doc); lastNote = "exported document"; renderAll(); });
  $("#import").addEventListener("click", () => applyLoaded($("#saved-text").value));
  // Studio load/save (research: demo/studio-load-save-research.md):
  // host transports over storage.save/load_state only. File System
  // Access where the browser ships it (Chromium); otherwise a
  // download on save and the paste/URL paths on load. No credentials
  // anywhere here — GitHub/WebDAV writes stay deferred.
  let fileHandle = null;
  const downloadText = (text) => {
    const a = document.createElement("a");
    a.href = URL.createObjectURL(new Blob([text], { type: "text/plain" }));
    a.download = "grout.eyg.json"; a.click(); URL.revokeObjectURL(a.href);
  };
  PALETTE_HOST_ACTIONS["open-file"] = async () => {
    if (typeof window.showOpenFilePicker !== "function") { lastNote = "REFUSED: File System Access not in this browser — paste or load from a URL instead"; renderAll(); return; }
    try {
      const [handle] = await window.showOpenFilePicker({ types: [{ description: "grout document", accept: { "text/plain": [".eyg.json", ".json", ".eyg"] } }] });
      fileHandle = handle;
      applyLoaded(await (await handle.getFile()).text());
    } catch { /* picker cancelled: no change, no refusal */ }
  };
  PALETTE_HOST_ACTIONS["save-file"] = async () => {
    const text = storageSave(state.doc);
    if (fileHandle && typeof fileHandle.createWritable === "function") {
      try { const w = await fileHandle.createWritable(); await w.write(text); await w.close(); lastNote = "saved to file"; renderAll(); return; } catch { /* fall through to Save As */ }
    }
    if (typeof window.showSaveFilePicker !== "function") { downloadText(text); lastNote = "downloaded grout.eyg.json (File System Access not in this browser)"; renderAll(); return; }
    try {
      fileHandle = await window.showSaveFilePicker({ suggestedName: "grout.eyg.json" });
      const w = await fileHandle.createWritable(); await w.write(text); await w.close(); lastNote = "saved to file"; renderAll();
    } catch { /* picker cancelled */ }
  };
  PALETTE_HOST_ACTIONS["load-url"] = async () => {
    const url = window.prompt("Load document from URL (raw text):", "");
    if (!url) return;
    try { const response = await fetch(url); if (!response.ok) { lastNote = "REFUSED: fetch failed: " + response.status; renderAll(); return; } applyLoaded(await response.text()); }
    catch { lastNote = "REFUSED: fetch failed (network or CORS)"; renderAll(); }
  };
  PALETTE_HOST_ACTIONS["new"] = () => { try { localStorage.removeItem("grout-draft"); } catch { /* no draft to clear */ } state = initial(); lastNote = "new document: empty root hole"; renderAll(); };
  PALETTE_HOST_ACTIONS["save-local"] = () => { localStorage.setItem("grout-saved-doc", storageSave(state.doc)); lastNote = "saved document"; renderAll(); };
  PALETTE_HOST_ACTIONS["load-local"] = () => { const text = localStorage.getItem("grout-saved-doc"); if (!text) { lastNote = "REFUSED: nothing saved yet"; renderAll(); return; } applyLoaded(text); };
  PALETTE_HOST_ACTIONS["drawer"] = () => { const d = document.getElementById("drawer"); if (d) { d.open = !d.open; renderAll(); } };
  PALETTE_HOST_ACTIONS["lesson-add-one"] = () => loadLessonById("add-one");
  PALETTE_HOST_ACTIONS["lesson-double"] = () => loadLessonById("double");
  PALETTE_HOST_ACTIONS["lesson-greet"] = () => loadLessonById("greet");
  PALETTE_HOST_ACTIONS["feature-canvas"] = () => { document.getElementById("canvas")?.focus(); lastNote = "canvas"; renderAll(); };
  PALETTE_HOST_ACTIONS["feature-palette"] = () => openPalette();
  PALETTE_HOST_ACTIONS["feature-drawer"] = () => PALETTE_HOST_ACTIONS["drawer"]();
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
    state = State$State(clear_annotation(maybe[0]), Sel$Sel(0, 0), "", Option$None$const, membraneEmpty(), historyEmpty(), probeEmpty(), 0, Option$None$const);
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
  if ((event.ctrlKey || event.metaKey) && !event.altKey && key.toLowerCase() === "k") { event.preventDefault(); paletteOpen ? closePalette() : openPalette(); return; }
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
    else if (k === "p") dispatch(Key$KeyToggleProbe$const);
    else if (key === ";") {
      // T3C: cycle the current hole's suggestions (host-side index over
      // the core's list); Enter fills the selected one.
      if (currentSuggestions.length === 0) lastNote = "no suggestions for this hole";
      else {
        suggestIndex = (suggestIndex + 1) % currentSuggestions.length;
        lastNote = `suggestion ${suggestIndex + 1}/${currentSuggestions.length}: ${Suggestion$Suggestion$name(currentSuggestions[suggestIndex])} (Enter fills)`;
      }
      renderAll();
    }
    else if (key === "ArrowLeft") dispatchCommand(Command$MovePrevious$const);
    else if (key === "ArrowRight") dispatchCommand(Command$MoveNext$const);
    else if (key === "ArrowUp") dispatchCommand(Command$MoveUp$const);
    else if (key === "ArrowDown") dispatchCommand(Command$MoveVisualDown$const);
    else if (key === ".") dispatch(Key$KeyExpand$const);
    else if (key === ",") dispatch(Key$KeyShrink$const);
    else lastNote = "REFUSED: unbound chord ctrl+alt+" + key;
    return;
  }
  if (key === "F2") { event.preventDefault(); setEditMode(editMode === "text" ? "node" : "text"); return; }
  if (editMode === "node" && state.token === "" && state.edit.constructor.name === "None") {
    // Node mode with no edit in progress: arrows move between
    // shards; Enter seeds an edit of the leaf at the cursor.
    if (key === "ArrowLeft") { dispatchCommand(Command$MovePrevious$const); return; }
    else if (key === "ArrowRight") { dispatchCommand(Command$MoveNext$const); return; }
    else if (key === "ArrowUp") { dispatchCommand(Command$MoveUp$const); return; }
    else if (key === "ArrowDown") { dispatchCommand(Command$MoveVisualDown$const); return; }
    else if (key === "Enter") { event.preventDefault(); dispatchCommand(Command$EditNode$const); return; }
    else if (key.length === 1 && !event.ctrlKey && !event.metaKey && !event.altKey) {
      lastNote = "REFUSED: node mode — press Enter to edit this node, or F2 for text mode"; renderAll(); return;
    }
  }
  if (key === "ArrowLeft") dispatch(event.shiftKey ? Key$KeyShiftArrowLeft$const : Key$KeyArrowLeft$const);
  else if (key === "ArrowRight") dispatch(event.shiftKey ? Key$KeyShiftArrowRight$const : Key$KeyArrowRight$const);
  else if (key === "ArrowUp") dispatch(event.shiftKey ? Key$KeyShiftArrowUp$const : Key$KeyArrowUp$const);
  else if (key === "ArrowDown") dispatch(event.shiftKey ? Key$KeyShiftArrowDown$const : Key$KeyArrowDown$const);
  else if (key === "Tab") { event.preventDefault(); dispatch(event.shiftKey ? Key$KeyShiftTab$const : Key$KeyTab$const); }
  else if (key === "Enter") {
    event.preventDefault();
    // T3C: after Ctrl+Alt+; selected a suggestion, Enter fills it
    // through KeyFillWith (membrane-cleared when it fits); otherwise
    // Enter is the token commit as before.
    if (suggestIndex >= 0 && currentSuggestions[suggestIndex] && state.token === "") {
      const body = Suggestion$Suggestion$body(currentSuggestions[suggestIndex]);
      suggestIndex = -1;
      dispatch(Key$KeyFillWith(body));
    } else dispatch(Key$KeyEnter$const);
  }
  else if (key === "Escape") dispatch(Key$KeyEscape$const);
  else if (key === "Delete") dispatch(Key$KeyDelete$const);
  else if (key === "Backspace") dispatch(Key$KeyBackspace$const);
  else if ((event.ctrlKey || event.metaKey) && key.toLowerCase() === "z") { event.preventDefault(); dispatch(event.shiftKey ? Key$KeyRedo$const : Key$KeyUndo$const); }
  else if (key.length === 1 && !event.ctrlKey && !event.metaKey && !event.altKey) dispatch(Key$KeyChar(key));
});

bindButtons();
restoreDraft();
renderAll();
