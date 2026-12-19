let extrinsic = (label, value) => {
  const effects = {Alert: (x) => window.alert(x), Log: (x) => console.log(x)};
  if (!Object.hasOwn(effects, label)) throw {eygBreak: {UnsupportedEffect: label}};
  return effects[label](value);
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
let int_add = (x) => (y) => x + y;
let int_subtract = (x) => (y) => x - y;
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
let active_count$548 = ((state$549) => {
  return int_subtract(list_fold(state$549.todos)(0)(((entry$561) => {
  return ((count$562) => {
  return int_add(count$562)(1);
});
})))(completed_count$541(state$549));
});
let todos$571 = ({empty_state: empty_state$0, add: add$162, toggle: toggle$229, toggle_all: toggle_all$309, edit: edit$349, remove: remove$387, clear_completed: clear_completed$410, set_filter: set_filter$442, visible: visible$450, active_count: active_count$548, completed_count: completed_count$541});
let program = todos$571;
run(program)
