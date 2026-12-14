let extrinsic = (label, value) => ({Alert: (x) => window.alert(x), Ask: (_) => 10, Log: (x) => console.log(x)})[label](value);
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
let int_compare = (x) => (y) => {
  if (x < y) return {$T: "Lt", $V: {}}
  if (x > y) return {$T: "Gt", $V: {}}
  return {$T: "Eq", $V: {}}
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
let int_add = (x) => (y) => x + y;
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
let judge$0 = ((guess$1) => {
  return ((secret$2) => {
  return (function($) { switch ($.$T) {
case 'Lt':   return ((_$7) => {
  return "higher";
})($.$V)
case 'Gt':   return ((_$12) => {
  return "lower";
})($.$V)
case 'Eq':   return ((_$17) => {
  return "correct";
})($.$V)
}})(int_compare(guess$1)(secret$2));
});
});
let tally$25 = ((guesses$26) => {
  return ((secret$27) => {
  return list_fold(guesses$26)(({won: {$T: "False", $V: ({})}, count: 0, done: {$T: "False", $V: ({})}}))(((guess$50) => {
  return ((acc$51) => {
  return (function($) { switch ($.$T) {
case 'True':   return (($$56) => {
  return acc$51;
})($.$V)
case 'False':   return ((_$61) => {
  return (function($) { switch ($.$T) {
case 'True':   return (($$66) => {
  return ({won: {$T: "True", $V: ({})}, count: int_add(acc$51.count)(1), done: {$T: "True", $V: ({})}});
})($.$V)
case 'False':   return ((_$93) => {
  return ({won: {$T: "False", $V: ({})}, count: int_add(acc$51.count)(1), done: {$T: "False", $V: ({})}});
})($.$V)
}})(equal(judge$0(guess$50)(secret$27))("correct"));
})($.$V)
}})(equal(acc$51.done)({$T: "True", $V: ({})}));
});
}));
});
});
let rules$137 = ({judge: judge$0, tally: tally$25});
let program = rules$137;
run(program)
