// The W3.7 HUD renderers over one transform table (weave M3,
// docs/plan/structured-editors/weave.md).
//
// The server answers "what can I do here" with ONE table
// (eyg/applicable: {id, title, keybinding, enabled, reason} per command).
// Three renderers consume it - code actions (the lightbulb), the keybindings
// (package.json) and the inlay affordance strip (the top few enabled
// actions) - and a command that appears in only one renderer is the bug the
// plan names: undiscoverable, or unaccelerated.
//
// The functions here are the renderers' pure halves: the mapping the code
// action provider applies, the strip the inlay provider shows, and the
// mirror check that proves the keybinding renderer and the table agree in
// BOTH directions. The headless test runs all three against the real
// package.json; the VS Code consumption itself (lightbulb, hint rendering)
// is the recorded headless-unverifiable boundary, as W3.1's SelectionRange
// provider was.

"use strict";

/**
 * The code action renderer: one descriptor per table row, in table order.
 * @param {Array<{id: string, title: string, keybinding: string|null, enabled: boolean, reason: string}>} actions
 */
function codeActions(actions) {
  return (actions || []).map((action) => ({
    id: action.id,
    title: action.title,
    keybinding: action.keybinding || null,
    enabled: action.enabled === true,
    reason: action.reason || "",
  }));
}

/**
 * The inlay affordance strip: the top `n` enabled actions, in table order -
 * a subset of the code action set, never a different set.
 */
function affordanceStrip(actions, n) {
  return codeActions(actions)
    .filter((action) => action.enabled)
    .slice(0, n === undefined ? 3 : n);
}

/**
 * The keybinding mirror check, in both directions: every table row with a
 * keybinding field must have that key bound in package.json, every bound
 * `eyg.` command must have a table row, and the two must agree on the key.
 * Returns the mismatch labels; empty is the mirror holding.
 * @param {Array} actions - the table's rows
 * @param {Array<{command: string, key: string}>} keybindings - package.json's contributions
 */
function keybindingMismatches(actions, keybindings) {
  const mismatches = [];
  const rows = codeActions(actions);
  const bound = new Map();
  for (const binding of keybindings || []) {
    if (binding.command.startsWith("eyg.")) {
      bound.set(binding.command, binding.key);
    }
  }
  for (const action of rows) {
    const command = `eyg.${action.id}`;
    const expected = action.keybinding;
    const actual = bound.get(command) || null;
    if (expected && !actual) {
      mismatches.push(
        `${command}: the table binds ${expected} but package.json does not`,
      );
    } else if (!expected && actual) {
      mismatches.push(
        `${command}: package.json binds ${actual} but the table has no keybinding`,
      );
    } else if (expected && actual && expected !== actual) {
      mismatches.push(
        `${command}: keybinding drift - table ${expected}, package.json ${actual}`,
      );
    }
  }
  for (const command of bound.keys()) {
    const id = command.slice("eyg.".length);
    if (!rows.some((action) => action.id === id)) {
      mismatches.push(`${command}: bound in package.json but no table row`);
    }
  }
  return mismatches;
}

module.exports = { codeActions, affordanceStrip, keybindingMismatches };