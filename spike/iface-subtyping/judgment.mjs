// iface-subtyping spike — the judgment.
//
// `iface(A) ⊑ iface(B)`: B is a safe upgrade of A - a dependent typechecked
// against A's interface still typechecks against B's. Per shared name the
// rule is T_B <: T_A (the new type is a subtype of the old: it fits every
// position the old type was used in - direct calls, returns, and passing the
// binding as a value). B may carry names A does not (width).
//
// The types are the captured, generalized schemes from the REAL checker
// (capture.mjs), serialized from isomorphic.gleam's Type(var) ADT.
//
// Quantification (first cut): Var(#(True, i)) generalized and Var(#(False, i))
// / Var(i) existential (binding.gleam:60-107) are treated as RIGID constants
// matched one-way: a var of A maps to at most one var of B and back
// (injective). Full second-order subtyping - instantiating B's universals -
// is the deeper machinery the roadmap names; see results.md.
//
// Row rules (the fiddly part, counted in results.md):
//   Record rows: R_B ⊑ R_A when every label of R_A is in R_B with a subtype
//     payload - a wider record is a subtype (it has everything demanded).
//   Union rows:  R_B ⊑ R_A when every label of R_B is in R_A - a narrower
//     union is a subtype (it cannot produce what A did not promise).
//     Records and unions take OPPOSITE width directions.
//   Effect rows: as unions (B raises a subset of A's effects), payloads
//     compared component-wise (#(lift, reply)).
//   Tails - three policies, because the policy IS the fiddliness (pair 4 of
//   the corpus decides differently under each):
//     "stuck"        open-vs-closed mismatch is reported, not decided;
//     "wave"         the mismatch is waved through (optimistic);
//     "conservative" B-open-vs-A-closed is no (the subtype may produce what
//       the supertype row does not list); A-open-vs-B-closed is no for
//       records (the old open row may demand fields the new closed row
//       lacks) and yes for unions/effects (the new narrower row still fits
//       the old open row).
//
// Pure: no imports, no effects. Operates on the tagged JSON of capture.mjs.

const CLOSED = { tag: "Empty" };

function isClosed(tail) {
  return tail.tag === "Empty";
}

// A var key, namespaced by shape: mono Var(i) vs poly Var(#(Bool, Int)).
function varKey(v) {
  return Array.isArray(v.key) ? "p:" + v.key.join(":") : "m:" + v.key;
}

// Flatten a RowExtend/EffectExtend chain to {entries, tail}.
function flattenRow(rows) {
  const entries = [];
  let cur = rows;
  while (cur && (cur.tag === "RowExtend" || cur.tag === "EffectExtend")) {
    entries.push(cur);
    cur = cur.tail;
  }
  return { entries, tail: cur ?? CLOSED };
}

function deepEqual(a, b) {
  if (a.tag !== b.tag) return false;
  switch (a.tag) {
    case "Var":
      return varKey(a) === varKey(b);
    case "Fun":
      return deepEqual(a.arg, b.arg) && deepEqual(a.eff, b.eff) && deepEqual(a.ret, b.ret);
    case "RowExtend":
      return a.label === b.label && deepEqual(a.value, b.value) && deepEqual(a.tail, b.tail);
    case "EffectExtend":
      return a.label === b.label && deepEqual(a.lift, b.lift) && deepEqual(a.reply, b.reply) && deepEqual(a.tail, b.tail);
    case "List":
    case "Promise":
      return deepEqual(a.inner, b.inner);
    case "Record":
    case "Union":
      return deepEqual(a.rows, b.rows);
    default:
      return true; // leaves carry no payload
  }
}

// subtype(tB, tA, ctx): is the NEW type tB a subtype of the OLD type tA?
// ctx = {strict, varmap: Map<aKey, bKey>, rmap: Map<bKey, aKey>, rules}.
function subtype(tB, tA, ctx, depth) {
  if (depth > 64) return stuck(ctx, "depth limit");
  const rules = ctx.rules;

  if (tB.tag === "Var" || tA.tag === "Var") {
    if (tB.tag === "Var" && tA.tag === "Var") {
      // Rigid one-way matching: A's var may map to at most one B var.
      const aK = varKey(tA);
      const bK = varKey(tB);
      if (ctx.varmap.has(aK)) {
        return ctx.varmap.get(aK) === bK
          ? { verdict: "yes", rule: "var-rigid" }
          : { verdict: "no", rule: "var-rigid-conflict" };
      }
      if (ctx.rmap.has(bK)) {
        return { verdict: "no", rule: "var-rigid-conflict" };
      }
      ctx.varmap.set(aK, bK);
      ctx.rmap.set(bK, aK);
      rules.push("var-rigid: " + aK + " <-> " + bK);
      return { verdict: "yes", rule: "var-rigid" };
    }
    // A var against a concrete type: an existential could instantiate, a
    // universal is rigid - the first cut does not solve, it reports.
    return stuck(ctx, "var-vs-concrete (" + tB.tag + " vs " + tA.tag + ")");
  }

  if (tB.tag === "Never") return { verdict: "yes", rule: "never-is-bottom" };
  if (tA.tag === "Never") return { verdict: "no", rule: "only-never-is-never" };

  if (tB.tag !== tA.tag) {
    rules.push("constructor-mismatch: " + tA.tag + " <- " + tB.tag);
    return { verdict: "no", rule: "constructor-mismatch" };
  }

  switch (tB.tag) {
    case "Integer":
    case "String":
    case "Binary":
    case "Empty":
      return { verdict: "yes", rule: "leaf-equality" };

    case "Fun": {
      // Contravariant argument (old arg <: new arg), covariant return,
      // effect subset (new raises no effect the old did not).
      const arg = subtype(tA.arg, tB.arg, ctx, depth + 1);
      const eff = rowsLe(tB.eff, tA.eff, ctx, depth + 1, "effect");
      const ret = subtype(tB.ret, tA.ret, ctx, depth + 1);
      rules.push("fun: arg=" + arg.verdict + " eff=" + eff.verdict + " ret=" + ret.verdict);
      const verdict =
        arg.verdict === "no" || eff.verdict === "no" || ret.verdict === "no"
          ? "no"
          : arg.verdict === "stuck" || eff.verdict === "stuck" || ret.verdict === "stuck"
            ? "stuck"
            : "yes";
      return { verdict, rule: "fun" };
    }

    case "Record": {
      const r = rowsLe(tB.rows, tA.rows, ctx, depth + 1, "record");
      return { verdict: r.verdict, rule: "record-width" };
    }

    case "Union": {
      const r = rowsLe(tB.rows, tA.rows, ctx, depth + 1, "union");
      return { verdict: r.verdict, rule: "union-narrower" };
    }

    case "List":
    case "Promise": {
      const inner = subtype(tB.inner, tA.inner, ctx, depth + 1);
      rules.push(tB.tag.toLowerCase() + "-covariant: " + inner.verdict);
      return { verdict: inner.verdict, rule: tB.tag.toLowerCase() + "-covariant" };
    }

    default:
      return stuck(ctx, "unhandled constructor " + tB.tag);
  }
}

// Row subtyping. kind "record": B must contain A's labels (wider = subtype).
// kind "union"/"effect": B must be contained in A's labels (narrower = subtype).
function rowsLe(rowsB, rowsA, ctx, depth, kind) {
  const b = flattenRow(rowsB);
  const a = flattenRow(rowsA);
  const bLabels = new Map(b.entries.map((e) => [e.label, e]));
  const aLabels = new Map(a.entries.map((e) => [e.label, e]));

  let verdict = "yes";
  const note = (v, why) => {
    ctx.rules.push(kind + "-row: " + why + " -> " + v);
    if (v === "no") verdict = "no";
    else if (v === "stuck" && verdict !== "no") verdict = "stuck";
  };

  if (kind === "record") {
    for (const [label, aEntry] of aLabels) {
      const bEntry = bLabels.get(label);
      if (!bEntry) {
        note("no", "demanded label '" + label + "' absent from the providing (subtype) row");
        continue;
      }
      const r = subtype(bEntry.value, aEntry.value, ctx, depth + 1);
      note(r.verdict, "payload of '" + label + "'");
    }
  } else {
    for (const [label, bEntry] of bLabels) {
      const aEntry = aLabels.get(label);
      if (!aEntry) {
        note("no", "label '" + label + "' absent from old row");
        continue;
      }
      if (kind === "effect") {
        const lift = subtype(bEntry.lift, aEntry.lift, ctx, depth + 1);
        const reply = subtype(bEntry.reply, aEntry.reply, ctx, depth + 1);
        note(
          lift.verdict === "no" || reply.verdict === "no"
            ? "no"
            : lift.verdict === "stuck" || reply.verdict === "stuck"
              ? "stuck"
              : "yes",
          "effect '" + label + "'",
        );
      } else {
        const r = subtype(bEntry.value, aEntry.value, ctx, depth + 1);
        note(r.verdict, "payload of '" + label + "'");
      }
    }
  }

  // Tails.
  const bOpen = !isClosed(b.tail);
  const aOpen = !isClosed(a.tail);
  if (bOpen !== aOpen) {
    const policy = ctx.tailPolicy;
    if (policy === "stuck") {
      note("stuck", "open-vs-closed tail (new " + (bOpen ? "open" : "closed") + ", old " + (aOpen ? "open" : "closed") + ")");
    } else if (policy === "wave") {
      note("yes", "tail mismatch waved through (optimistic cut)");
    } else if (bOpen) {
      // New row open, old row closed: the new type may produce what the old
      // row does not list. No, under any kind.
      note("no", "new open tail against closed old row - may produce unlisted labels");
    } else if (kind === "record") {
      // Old row open (may demand fields the new closed row lacks).
      note("no", "old open row may demand fields the new closed row lacks");
    } else {
      note("yes", "new closed row still fits the old open row (" + kind + ")");
    }
  } else if (bOpen && aOpen) {
    const r = subtype(b.tail, a.tail, ctx, depth + 1);
    note(r.verdict, "open tails");
  }
  return { verdict };
}

function stuck(ctx, why) {
  ctx.rules.push("STUCK: " + why);
  return { verdict: "stuck", why };
}

// iface(A) ⊑ iface(B): B safe upgrade of A.
function interfaceLe(ifaceA, ifaceB, opts = {}) {
  const ctx = {
    strict: opts.strict !== false,
    tailPolicy: opts.tailPolicy ?? (opts.strict === false ? "wave" : "stuck"),
    varmap: new Map(),
    rmap: new Map(),
    rules: [],
  };
  const verdicts = [];

  for (const name of Object.keys(ifaceA)) {
    if (!(name in ifaceB)) {
      ctx.rules.push("export '" + name + "' missing from the new interface");
      return { verdict: "no", why: "missing export", rules: ctx.rules };
    }
  }
  for (const name of Object.keys(ifaceB)) {
    if (!(name in ifaceA)) ctx.rules.push("width: new export '" + name + "' (old code never names it)");
  }

  for (const name of Object.keys(ifaceA)) {
    const sub = [];
    const saved = ctx.rules;
    ctx.rules = sub;
    const r = subtype(ifaceB[name], ifaceA[name], ctx, 0);
    ctx.rules = saved;
    ctx.rules.push(name + ": " + r.verdict + (r.why ? " (" + r.why + ")" : "") + " [" + r.rule + "]");
    for (const line of sub) ctx.rules.push("  " + line);
    verdicts.push(r.verdict);
  }

  const verdict =
    verdicts.includes("no") ? "no" : verdicts.includes("stuck") ? "stuck" : "yes";
  return { verdict, rules: ctx.rules };
}

export { interfaceLe, subtype };