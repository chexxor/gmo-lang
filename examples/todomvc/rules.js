function eygToPlain(value) {
  if (value === undefined || value === null) return undefined;
  if (typeof Eff !== 'undefined' && value instanceof Eff) {
    throw {eygBreak: {Unrepresentable: {builtin: 'foreign', args: []}}};
  }
  if (value instanceof Uint8Array) return value;
  if (typeof value === 'string' || typeof value === 'number' || typeof value === 'boolean') return value;
  if (Array.isArray(value)) {
    const items = [];
    let cursor = value;
    while (Array.isArray(cursor) && cursor.length === 2) {
      items.push(eygToPlain(cursor[0]));
      cursor = cursor[1];
    }
    if (Array.isArray(cursor) && cursor.length === 0) return items;
    items.push(eygToPlain(cursor));
    return items;
  }
  if (typeof value === 'object' && '$T' in value) {
    return {[value.$T]: eygToPlain(value.$V)};
  }
  const fields = {};
  for (const [key, inner] of Object.entries(value)) fields[key] = eygToPlain(inner);
  return fields;
}

function plainToEyg(value) {
  if (value === undefined || value === null) return {};
  if (typeof value === 'object' && value !== null && !Array.isArray(value)) {
    // A host that writes the boundary grammar by hand - the only way to express a
    // tagged union in JavaScript - is normalised, not passed through. This is the
    // same rule the reference runtime applies, so both sides read one host file
    // the same way.
    if ('integer' in value) return value.integer;
    if ('string' in value) return value.string;
    if ('binary' in value) return new Uint8Array(Buffer.from(value.binary['/'].bytes, 'base64'));
    if ('list' in value) return value.list.map(plainToEyg);
    if ('record' in value) {
      const fields = {};
      for (const [key, inner] of Object.entries(value.record)) fields[key] = plainToEyg(inner);
      return fields;
    }
    if ('tagged' in value) return {$T: value.tagged.label, $V: plainToEyg(value.tagged.value)};
  }
  if (typeof value === 'number') {
    if (!Number.isSafeInteger(value)) {
      throw {eygBreak: {Unrepresentable: {builtin: 'foreign', args: []}}};
    }
    return value;
  }
  if (typeof value === 'string') return value;
  if (value instanceof Uint8Array) return value;
  if (typeof value === 'boolean') return {$T: value ? 'True' : 'False', $V: {}};
  if (Array.isArray(value)) {
    return value.reduceRight((tail, item) => [plainToEyg(item), tail], []);
  }
  if (typeof value === 'object') {
    const entries = Object.entries(value);
    if (entries.length === 1 && typeof entries[0][1] === 'object' && entries[0][1] !== null) {
      return {$T: entries[0][0], $V: plainToEyg(entries[0][1])};
    }
    const fields = {};
    for (const [key, inner] of entries) fields[key] = plainToEyg(inner);
    return fields;
  }
  throw {eygBreak: {Unrepresentable: {builtin: 'foreign', args: []}}};
}

function eygForeign(module, exported, arity) {
  // The host is found in the registry the embedding installs, and only then by
  // requiring the file. A compiled program run as CommonJS has `require`; one
  // evaluated inside another process does not, so the registry is the portable
  // half and require is the convenience.
  const hosts = globalThis.__eygFfiHosts || {};
  const source = hosts[module] || (typeof require === 'undefined' ? undefined : require(module));
  const host = source ? source[exported] : undefined;
  if (typeof host !== 'function') {
    throw {eygBreak: {UndefinedBuiltin: exported}};
  }
  const gather = (taken, args) => {
    if (taken === arity) return plainToEyg(host(...args));
    return (argument) => gather(taken + 1, [...args, eygToPlain(argument)]);
  };
  return arity === 0 ? plainToEyg(host()) : gather(0, []);
};
let json_encode = eygForeign("./js/json_host.mjs", "jsonEncode", 1);
let json_decode = eygForeign("./js/json_host.mjs", "jsonDecode", 1);
let eygHost = (label, value) => {
  const effects = {Alert: (x) => window.alert(x), Log: (x) => console.log(x)};
  if (!Object.hasOwn(effects, label)) throw {eygBreak: {UnsupportedEffect: label}};
  return effects[label](value);
};
let extrinsic = (label, value) => {
  if (typeof eygHost === "function") return eygHost(label, value);
  const handler = eygHost[label];
  if (handler === undefined) throw {eygBreak: {UnhandledEffect: {label, value}}};
  return handler(value);
};
function Eff(label, value, k) {
  this.label = label;
  this.value = value;
  this.k = k;
}

let bind = (m, then) => {
  if (!(m instanceof Eff)) return then(m);
  let k = (x) => bind(m.k(x), then);
  return new Eff(m.label, m.value, k);
};

let perform = (label) => (value) => new Eff(label, value, (x) => x);

let run = (exec) => {
  let m = exec
  while (m instanceof Eff) {
    m = m.k(extrinsic(m.label, m.value));
  }
  return m;
};
let handle = (label) => (handler) => (exec) => {
  return do_handle(label, handler, exec({}));
};

let do_handle = (label, handler, m) => {
  if (!(m instanceof Eff)) return m;
  let k = (x) => do_handle(label, handler, m.k(x));
  if (m.label == label) return handler(m.value)(k);
  return new Eff(m.label, m.value, k);
};
let int_add = (x) => (y) => {
  const result = x + y;
  if (!Number.isSafeInteger(result)) throw {eygBreak: {Unrepresentable: {builtin: "int_add", args: [x, y]}}};
  return result;
};
let int_subtract = (x) => (y) => {
  const result = x - y;
  if (!Number.isSafeInteger(result)) throw {eygBreak: {Unrepresentable: {builtin: "int_subtract", args: [x, y]}}};
  return result;
};
let list_pop = (items) =>
  items.length == 0
  ? {$T: "Error", $V: {}}
  : {$T: "Ok", $V: {head: items[0], tail: items[1]}};
let fix = (f) => {
  const self = (x) => bind(f(self), (g) => g(x));
  return f(self);
};
let equal = (x) => (y) => {
  const same = (a, b) => {
    if (a === b) return true;
    // EYG values do not use null, but host callbacks can return it. Since typeof null is 'object', guard it before Object.keys.
    if (a === null || b === null || typeof a !== 'object' || typeof b !== 'object') return false;
    if (Array.isArray(a) !== Array.isArray(b) || ArrayBuffer.isView(a) !== ArrayBuffer.isView(b)) return false;
    const keys = Object.keys(a);
    return keys.length === Object.keys(b).length && keys.every(k => Object.hasOwn(b, k) && same(a[k], b[k]));
  };
  return {$T: same(x, y) ? 'True' : 'False', $V: {}};
};
let list_fold = (items) => (acc) => (f) => {
  while (items.length != 0) {
    const item = items[0];
    items = items[1];
    const previous = acc;
    acc = bind(f(item), (g) => g(previous));
    if (acc instanceof Eff) {
      const rest = items;
      return bind(acc, (value) => list_fold(rest)(value)(f));
    }
  }
  return acc
};
let pantry$0 = ({integer: ({add: ((a$7) => {
  return ((b$8) => {
  return int_add(a$7)(b$8);
});
}), subtract: ((a$17) => {
  return ((b$18) => {
  return int_subtract(a$17)(b$18);
});
})}), list: ({pop: ((xs$31) => {
  return list_pop(xs$31);
}), map: fix(((self$40) => {
  return ((f$41) => {
  return ((xs$42) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$47) => {
  let head$48 = $$47.head;
  let tail$52 = $$47.tail;
  return bind(f$41(head$48), (($k0) => {
  return [$k0, bind(self$40(f$41), (($k1) => {
  return bind($k1(tail$52), (($k2) => {
  return $k2;
}));
}))];
}));
})($.$V)
case 'Error':   return ((_$70) => {
  return [];
})($.$V)
}})(list_pop(xs$42));
});
});
})), filter: fix(((self$81) => {
  return ((pred$82) => {
  return ((xs$83) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$88) => {
  let head$89 = $$88.head;
  let tail$93 = $$88.tail;
  return bind(pred$82(head$89), (($k6) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$101) => {
  return bind(self$81(pred$82), (($k3) => {
  return [head$89, bind($k3(tail$93), (($k4) => {
  return $k4;
}))];
}));
})($.$V)
case 'False':   return ((_$114) => {
  return bind(self$81(pred$82), (($k5) => {
  return $k5(tail$93);
}));
})($.$V)
}})(equal($k6)({$T: "True", $V: ({})}));
}));
})($.$V)
case 'Error':   return ((_$133) => {
  return [];
})($.$V)
}})(list_pop(xs$83));
});
});
})), fold: ((xs$142) => {
  return ((acc$143) => {
  return ((f$144) => {
  return list_fold(xs$142)(acc$143)(f$144);
});
});
})}), boolean: ({is_true: ((value$159) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$164) => {
  return {$T: "True", $V: ({})};
})($.$V)
case 'False':   return ((_$171) => {
  return {$T: "False", $V: ({})};
})($.$V)
}})(value$159);
}), is_false: ((value$180) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$185) => {
  return {$T: "False", $V: ({})};
})($.$V)
case 'False':   return ((_$192) => {
  return {$T: "True", $V: ({})};
})($.$V)
}})(value$180);
}), negate: ((value$201) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$206) => {
  return {$T: "False", $V: ({})};
})($.$V)
case 'False':   return ((_$213) => {
  return {$T: "True", $V: ({})};
})($.$V)
}})(value$201);
})}), equality: ({equal: ((a$226) => {
  return ((b$227) => {
  return equal(a$226)(b$227);
});
})})});
let $$235 = pantry$0;
let integer$237 = $$235.integer;
let list$241 = $$235.list;
let boolean$245 = $$235.boolean;
let equality$249 = $$235.equality;
let empty_state$253 = ({todos: [], next_id: 1, filter: "all"});
let count_completed$267 = ((todos$268) => {
  return list$241.fold(todos$268)(0)(((entry$277) => {
  return ((count$278) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$283) => {
  return integer$237.add(count$278)(1);
})($.$V)
case 'False':   return ((_$294) => {
  return count$278;
})($.$V)
}})(entry$277.completed);
});
}));
});
let add$300 = ((state$301) => {
  return ((title$302) => {
  return ({...state$301, todos: [({id: state$301.next_id, title: title$302, completed: {$T: "False", $V: ({})}}), state$301.todos], next_id: integer$237.add(state$301.next_id)(1)});
});
});
let flip$342 = ((entry$343) => {
  return ({...entry$343, completed: boolean$245.negate(entry$343.completed)});
});
let with_completed$355 = ((entry$356) => {
  return ((completed$357) => {
  return ({...entry$356, completed: completed$357});
});
});
let with_title$363 = ((entry$364) => {
  return ((title$365) => {
  return ({...entry$364, title: title$365});
});
});
let toggle$371 = ((state$372) => {
  return ((id$373) => {
  return bind(list$241.map(((entry$382) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$387) => {
  return flip$342(entry$382);
})($.$V)
case 'False':   return ((_$394) => {
  return entry$382;
})($.$V)
}})(equality$249.equal(entry$382.id)(id$373));
}))(state$372.todos), (($k7) => {
  return ({...state$372, todos: $k7});
}));
});
});
let all_completed$410 = ((todos$411) => {
  return list$241.fold(todos$411)({$T: "True", $V: ({})})(((entry$422) => {
  return ((acc$423) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$428) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$433) => {
  return {$T: "True", $V: ({})};
})($.$V)
case 'False':   return ((_$440) => {
  return {$T: "False", $V: ({})};
})($.$V)
}})(entry$422.completed);
})($.$V)
case 'False':   return ((_$451) => {
  return {$T: "False", $V: ({})};
})($.$V)
}})(acc$423);
});
}));
});
let toggle_all$457 = ((state$458) => {
  let target$459 = (function($) { switch ($.$T) {
case 'True':   return ((_$464) => {
  return {$T: "False", $V: ({})};
})($.$V)
case 'False':   return ((_$471) => {
  return {$T: "True", $V: ({})};
})($.$V)
}})(all_completed$410(state$458.todos));
  return bind(list$241.map(((entry$489) => {
  return with_completed$355(entry$489)(target$459);
}))(state$458.todos), (($k8) => {
  return ({...state$458, todos: $k8});
}));
});
let edit$499 = ((state$500) => {
  return ((id$501) => {
  return ((title$502) => {
  return bind(list$241.map(((entry$511) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$516) => {
  return with_title$363(entry$511)(title$502);
})($.$V)
case 'False':   return ((_$525) => {
  return entry$511;
})($.$V)
}})(equality$249.equal(entry$511.id)(id$501));
}))(state$500.todos), (($k9) => {
  return ({...state$500, todos: $k9});
}));
});
});
});
let remove$541 = ((state$542) => {
  return ((id$543) => {
  return bind(list$241.filter(((entry$552) => {
  return boolean$245.negate(equality$249.equal(entry$552.id)(id$543));
}))(state$542.todos), (($k10) => {
  return ({...state$542, todos: $k10});
}));
});
});
let clear_completed$570 = ((state$571) => {
  return bind(list$241.filter(((entry$580) => {
  return (function($) { switch ($.$T) {
case 'False':   return ((_$585) => {
  return {$T: "True", $V: ({})};
})($.$V)
case 'True':   return ((_$592) => {
  return {$T: "False", $V: ({})};
})($.$V)
}})(entry$580.completed);
}))(state$571.todos), (($k11) => {
  return ({...state$571, todos: $k11});
}));
});
let set_filter$604 = ((state$605) => {
  return ((filter$606) => {
  return ({...state$605, filter: filter$606});
});
});
let visible$612 = ((state$613) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$618) => {
  return list$241.filter(((entry$624) => {
  return (function($) { switch ($.$T) {
case 'False':   return ((_$629) => {
  return {$T: "True", $V: ({})};
})($.$V)
case 'True':   return ((_$636) => {
  return {$T: "False", $V: ({})};
})($.$V)
}})(entry$624.completed);
}))(state$613.todos);
})($.$V)
case 'False':   return ((_$650) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$655) => {
  return list$241.filter(((entry$661) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$666) => {
  return {$T: "True", $V: ({})};
})($.$V)
case 'False':   return ((_$673) => {
  return {$T: "False", $V: ({})};
})($.$V)
}})(entry$661.completed);
}))(state$613.todos);
})($.$V)
case 'False':   return ((_$687) => {
  return state$613.todos;
})($.$V)
}})(equality$249.equal(state$613.filter)("completed"));
})($.$V)
}})(equality$249.equal(state$613.filter)("active"));
});
let completed_count$711 = ((state$712) => {
  return count_completed$267(state$712.todos);
});
let all_completed_state$718 = ((state$719) => {
  return (function($) { switch ($.$T) {
case 'Error':   return ((_$724) => {
  return {$T: "False", $V: ({})};
})($.$V)
case 'Ok':   return ((_$731) => {
  return all_completed$410(state$719.todos);
})($.$V)
}})(list$241.pop(state$719.todos));
});
let program = bind(json_encode, ((json_encode$745) => {
  return bind(json_decode, ((json_decode$747) => {
  let encode_state$749 = ((state$750) => {
  return json_encode$745(state$750);
});
  let is_valid_filter$754 = ((filter$755) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$760) => {
  return {$T: "True", $V: ({})};
})($.$V)
case 'False':   return ((_$767) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$772) => {
  return {$T: "True", $V: ({})};
})($.$V)
case 'False':   return ((_$779) => {
  return equality$249.equal(filter$755)("completed");
})($.$V)
}})(equality$249.equal(filter$755)("active"));
})($.$V)
}})(equality$249.equal(filter$755)("all"));
});
  let decode_state$803 = ((text$804) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((state$809) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$814) => {
  return {$T: "Ok", $V: state$809};
})($.$V)
case 'False':   return ((_$821) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(is_valid_filter$754(state$809.filter));
})($.$V)
case 'Error':   return ((_$834) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(json_decode$747(text$804));
});
  let active_count$842 = ((state$843) => {
  return integer$237.subtract(list$241.fold(state$843.todos)(0)(((entry$859) => {
  return ((count$860) => {
  return integer$237.add(count$860)(1);
});
})))(completed_count$711(state$843));
});
  let todos$871 = ({empty_state: empty_state$253, add: (...args) => add$300(args[0])(args[1]), toggle: (...args) => toggle$371(args[0])(args[1]), toggle_all: toggle_all$457, edit: (...args) => edit$499(args[0])(args[1])(args[2]), remove: (...args) => remove$541(args[0])(args[1]), clear_completed: clear_completed$570, set_filter: (...args) => set_filter$604(args[0])(args[1]), visible: visible$612, active_count: active_count$842, completed_count: completed_count$711, all_completed: all_completed_state$718, encode_state: encode_state$749, decode_state: decode_state$803});
  return todos$871;
}));
}));
export default run(program)
