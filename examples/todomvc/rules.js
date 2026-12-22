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
let fix = (f) => {
  const self = (x) => bind(f(self), (g) => g(x));
  return f(self);
};
let list_pop = (items) =>
  items.length == 0
  ? {$T: "Error", $V: {}}
  : {$T: "Ok", $V: {head: items[0], tail: items[1]}};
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
let empty_state$0 = ({todos: [], next_id: 1, filter: "all"});
let map_list$14 = fix(((self$17) => {
  return ((f$18) => {
  return ((xs$19) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$24) => {
  let head$25 = $$24.head;
  let tail$29 = $$24.tail;
  return bind(f$18(head$25), (($k0) => {
  return [$k0, bind(self$17(f$18), (($k1) => {
  return bind($k1(tail$29), (($k2) => {
  return $k2;
}));
}))];
}));
})($.$V)
case 'Error':   return ((_$47) => {
  return [];
})($.$V)
}})(list_pop(xs$19));
});
});
}));
let filter_list$53 = fix(((self$56) => {
  return ((pred$57) => {
  return ((xs$58) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$63) => {
  let head$64 = $$63.head;
  let tail$68 = $$63.tail;
  return bind(pred$57(head$64), (($k6) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$76) => {
  return bind(self$56(pred$57), (($k3) => {
  return [head$64, bind($k3(tail$68), (($k4) => {
  return $k4;
}))];
}));
})($.$V)
case 'False':   return ((_$89) => {
  return bind(self$56(pred$57), (($k5) => {
  return $k5(tail$68);
}));
})($.$V)
}})(equal($k6)({$T: "True", $V: ({})}));
}));
})($.$V)
case 'Error':   return ((_$108) => {
  return [];
})($.$V)
}})(list_pop(xs$58));
});
});
}));
let negate_bool$114 = ((value$115) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$120) => {
  return {$T: "False", $V: ({})};
})($.$V)
case 'False':   return ((_$127) => {
  return {$T: "True", $V: ({})};
})($.$V)
}})(value$115);
});
let count_completed$133 = ((todos$134) => {
  return list_fold(todos$134)(0)(((entry$141) => {
  return ((count$142) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$147) => {
  return int_add(count$142)(1);
})($.$V)
case 'False':   return ((_$156) => {
  return count$142;
})($.$V)
}})(entry$141.completed);
});
}));
});
let add$162 = ((state$163) => {
  return ((title$164) => {
  return ({...state$163, todos: [({id: state$163.next_id, title: title$164, completed: {$T: "False", $V: ({})}}), state$163.todos], next_id: int_add(state$163.next_id)(1)});
});
});
let flip$202 = ((entry$203) => {
  return ({...entry$203, completed: negate_bool$114(entry$203.completed)});
});
let with_completed$213 = ((entry$214) => {
  return ((completed$215) => {
  return ({...entry$214, completed: completed$215});
});
});
let with_title$221 = ((entry$222) => {
  return ((title$223) => {
  return ({...entry$222, title: title$223});
});
});
let toggle$229 = ((state$230) => {
  return ((id$231) => {
  return ({...state$230, todos: map_list$14(((entry$238) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$243) => {
  return flip$202(entry$238);
})($.$V)
case 'False':   return ((_$250) => {
  return entry$238;
})($.$V)
}})(equal(entry$238.id)(id$231));
}))(state$230.todos)});
});
});
let all_completed$264 = ((todos$265) => {
  return list_fold(todos$265)({$T: "True", $V: ({})})(((entry$274) => {
  return ((acc$275) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$280) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$285) => {
  return {$T: "True", $V: ({})};
})($.$V)
case 'False':   return ((_$292) => {
  return {$T: "False", $V: ({})};
})($.$V)
}})(entry$274.completed);
})($.$V)
case 'False':   return ((_$303) => {
  return {$T: "False", $V: ({})};
})($.$V)
}})(acc$275);
});
}));
});
let toggle_all$309 = ((state$310) => {
  let target$311 = (function($) { switch ($.$T) {
case 'True':   return ((_$316) => {
  return {$T: "False", $V: ({})};
})($.$V)
case 'False':   return ((_$323) => {
  return {$T: "True", $V: ({})};
})($.$V)
}})(all_completed$264(state$310.todos));
  return ({...state$310, todos: map_list$14(((entry$339) => {
  return with_completed$213(entry$339)(target$311);
}))(state$310.todos)});
});
let edit$349 = ((state$350) => {
  return ((id$351) => {
  return ((title$352) => {
  return ({...state$350, todos: map_list$14(((entry$359) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$364) => {
  return with_title$221(entry$359)(title$352);
})($.$V)
case 'False':   return ((_$373) => {
  return entry$359;
})($.$V)
}})(equal(entry$359.id)(id$351));
}))(state$350.todos)});
});
});
});
let remove$387 = ((state$388) => {
  return ((id$389) => {
  return ({...state$388, todos: filter_list$53(((entry$396) => {
  return negate_bool$114(equal(entry$396.id)(id$389));
}))(state$388.todos)});
});
});
let clear_completed$410 = ((state$411) => {
  return ({...state$411, todos: filter_list$53(((entry$418) => {
  return (function($) { switch ($.$T) {
case 'False':   return ((_$423) => {
  return {$T: "True", $V: ({})};
})($.$V)
case 'True':   return ((_$430) => {
  return {$T: "False", $V: ({})};
})($.$V)
}})(entry$418.completed);
}))(state$411.todos)});
});
let set_filter$442 = ((state$443) => {
  return ((filter$444) => {
  return ({...state$443, filter: filter$444});
});
});
let visible$450 = ((state$451) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$456) => {
  return filter_list$53(((entry$460) => {
  return (function($) { switch ($.$T) {
case 'False':   return ((_$465) => {
  return {$T: "True", $V: ({})};
})($.$V)
case 'True':   return ((_$472) => {
  return {$T: "False", $V: ({})};
})($.$V)
}})(entry$460.completed);
}))(state$451.todos);
})($.$V)
case 'False':   return ((_$486) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$491) => {
  return filter_list$53(((entry$495) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$500) => {
  return {$T: "True", $V: ({})};
})($.$V)
case 'False':   return ((_$507) => {
  return {$T: "False", $V: ({})};
})($.$V)
}})(entry$495.completed);
}))(state$451.todos);
})($.$V)
case 'False':   return ((_$521) => {
  return state$451.todos;
})($.$V)
}})(equal(state$451.filter)("completed"));
})($.$V)
}})(equal(state$451.filter)("active"));
});
let completed_count$541 = ((state$542) => {
  return count_completed$133(state$542.todos);
});
let all_completed_state$548 = ((state$549) => {
  return (function($) { switch ($.$T) {
case 'Error':   return ((_$554) => {
  return {$T: "False", $V: ({})};
})($.$V)
case 'Ok':   return ((_$561) => {
  return all_completed$264(state$549.todos);
})($.$V)
}})(list_pop(state$549.todos));
});
let program = bind(((state$574) => {
  return json_encode(state$574);
}), ((encode_state$573) => {
  return bind(((text$579) => {
  return json_decode(text$579);
}), ((decode_state$578) => {
  let active_count$583 = ((state$584) => {
  return int_subtract(list_fold(state$584.todos)(0)(((entry$596) => {
  return ((count$597) => {
  return int_add(count$597)(1);
});
})))(completed_count$541(state$584));
});
  let todos$606 = ({empty_state: empty_state$0, add: (...args) => add$162(args[0])(args[1]), toggle: (...args) => toggle$229(args[0])(args[1]), toggle_all: toggle_all$309, edit: (...args) => edit$349(args[0])(args[1])(args[2]), remove: (...args) => remove$387(args[0])(args[1]), clear_completed: clear_completed$410, set_filter: (...args) => set_filter$442(args[0])(args[1]), visible: visible$450, active_count: active_count$583, completed_count: completed_count$541, all_completed: all_completed_state$548, encode_state: encode_state$573, decode_state: decode_state$578});
  return todos$606;
}));
}));
export default run(program)
