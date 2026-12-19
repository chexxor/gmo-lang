#!/usr/bin/env node
// scripts/check-builtins.mjs - durable check: the signature tables in
// guides/use/builtins_reference.md against spec/builtins.json, the builtin contract.
//
//   node scripts/check-builtins.mjs                                  (defaults below)
//   node scripts/check-builtins.mjs <spec.json> <guide.md>          (explicit paths)
//   node scripts/check-builtins.mjs --strict                        (diagnostic mode)
//
//   spec  default: spec/builtins.json
//   guide default: guides/use/builtins_reference.md
//
// What it checks:
//   - name set: every contract builtin has a guide row, and the guide names nothing
//     the contract does not declare. The guide's own prose says a name outside the
//     contract "is a bug, not a documentation drift", so this is checked first.
//   - the guide's prose count claim ("the contract: N names") against the contract
//     length, so a contract that grows or shrinks without the prose following is caught.
//   - signatures: each contract type-AST is rendered to the guide's surface notation
//     and compared to the guide's signature cell.
//
// Two canonicalisations are applied before comparing, because they are notation, not
// meaning:
//   - effect rows on reentrant callbacks are dropped (the guide's surface omits them;
//     in the contract `fix`, `list_fold` and `binary_fold` carry an effect row on the
//     callback argument);
//   - type-variable letters are renamings by order of first appearance (the guide
//     writes `a`; the contract's quantifier index may render `b`, so `(Never) -> q1`
//     and `(Never) -> a` are the same type).
// Renaming is positional and consistent, so a swapped, extra or missing argument
// survives it - canonicalisation cannot mask a real structural diff. `--strict` skips
// the letter renaming to show exactly which lines differ by notation alone.
//
// One exemption, by name: `fix`. Its result is a function, so uncurrying over-counts
// its arity (the contract records `arity: 1`; a naive flatten sees two arguments). The
// guide documents the arity-1 view with a named variable - "((self) -> self) -> self,
// where self is (a) -> b" - and the contract's own `arity: 1` field agrees with that
// view. This is a documented simplification, not a surface diff, so `fix` is recorded
// as a note rather than a mismatch.
//
// Exit 0 iff the name set matches, the count claim holds, and there is no non-exempt
// signature diff. Mismatches are recorded in notes/docs-gap-register.md (the register
// is the disposition layer); this script never edits the guide or the contract.

import {readFileSync} from 'node:fs';

const argv = process.argv.slice(2);
const STRICT = argv.includes('--strict');
const paths = argv.filter(a => !a.startsWith('--'));
const specPath = paths[0] || 'spec/builtins.json';
const guidePath = paths[1] || 'guides/use/builtins_reference.md';

const doc = JSON.parse(readFileSync(specPath, 'utf8'));
const guide = readFileSync(guidePath, 'utf8');

// --- the guide's signature-table rows: | `!name` | `signature` | notes |
// A signature contains '|' (union rows) but never a backtick, so the cell is the
// first backtick span after the name cell; splitting the row on '|' would truncate
// every union signature at its first '|'.
const guideRows = new Map();
for (const line of guide.split('\n')) {
  const m = line.match(/^\|\s*`!([a-z_0-9]+)`\s*\|(.*)$/);
  if (!m) continue;
  const sigM = m[2].match(/^\s*`([^`]*)`/);
  guideRows.set(m[1], sigM ? sigM[1].trim() : '');
}

// --- render a contract type-AST to the guide's surface notation
const LETTERS = 'abcdefghijklmnopqrstuvwxyz';
const isFun = t => t && t.t === 'fun';
function flatten(T, acc) {
  return isFun(T) ? flatten(T.ret, [...acc, T.arg]) : {args: acc, ret: T};
}
function render(T) {
  switch (T.t) {
    case 'integer': return 'Integer';
    case 'string':  return 'String';
    case 'binary':  return 'Binary';
    case 'empty':   return '{}';
    case 'never':   return 'Never';
    case 'var':     return LETTERS[T.key] ?? ('q' + T.key);
    case 'list':    return 'List(' + render(T.of) + ')';
    case 'promise': return 'Promise(' + render(T.of) + ')';
    case 'record':
      return (!T.rows || T.rows.length === 0)
        ? '{}'
        : '{' + T.rows.map(r => r.label + ': ' + render(r.type)).join(', ') + '}';
    case 'union':
      return T.rows.map(r => r.label + '(' + render(r.type) + ')').join(' | ');
    case 'fun': {
      const {args, ret} = flatten(T, []);
      return '(' + args.map(render).join(', ') + ') -> ' + render(ret);
    }
    default: return '?' + T.t;
  }
}

// --- canonicalisations (notation, not meaning)
const stripEffects = s => s.replace(/\s*!\{[^{}]*\}/g, '');
function canonVars(s) {
  const map = new Map();
  let n = 0;
  return s.replace(/\b[a-z]\b/g, ch => {
    if (!map.has(ch)) map.set(ch, LETTERS[n++]);
    return map.get(ch);
  });
}
const canon = s => {
  const b = s.replace(/\s+/g, ' ').trim();
  const e = stripEffects(b);
  return STRICT ? e : canonVars(e);
};

// --- documented exemptions: the guide simplifies these by design
const SIMPLIFIED = new Set(['fix']);

// --- compare
const contractNames = doc.builtins.map(b => b.name);
const guideNames = [...guideRows.keys()];
const missing = contractNames.filter(n => !guideRows.has(n));
const extra = guideNames.filter(n => !contractNames.includes(n));

const mismatches = [];
const notes = [];
for (const b of doc.builtins) {
  const rendered = render(b.type);
  if (!guideRows.has(b.name)) {
    mismatches.push({name: b.name, kind: 'missing-in-guide', contract: rendered, guide: null});
    continue;
  }
  if (canon(rendered) === canon(guideRows.get(b.name))) continue;
  if (SIMPLIFIED.has(b.name)) {
    notes.push({name: b.name, contract: rendered, guide: guideRows.get(b.name)});
    continue;
  }
  mismatches.push({name: b.name, kind: 'signature-differs', contract: rendered, guide: guideRows.get(b.name)});
}

// --- the guide's prose count claim: "the contract: N names" (may wrap onto the next line)
const countM = guide.match(/contract:\s*(\d+)\s+names\b/);
const countClaim = countM ? Number(countM[1]) : null;
const countOk = countClaim === doc.builtins.length;

// --- report
console.log(`spec: ${specPath} (${contractNames.length} builtins)   guide: ${guidePath} (${guideRows.size} rows)`);
console.log(`prose count claim: ${countClaim === null ? 'none found' : countClaim} ` +
  (countOk ? '(matches contract)' : `(MISMATCH - contract has ${doc.builtins.length})`));
if (missing.length) console.log('missing in guide: ' + JSON.stringify(missing));
if (extra.length) console.log('extra in guide: ' + JSON.stringify(extra));
console.log('--- signature diffs ---');
if (mismatches.length === 0) console.log('(none)');
for (const m of mismatches) {
  console.log(`${m.name} [${m.kind}]\n  contract: ${m.contract}\n  guide:    ${m.guide}`);
}
if (notes.length) {
  console.log('--- documented simplifications (notes, not diffs) ---');
  for (const n of notes) {
    console.log(`${n.name}\n  contract: ${n.contract}\n  guide:    ${n.guide}`);
  }
}
const clean = mismatches.length === 0 && missing.length === 0 && extra.length === 0 && countOk;
console.log(clean
  ? 'builtins reference: consistent with the contract'
  : 'builtins reference: DRIFT from the contract');
process.exit(clean ? 0 : 1);