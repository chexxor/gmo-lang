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
let int_compare = (x) => (y) => {
  if (x < y) return {$T: "Lt", $V: {}}
  if (x > y) return {$T: "Gt", $V: {}}
  return {$T: "Eq", $V: {}}
};
let string_from_binary = (x) => {
  try { return {$T: 'Ok', $V: new TextDecoder('utf-8', {fatal: true, ignoreBOM: true}).decode(x)}; }
  catch (_) { return {$T: 'Error', $V: {}}; }
};
let binary_from_integers = (items) => {
  const bytes = [];
  while (items.length) { bytes.push(items[0]); items = items[1]; }
  return new Uint8Array(bytes);
};
let int_subtract = (x) => (y) => {
  const result = x - y;
  if (!Number.isSafeInteger(result)) throw {eygBreak: {Unrepresentable: {builtin: "int_subtract", args: [x, y]}}};
  return result;
};
let int_multiply = (x) => (y) => {
  const result = x * y;
  if (!Number.isSafeInteger(result)) throw {eygBreak: {Unrepresentable: {builtin: "int_multiply", args: [x, y]}}};
  return result;
};
let string_append = (x) => (y) => x + y;
let int_divide = (x) => (y) => y === 0 ? {$T: "Error", $V: {}} : {$T: "Ok", $V: Math.trunc(x / y)};
let string_replace = (x) => (pattern) => (replacement) => x.replaceAll(pattern, () => replacement);
let binary_fold = (bytes) => (acc) => (f) => {
  const loop = (start, acc) => {
    for (let i = start; i < bytes.length; i++) {
      const previous = acc;
      acc = bind(f(bytes[i]), (g) => g(previous));
      if (acc instanceof Eff) return bind(acc, (value) => loop(i + 1, value));
    }
    return acc;
  };
  return loop(0, acc);
};
let string_to_binary = (x) => new TextEncoder().encode(x);
let int_to_string = (x) => x.toString();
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
let reverse_list$573 = fix(((self$576) => {
  return ((xs$577) => {
  return ((acc$578) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$583) => {
  let head$584 = $$583.head;
  let tail$588 = $$583.tail;
  return bind(self$576(tail$588), (($k7) => {
  return $k7([head$584, acc$578]);
}));
})($.$V)
case 'Error':   return ((_$604) => {
  return acc$578;
})($.$V)
}})(list_pop(xs$577));
});
});
}));
let byte_lt$610 = ((byte$611) => {
  return ((bound$612) => {
  return (function($) { switch ($.$T) {
case 'Lt':   return ((_$617) => {
  return {$T: "True", $V: ({})};
})($.$V)
default:   return ((_$621) => {
  return {$T: "False", $V: ({})};
})($)}})(int_compare(byte$611)(bound$612));
});
});
let byte_gt$630 = ((byte$631) => {
  return ((bound$632) => {
  return (function($) { switch ($.$T) {
case 'Gt':   return ((_$637) => {
  return {$T: "True", $V: ({})};
})($.$V)
default:   return ((_$641) => {
  return {$T: "False", $V: ({})};
})($)}})(int_compare(byte$631)(bound$632));
});
});
let is_quote$650 = ((byte$651) => {
  return equal(byte$651)(34);
});
let is_backslash$657 = ((byte$658) => {
  return equal(byte$658)(92);
});
let is_ws$664 = ((byte$665) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$670) => {
  return {$T: "True", $V: ({})};
})($.$V)
case 'Lt':   return ((_$677) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$682) => {
  return {$T: "True", $V: ({})};
})($.$V)
default:   return ((_$686) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$691) => {
  return {$T: "True", $V: ({})};
})($.$V)
default:   return ((_$695) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$700) => {
  return {$T: "True", $V: ({})};
})($.$V)
default:   return ((_$704) => {
  return {$T: "False", $V: ({})};
})($)}})(int_compare(byte$665)(13));
})($)}})(int_compare(byte$665)(10));
})($)}})(int_compare(byte$665)(9));
})($.$V)
default:   return ((_$723) => {
  return {$T: "False", $V: ({})};
})($)}})(int_compare(byte$665)(32));
});
let lookup$732 = fix(((self$735) => {
  return ((table$736) => {
  return ((key$737) => {
  return ((get_key$738) => {
  return ((get_value$739) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$744) => {
  let head$745 = $$744.head;
  let tail$749 = $$744.tail;
  return bind(get_key$738(head$745), (($k12) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$757) => {
  return bind(get_value$739(head$745), (($k8) => {
  return {$T: "Ok", $V: $k8};
}));
})($.$V)
default:   return ((_$763) => {
  return bind(self$735(tail$749), (($k9) => {
  return bind(bind($k9(key$737), (($k10) => {
  return $k10;
}))(get_key$738), (($k11) => {
  return $k11;
}))(get_value$739);
}));
})($)}})(equal($k12)(key$737));
}));
})($.$V)
case 'Error':   return ((_$783) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(list_pop(table$736));
});
});
});
});
}));
let hex_value_table$791 = [({byte: 48, value: 0}), [({byte: 49, value: 1}), [({byte: 50, value: 2}), [({byte: 51, value: 3}), [({byte: 52, value: 4}), [({byte: 53, value: 5}), [({byte: 54, value: 6}), [({byte: 55, value: 7}), [({byte: 56, value: 8}), [({byte: 57, value: 9}), [({byte: 65, value: 10}), [({byte: 66, value: 11}), [({byte: 67, value: 12}), [({byte: 68, value: 13}), [({byte: 69, value: 14}), [({byte: 70, value: 15}), [({byte: 97, value: 10}), [({byte: 98, value: 11}), [({byte: 99, value: 12}), [({byte: 100, value: 13}), [({byte: 101, value: 14}), [({byte: 102, value: 15}), []]]]]]]]]]]]]]]]]]]]]]];
let hex_value$1057 = ((byte$1058) => {
  return bind(lookup$732(hex_value_table$791)(byte$1058), (($k13) => {
  return bind($k13(((entry$1066) => {
  return entry$1066.byte;
})), (($k14) => {
  return $k14;
}))(((entry$1070) => {
  return entry$1070.value;
}));
}));
});
let is_digit$1074 = ((byte$1075) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((_$1080) => {
  return {$T: "True", $V: ({})};
})($.$V)
case 'Error':   return ((_$1087) => {
  return {$T: "False", $V: ({})};
})($.$V)
}})(hex_value$1057(byte$1075));
});
let hex_char_table$1095 = [({index: 0, char: "0"}), [({index: 1, char: "1"}), [({index: 2, char: "2"}), [({index: 3, char: "3"}), [({index: 4, char: "4"}), [({index: 5, char: "5"}), [({index: 6, char: "6"}), [({index: 7, char: "7"}), [({index: 8, char: "8"}), [({index: 9, char: "9"}), [({index: 10, char: "a"}), [({index: 11, char: "b"}), [({index: 12, char: "c"}), [({index: 13, char: "d"}), [({index: 14, char: "e"}), [({index: 15, char: "f"}), []]]]]]]]]]]]]]]]];
let hex_char$1289 = ((index$1290) => {
  return bind(lookup$732(hex_char_table$1095)(index$1290), (($k15) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((char$1295) => {
  return char$1295;
})($.$V)
case 'Error':   return ((_$1300) => {
  return "";
})($.$V)
}})(bind(bind($k15(((entry$1310) => {
  return entry$1310.index;
})), (($k16) => {
  return $k16;
}))(((entry$1314) => {
  return entry$1314.char;
})), (($k17) => {
  return $k17;
})));
}));
});
let char_of_byte$1318 = ((byte$1319) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((text$1324) => {
  return text$1324;
})($.$V)
case 'Error':   return ((_$1329) => {
  return "";
})($.$V)
}})(string_from_binary(binary_from_integers([byte$1319, []])));
});
let unicode_escape$1341 = ((byte$1342) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((hi$1347) => {
  let lo$1348 = int_subtract(byte$1342)(int_multiply(hi$1347)(16));
  return string_append(string_append("\\u00")(hex_char$1289(hi$1347)))(hex_char$1289(lo$1348));
})($.$V)
case 'Error':   return ((_$1374) => {
  return "";
})($.$V)
}})(int_divide(byte$1342)(16));
});
let escape_byte_table$1382 = [({byte: 34, escaped: "\\\""}), [({byte: 92, escaped: "\\\\"}), [({byte: 10, escaped: "\\n"}), [({byte: 13, escaped: "\\r"}), [({byte: 9, escaped: "\\t"}), []]]]]];
let escape_byte$1444 = ((byte$1445) => {
  return bind(lookup$732(escape_byte_table$1382)(byte$1445), (($k18) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((escaped$1450) => {
  return escaped$1450;
})($.$V)
case 'Error':   return ((_$1455) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$1460) => {
  return unicode_escape$1341(byte$1445);
})($.$V)
default:   return ((_$1464) => {
  return char_of_byte$1318(byte$1445);
})($)}})(byte_lt$610(byte$1445)(32));
})($.$V)
}})(bind(bind($k18(((entry$1481) => {
  return entry$1481.byte;
})), (($k19) => {
  return $k19;
}))(((entry$1485) => {
  return entry$1485.escaped;
})), (($k20) => {
  return $k20;
})));
}));
});
let escape_control_bytes$1489 = fix(((self$1492) => {
  return ((bytes$1493) => {
  return ((acc$1494) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$1499) => {
  let head$1500 = $$1499.head;
  let tail$1504 = $$1499.tail;
  return (function($) { switch ($.$T) {
case 'True':   return ((_$1512) => {
  return bind(self$1492(tail$1504), (($k21) => {
  return $k21(string_append(acc$1494)(escape_byte$1444(head$1500)));
}));
})($.$V)
case 'False':   return ((_$1527) => {
  return bind(self$1492(tail$1504), (($k22) => {
  return $k22(string_append(acc$1494)(char_of_byte$1318(head$1500)));
}));
})($.$V)
}})(byte_lt$610(head$1500)(32));
})($.$V)
case 'Error':   return ((_$1548) => {
  return acc$1494;
})($.$V)
}})(list_pop(bytes$1493));
});
});
}));
let escape_text$1554 = ((text$1555) => {
  let escaped$1556 = string_replace(string_replace(string_replace(string_replace(string_replace(text$1555)("\\")("\\\\"))("\"")("\\\""))("\n")("\\n"))("\r")("\\r"))("	")("\\t");
  let bytes$1588 = reverse_list$573(binary_fold(string_to_binary(escaped$1556))([])(((byte$1600) => {
  return ((acc$1601) => {
  return [byte$1600, acc$1601];
});
})))([]);
  return escape_control_bytes$1489(bytes$1588)("");
});
let encode_string$1613 = ((text$1614) => {
  return string_append(string_append("\"")(escape_text$1554(text$1614)))("\"");
});
let encode_todo$1626 = ((entry$1627) => {
  let done$1628 = (function($) { switch ($.$T) {
case 'True':   return ((_$1633) => {
  return "true";
})($.$V)
case 'False':   return ((_$1638) => {
  return "false";
})($.$V)
}})(entry$1627.completed);
  return string_append(string_append(string_append(string_append(string_append("{\"id\":")(int_to_string(entry$1627.id)))(",\"title\":"))(encode_string$1613(entry$1627.title)))(",\"completed\":"))(string_append(done$1628)("}"));
});
let join_strings$1677 = fix(((self$1680) => {
  return ((items$1681) => {
  return ((acc$1682) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$1687) => {
  let head$1688 = $$1687.head;
  let tail$1692 = $$1687.tail;
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$1700) => {
  return string_append(acc$1682)(head$1688);
})($.$V)
default:   return ((_$1706) => {
  return bind(self$1680(tail$1692), (($k23) => {
  return $k23(string_append(acc$1682)(string_append(head$1688)(",")));
}));
})($)}})(int_compare(list_fold(tail$1692)(0)(((entry$1729) => {
  return ((count$1730) => {
  return int_add(count$1730)(1);
});
})))(0));
})($.$V)
case 'Error':   return ((_$1740) => {
  return acc$1682;
})($.$V)
}})(list_pop(items$1681));
});
});
}));
let encode_state$1746 = ((state$1747) => {
  let todos_json$1748 = join_strings$1677(map_list$14(encode_todo$1626)(state$1747.todos))("");
  let head$1760 = string_append(string_append("{\"todos\":[")(todos_json$1748))("],\"next_id\":");
  let with_id$1770 = string_append(head$1760)(int_to_string(state$1747.next_id));
  let with_filter$1780 = string_append(with_id$1770)(string_append(",\"filter\":")(encode_string$1613(state$1747.filter)));
  return string_append(with_filter$1780)("}");
});
let active_count$1799 = ((state$1800) => {
  return int_subtract(list_fold(state$1800.todos)(0)(((entry$1812) => {
  return ((count$1813) => {
  return int_add(count$1813)(1);
});
})))(completed_count$541(state$1800));
});
let bytes_of$1822 = ((text$1823) => {
  return reverse_list$573(binary_fold(string_to_binary(text$1823))([])(((byte$1835) => {
  return ((acc$1836) => {
  return [byte$1835, acc$1836];
});
})))([]);
});
let string_of_bytes$1843 = ((bytes$1844) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((text$1849) => {
  return text$1849;
})($.$V)
case 'Error':   return ((_$1854) => {
  return "";
})($.$V)
}})(string_from_binary(binary_from_integers(bytes$1844)));
});
let skip_ws$1862 = fix(((self$1865) => {
  return ((bytes$1866) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$1871) => {
  let head$1872 = $$1871.head;
  let tail$1876 = $$1871.tail;
  return (function($) { switch ($.$T) {
case 'True':   return ((_$1884) => {
  return self$1865(tail$1876);
})($.$V)
case 'False':   return ((_$1891) => {
  return bytes$1866;
})($.$V)
}})(is_ws$664(head$1872));
})($.$V)
case 'Error':   return ((_$1900) => {
  return bytes$1866;
})($.$V)
}})(list_pop(bytes$1866));
});
}));
let expect_byte$1906 = ((bytes$1907) => {
  return ((target$1908) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$1913) => {
  let head$1914 = $$1913.head;
  let tail$1918 = $$1913.tail;
  return (function($) { switch ($.$T) {
case 'True':   return ((_$1926) => {
  return {$T: "Ok", $V: tail$1918};
})($.$V)
case 'False':   return ((_$1933) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(equal(head$1914)(target$1908));
})($.$V)
case 'Error':   return ((_$1946) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(list_pop(skip_ws$1862(bytes$1907)));
});
});
let expect_literal$1956 = fix(((self$1959) => {
  return ((word$1960) => {
  return ((bytes$1961) => {
  return (function($) { switch ($.$T) {
case 'Error':   return ((_$1966) => {
  return {$T: "Ok", $V: bytes$1961};
})($.$V)
case 'Ok':   return (($$1973) => {
  let expected$1974 = $$1973.head;
  let rest_word$1978 = $$1973.tail;
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$1986) => {
  let head$1987 = $$1986.head;
  let tail$1991 = $$1986.tail;
  return (function($) { switch ($.$T) {
case 'True':   return ((_$1999) => {
  return bind(self$1959(rest_word$1978), (($k24) => {
  return $k24(tail$1991);
}));
})($.$V)
case 'False':   return ((_$2008) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(equal(head$1987)(expected$1974));
})($.$V)
case 'Error':   return ((_$2021) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(list_pop(bytes$1961));
})($.$V)
}})(list_pop(word$1960));
});
});
}));
let parse_hex4$2033 = fix(((self$2036) => {
  return ((bytes$2037) => {
  return ((remaining$2038) => {
  return ((acc$2039) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$2044) => {
  return {$T: "Ok", $V: ({value: acc$2039, rest: bytes$2037})};
})($.$V)
default:   return ((_$2056) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$2061) => {
  let head$2062 = $$2061.head;
  let tail$2066 = $$2061.tail;
  return (function($) { switch ($.$T) {
case 'Ok':   return ((digit$2074) => {
  return bind(self$2036(tail$2066), (($k25) => {
  return bind($k25(int_subtract(remaining$2038)(1)), (($k26) => {
  return $k26;
}))(int_add(int_multiply(acc$2039)(16))(digit$2074));
}));
})($.$V)
case 'Error':   return ((_$2097) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(hex_value$1057(head$2062));
})($.$V)
case 'Error':   return ((_$2108) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(list_pop(bytes$2037));
})($)}})(int_compare(remaining$2038)(0));
});
});
});
}));
let decode_escape_table$2121 = [({byte: 34, replacement: 34}), [({byte: 92, replacement: 92}), [({byte: 47, replacement: 47}), [({byte: 110, replacement: 10}), [({byte: 114, replacement: 13}), [({byte: 116, replacement: 9}), []]]]]]];
let decode_escape$2195 = ((esc$2196) => {
  return bind(lookup$732(decode_escape_table$2121)(esc$2196), (($k27) => {
  return bind($k27(((entry$2204) => {
  return entry$2204.byte;
})), (($k28) => {
  return $k28;
}))(((entry$2208) => {
  return entry$2208.replacement;
}));
}));
});
let parse_string_body$2212 = fix(((self$2215) => {
  return ((bytes$2216) => {
  return ((acc$2217) => {
  return (function($) { switch ($.$T) {
case 'Error':   return ((_$2222) => {
  return {$T: "Error", $V: ({})};
})($.$V)
case 'Ok':   return (($$2229) => {
  let head$2230 = $$2229.head;
  let tail$2234 = $$2229.tail;
  return (function($) { switch ($.$T) {
case 'True':   return ((_$2242) => {
  return {$T: "Ok", $V: ({value: string_of_bytes$1843(reverse_list$573(acc$2217)([])), rest: tail$2234})};
})($.$V)
case 'False':   return ((_$2263) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$2268) => {
  return (function($) { switch ($.$T) {
case 'Error':   return ((_$2273) => {
  return {$T: "Error", $V: ({})};
})($.$V)
case 'Ok':   return (($$2280) => {
  let esc$2281 = $$2280.head;
  let rest$2285 = $$2280.tail;
  return (function($) { switch ($.$T) {
case 'True':   return ((_$2293) => {
  return bind(parse_hex4$2033(rest$2285)(4), (($k30) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$2298) => {
  let code$2299 = $$2298.value;
  let after$2303 = $$2298.rest;
  return (function($) { switch ($.$T) {
case 'True':   return ((_$2311) => {
  return bind(self$2215(after$2303), (($k29) => {
  return $k29([code$2299, acc$2217]);
}));
})($.$V)
case 'False':   return ((_$2324) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(byte_lt$610(code$2299)(256));
})($.$V)
case 'Error':   return ((_$2337) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})($k30(0));
}));
})($.$V)
case 'False':   return ((_$2352) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((replacement$2357) => {
  return bind(self$2215(rest$2285), (($k31) => {
  return $k31([replacement$2357, acc$2217]);
}));
})($.$V)
case 'Error':   return ((_$2370) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(decode_escape$2195(esc$2281));
})($.$V)
}})(equal(esc$2281)(117));
})($.$V)
}})(list_pop(tail$2234));
})($.$V)
case 'False':   return ((_$2391) => {
  return bind(self$2215(tail$2234), (($k32) => {
  return $k32([head$2230, acc$2217]);
}));
})($.$V)
}})(is_backslash$657(head$2230));
})($.$V)
}})(is_quote$650(head$2230));
})($.$V)
}})(list_pop(bytes$2216));
});
});
}));
let parse_string$2413 = ((bytes$2414) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$2419) => {
  let head$2420 = $$2419.head;
  let tail$2424 = $$2419.tail;
  return (function($) { switch ($.$T) {
case 'True':   return ((_$2432) => {
  return parse_string_body$2212(tail$2424)([]);
})($.$V)
case 'False':   return ((_$2441) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(is_quote$650(head$2420));
})($.$V)
case 'Error':   return ((_$2452) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(list_pop(bytes$2414));
});
let neg_if$2460 = ((negative$2461) => {
  return ((acc$2462) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$2467) => {
  return int_subtract(0)(acc$2462);
})($.$V)
case 'False':   return ((_$2476) => {
  return acc$2462;
})($.$V)
}})(negative$2461);
});
});
let parse_number$2480 = fix(((self$2483) => {
  return ((bytes$2484) => {
  return ((negative$2485) => {
  return ((acc$2486) => {
  return ((seen$2487) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$2492) => {
  let head$2493 = $$2492.head;
  let tail$2497 = $$2492.tail;
  return (function($) { switch ($.$T) {
case 'Lt':   return ((_$2505) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$2510) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$2515) => {
  return {$T: "Error", $V: ({})};
})($.$V)
case 'False':   return ((_$2522) => {
  return bind(self$2483(tail$2497), (($k33) => {
  return bind(bind($k33({$T: "True", $V: ({})}), (($k34) => {
  return $k34;
}))(acc$2486), (($k35) => {
  return $k35;
}))({$T: "True", $V: ({})});
}));
})($.$V)
}})(seen$2487);
})($.$V)
default:   return ((_$2538) => {
  return {$T: "Ok", $V: ({value: neg_if$2460(negative$2485)(acc$2486), rest: bytes$2484})};
})($)}})(int_compare(head$2493)(45));
})($.$V)
case 'Gt':   return ((_$2562) => {
  return (function($) { switch ($.$T) {
case 'Gt':   return ((_$2567) => {
  return {$T: "Ok", $V: ({value: neg_if$2460(negative$2485)(acc$2486), rest: bytes$2484})};
})($.$V)
default:   return ((_$2583) => {
  return bind(self$2483(tail$2497), (($k36) => {
  return bind(bind($k36(negative$2485), (($k37) => {
  return $k37;
}))(int_add(int_multiply(acc$2486)(10))(int_subtract(head$2493)(48))), (($k38) => {
  return $k38;
}))({$T: "True", $V: ({})});
}));
})($)}})(int_compare(head$2493)(57));
})($.$V)
default:   return ((_$2612) => {
  return bind(self$2483(tail$2497), (($k39) => {
  return bind(bind($k39(negative$2485), (($k40) => {
  return $k40;
}))(int_add(int_multiply(acc$2486)(10))(int_subtract(head$2493)(48))), (($k41) => {
  return $k41;
}))({$T: "True", $V: ({})});
}));
})($)}})(int_compare(head$2493)(48));
})($.$V)
case 'Error':   return ((_$2644) => {
  return {$T: "Ok", $V: ({value: neg_if$2460(negative$2485)(acc$2486), rest: bytes$2484})};
})($.$V)
}})(list_pop(bytes$2484));
});
});
});
});
}));
let parse_array$2664 = fix(((self$2667) => {
  return ((parse$2668) => {
  return ((bytes$2669) => {
  return ((acc$2670) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((after$2675) => {
  return {$T: "Ok", $V: ({value: reverse_list$573(acc$2670)([]), rest: after$2675})};
})($.$V)
case 'Error':   return ((_$2694) => {
  return bind(parse$2668(bytes$2669), (($k44) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$2699) => {
  let item$2700 = $$2699.value;
  let after$2704 = $$2699.rest;
  return (function($) { switch ($.$T) {
case 'Ok':   return ((rest$2712) => {
  return bind(self$2667(parse$2668), (($k42) => {
  return bind($k42(rest$2712), (($k43) => {
  return $k43;
}))([item$2700, acc$2670]);
}));
})($.$V)
case 'Error':   return ((_$2727) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((closed$2732) => {
  return {$T: "Ok", $V: ({value: reverse_list$573([item$2700, acc$2670])([]), rest: closed$2732})};
})($.$V)
case 'Error':   return ((_$2755) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(expect_byte$1906(after$2704)(93));
})($.$V)
}})(expect_byte$1906(after$2704)(44));
})($.$V)
case 'Error':   return ((_$2774) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})($k44);
}));
})($.$V)
}})(expect_byte$1906(bytes$2669)(93));
});
});
});
}));
let parse_object$2788 = fix(((self$2791) => {
  return ((parse$2792) => {
  return ((bytes$2793) => {
  return ((acc$2794) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((after$2799) => {
  return {$T: "Ok", $V: ({value: reverse_list$573(acc$2794)([]), rest: after$2799})};
})($.$V)
case 'Error':   return ((_$2818) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$2823) => {
  let key$2824 = $$2823.value;
  let after_key$2828 = $$2823.rest;
  return (function($) { switch ($.$T) {
case 'Ok':   return ((rest$2836) => {
  return bind(parse$2792(rest$2836), (($k47) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$2841) => {
  let field_value$2842 = $$2841.value;
  let after_value$2846 = $$2841.rest;
  return (function($) { switch ($.$T) {
case 'Ok':   return ((rest$2854) => {
  return bind(self$2791(parse$2792), (($k45) => {
  return bind($k45(rest$2854), (($k46) => {
  return $k46;
}))([({key: key$2824, value: field_value$2842}), acc$2794]);
}));
})($.$V)
case 'Error':   return ((_$2877) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((closed$2882) => {
  return {$T: "Ok", $V: ({value: reverse_list$573([({key: key$2824, value: field_value$2842}), acc$2794])([]), rest: closed$2882})};
})($.$V)
case 'Error':   return ((_$2913) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(expect_byte$1906(after_value$2846)(125));
})($.$V)
}})(expect_byte$1906(after_value$2846)(44));
})($.$V)
case 'Error':   return ((_$2932) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})($k47);
}));
})($.$V)
case 'Error':   return ((_$2943) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(expect_byte$1906(after_key$2828)(58));
})($.$V)
case 'Error':   return ((_$2956) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(parse_string$2413(skip_ws$1862(bytes$2793)));
})($.$V)
}})(expect_byte$1906(bytes$2793)(125));
});
});
});
}));
let wrap_number$2972 = ((bytes$2973) => {
  return bind(parse_number$2480(bytes$2973)({$T: "False", $V: ({})}), (($k48) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$2978) => {
  let number$2979 = $$2978.value;
  let after$2983 = $$2978.rest;
  return {$T: "Ok", $V: ({value: ({kind: "integer", value: number$2979}), rest: after$2983})};
})($.$V)
case 'Error':   return ((_$3009) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(bind($k48(0), (($k49) => {
  return $k49;
}))({$T: "False", $V: ({})}));
}));
});
let program = bind(((parse$3028) => {
  return ((bytes$3029) => {
  let rest$3030 = skip_ws$1862(bytes$3029);
  return (function($) { switch ($.$T) {
case 'Error':   return ((_$3038) => {
  return {$T: "Error", $V: ({})};
})($.$V)
case 'Ok':   return (($$3045) => {
  let head$3046 = $$3045.head;
  let tail$3050 = $$3045.tail;
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$3058) => {
  return bind(parse_object$2788(parse$3028), (($k50) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$3063) => {
  let fields$3064 = $$3063.value;
  let after$3068 = $$3063.rest;
  return {$T: "Ok", $V: ({value: ({kind: "object", fields: fields$3064}), rest: after$3068})};
})($.$V)
case 'Error':   return ((_$3094) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(bind($k50(tail$3050), (($k51) => {
  return $k51;
}))([]));
}));
})($.$V)
default:   return ((_$3106) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$3111) => {
  return bind(parse_array$2664(parse$3028), (($k52) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$3116) => {
  let items$3117 = $$3116.value;
  let after$3121 = $$3116.rest;
  return {$T: "Ok", $V: ({value: ({kind: "array", items: items$3117}), rest: after$3121})};
})($.$V)
case 'Error':   return ((_$3147) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(bind($k52(tail$3050), (($k53) => {
  return $k53;
}))([]));
}));
})($.$V)
default:   return ((_$3159) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$3164) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$3169) => {
  let text$3170 = $$3169.value;
  let after$3174 = $$3169.rest;
  return {$T: "Ok", $V: ({value: ({kind: "string", text: text$3170}), rest: after$3174})};
})($.$V)
case 'Error':   return ((_$3200) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(parse_string$2413(rest$3030));
})($.$V)
default:   return ((_$3208) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$3213) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((after$3218) => {
  return {$T: "Ok", $V: ({value: ({kind: "boolean", value: {$T: "True", $V: ({})}}), rest: after$3218})};
})($.$V)
case 'Error':   return ((_$3243) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(expect_literal$1956(bytes_of$1822("true"))(rest$3030));
})($.$V)
default:   return ((_$3255) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$3260) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((after$3265) => {
  return {$T: "Ok", $V: ({value: ({kind: "boolean", value: {$T: "False", $V: ({})}}), rest: after$3265})};
})($.$V)
case 'Error':   return ((_$3290) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(expect_literal$1956(bytes_of$1822("false"))(rest$3030));
})($.$V)
default:   return ((_$3302) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$3307) => {
  return wrap_number$2972(rest$3030);
})($.$V)
default:   return ((_$3311) => {
  return (function($) { switch ($.$T) {
case 'Lt':   return ((_$3316) => {
  return {$T: "Error", $V: ({})};
})($.$V)
case 'Gt':   return ((_$3323) => {
  return (function($) { switch ($.$T) {
case 'Gt':   return ((_$3328) => {
  return {$T: "Error", $V: ({})};
})($.$V)
default:   return ((_$3332) => {
  return wrap_number$2972(rest$3030);
})($)}})(int_compare(head$3046)(57));
})($.$V)
default:   return ((_$3341) => {
  return wrap_number$2972(rest$3030);
})($)}})(int_compare(head$3046)(48));
})($)}})(int_compare(head$3046)(45));
})($)}})(int_compare(head$3046)(102));
})($)}})(int_compare(head$3046)(116));
})($)}})(int_compare(head$3046)(34));
})($)}})(int_compare(head$3046)(91));
})($)}})(int_compare(head$3046)(123));
})($.$V)
}})(list_pop(rest$3030));
});
}), ((parse_value_inner$3027) => {
  let parse_value$3384 = fix(((self$3387) => {
  return ((bytes$3388) => {
  return parse_value_inner$3027(self$3387)(bytes$3388);
});
}));
  let bind_ok$3394 = ((result$3395) => {
  return ((f$3396) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((value$3401) => {
  return f$3396(value$3401);
})($.$V)
case 'Error':   return ((_$3408) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(result$3395);
});
});
  let find_field$3414 = fix(((self$3417) => {
  return ((fields$3418) => {
  return ((key$3419) => {
  return (function($) { switch ($.$T) {
case 'Error':   return ((_$3424) => {
  return {$T: "Error", $V: ({})};
})($.$V)
case 'Ok':   return (($$3431) => {
  let head$3432 = $$3431.head;
  let tail$3436 = $$3431.tail;
  return (function($) { switch ($.$T) {
case 'True':   return ((_$3444) => {
  return {$T: "Ok", $V: head$3432.value};
})($.$V)
case 'False':   return ((_$3453) => {
  return bind(self$3417(tail$3436), (($k54) => {
  return $k54(key$3419);
}));
})($.$V)
}})(equal(head$3432.key)(key$3419));
})($.$V)
}})(list_pop(fields$3418));
});
});
}));
  let as_integer$3471 = ((value$3472) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$3477) => {
  return {$T: "Ok", $V: value$3472.value};
})($.$V)
case 'False':   return ((_$3486) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(equal(value$3472.kind)("integer"));
});
  let as_string$3498 = ((value$3499) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$3504) => {
  return {$T: "Ok", $V: value$3499.text};
})($.$V)
case 'False':   return ((_$3513) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(equal(value$3499.kind)("string"));
});
  let as_boolean$3525 = ((value$3526) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$3531) => {
  return {$T: "Ok", $V: value$3526.value};
})($.$V)
case 'False':   return ((_$3540) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(equal(value$3526.kind)("boolean"));
});
  let field_int$3552 = ((fields$3553) => {
  return ((key$3554) => {
  return bind_ok$3394(find_field$3414(fields$3553)(key$3554))(as_integer$3471);
});
});
  let field_string$3564 = ((fields$3565) => {
  return ((key$3566) => {
  return bind_ok$3394(find_field$3414(fields$3565)(key$3566))(as_string$3498);
});
});
  let field_bool$3576 = ((fields$3577) => {
  return ((key$3578) => {
  return bind_ok$3394(find_field$3414(fields$3577)(key$3578))(as_boolean$3525);
});
});
  let decode_todo$3588 = ((value$3589) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$3594) => {
  return bind_ok$3394(field_int$3552(value$3589.fields)("id"))(((id$3605) => {
  return bind_ok$3394(field_string$3564(value$3589.fields)("title"))(((title$3616) => {
  return bind_ok$3394(field_bool$3576(value$3589.fields)("completed"))(((completed$3627) => {
  return {$T: "Ok", $V: ({id: id$3605, title: title$3616, completed: completed$3627})};
}));
}));
}));
})($.$V)
default:   return ((_$3643) => {
  return {$T: "Error", $V: ({})};
})($)}})(equal(value$3589.kind)("object"));
});
  let decode_todos$3654 = fix(((self$3657) => {
  return ((items$3658) => {
  return ((acc$3659) => {
  return (function($) { switch ($.$T) {
case 'Error':   return ((_$3664) => {
  return {$T: "Ok", $V: reverse_list$573(acc$3659)([])};
})($.$V)
case 'Ok':   return (($$3675) => {
  let head$3676 = $$3675.head;
  let tail$3680 = $$3675.tail;
  return (function($) { switch ($.$T) {
case 'Ok':   return ((entry$3688) => {
  return bind(self$3657(tail$3680), (($k55) => {
  return $k55([entry$3688, acc$3659]);
}));
})($.$V)
case 'Error':   return ((_$3701) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(decode_todo$3588(head$3676));
})($.$V)
}})(list_pop(items$3658));
});
});
}));
  let as_todos$3713 = ((value$3714) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$3719) => {
  return decode_todos$3654(value$3714.items)([]);
})($.$V)
default:   return ((_$3727) => {
  return {$T: "Error", $V: ({})};
})($)}})(equal(value$3714.kind)("array"));
});
  let field_todos$3738 = ((fields$3739) => {
  return ((key$3740) => {
  return bind_ok$3394(find_field$3414(fields$3739)(key$3740))(as_todos$3713);
});
});
  let decode_state$3750 = ((text$3751) => {
  return (function($) { switch ($.$T) {
case 'Error':   return ((_$3756) => {
  return {$T: "Error", $V: ({})};
})($.$V)
case 'Ok':   return (($$3763) => {
  let value$3764 = $$3763.value;
  let rest$3768 = $$3763.rest;
  return (function($) { switch ($.$T) {
case 'Ok':   return ((_$3776) => {
  return {$T: "Error", $V: ({})};
})($.$V)
case 'Error':   return ((_$3783) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$3788) => {
  return bind_ok$3394(field_todos$3738(value$3764.fields)("todos"))(((todos$3799) => {
  return bind_ok$3394(field_int$3552(value$3764.fields)("next_id"))(((next_id$3810) => {
  return bind_ok$3394(field_string$3564(value$3764.fields)("filter"))(((filter$3821) => {
  return {$T: "Ok", $V: ({todos: todos$3799, next_id: next_id$3810, filter: filter$3821})};
}));
}));
}));
})($.$V)
default:   return ((_$3837) => {
  return {$T: "Error", $V: ({})};
})($)}})(equal(value$3764.kind)("object"));
})($.$V)
}})(list_pop(skip_ws$1862(rest$3768)));
})($.$V)
}})(parse_value$3384(bytes_of$1822(text$3751)));
});
  let todos$3860 = ({empty_state: empty_state$0, add: (...args) => add$162(args[0])(args[1]), toggle: (...args) => toggle$229(args[0])(args[1]), toggle_all: toggle_all$309, edit: (...args) => edit$349(args[0])(args[1])(args[2]), remove: (...args) => remove$387(args[0])(args[1]), clear_completed: clear_completed$410, set_filter: (...args) => set_filter$442(args[0])(args[1]), visible: visible$450, active_count: active_count$1799, completed_count: completed_count$541, all_completed: all_completed_state$548, encode_state: encode_state$1746, decode_state: decode_state$3750});
  return todos$3860;
}));
export default run(program)
