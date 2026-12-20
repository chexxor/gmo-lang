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
let int_compare = (x) => (y) => {
  if (x < y) return {$T: "Lt", $V: {}}
  if (x > y) return {$T: "Gt", $V: {}}
  return {$T: "Eq", $V: {}}
};
let int_divide = (x) => (y) => y === 0 ? {$T: "Error", $V: {}} : {$T: "Ok", $V: Math.trunc(x / y)};
let int_multiply = (x) => (y) => {
  const result = x * y;
  if (!Number.isSafeInteger(result)) throw {eygBreak: {Unrepresentable: {builtin: "int_multiply", args: [x, y]}}};
  return result;
};
let string_append = (x) => (y) => x + y;
let string_from_binary = (x) => {
  try { return {$T: 'Ok', $V: new TextDecoder('utf-8', {fatal: true, ignoreBOM: true}).decode(x)}; }
  catch (_) { return {$T: 'Error', $V: {}}; }
};
let binary_from_integers = (items) => {
  const bytes = [];
  while (items.length) { bytes.push(items[0]); items = items[1]; }
  return new Uint8Array(bytes);
};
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
let hex_digits$610 = ["0", ["1", ["2", ["3", ["4", ["5", ["6", ["7", ["8", ["9", ["a", ["b", ["c", ["d", ["e", ["f", []]]]]]]]]]]]]]]]];
let hex_digit$676 = fix(((self$679) => {
  return ((index$680) => {
  return ((digits$681) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$686) => {
  let head$687 = $$686.head;
  let tail$691 = $$686.tail;
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$699) => {
  return head$687;
})($.$V)
default:   return ((_$701) => {
  return bind(self$679(int_subtract(index$680)(1)), (($k8) => {
  return $k8(tail$691);
}));
})($)}})(int_compare(index$680)(0));
})($.$V)
case 'Error':   return ((_$719) => {
  return "";
})($.$V)
}})(list_pop(digits$681));
});
});
}));
let program = bind(((byte$726) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$731) => {
  return "\\\"";
})($.$V)
default:   return ((_$733) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$738) => {
  return "\\\\";
})($.$V)
default:   return ((_$740) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$745) => {
  return "\\n";
})($.$V)
default:   return ((_$747) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$752) => {
  return "\\r";
})($.$V)
default:   return ((_$754) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$759) => {
  return "\\t";
})($.$V)
default:   return ((_$761) => {
  return (function($) { switch ($.$T) {
case 'Lt':   return ((_$766) => {
  let hi$767 = int_divide(byte$726)(16);
  return bind(int_multiply(hi$767), (($k9) => {
  return bind(int_subtract(byte$726)(bind($k9(16), (($k10) => {
  return $k10;
}))), ((lo$773) => {
  return bind(hex_digit$676(hi$767), (($k11) => {
  return bind(string_append(bind(string_append("\\u00")(bind($k11(hex_digits$610), (($k12) => {
  return $k12;
}))), (($k13) => {
  return $k13;
}))), (($k14) => {
  return $k14;
}))(hex_digit$676(lo$773)(hex_digits$610));
}));
}));
}));
})($.$V)
default:   return ((_$800) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((text$805) => {
  return text$805;
})($.$V)
case 'Error':   return ((_$810) => {
  return "";
})($.$V)
}})(string_from_binary(binary_from_integers([byte$726, []])));
})($)}})(int_compare(byte$726)(32));
})($)}})(int_compare(byte$726)(9));
})($)}})(int_compare(byte$726)(13));
})($)}})(int_compare(byte$726)(10));
})($)}})(int_compare(byte$726)(92));
})($)}})(int_compare(byte$726)(34));
}), ((escape_byte$725) => {
  let escape_text$852 = ((text$853) => {
  let bytes$854 = reverse_list$573(binary_fold(string_to_binary(text$853))([])(((byte$866) => {
  return ((acc$867) => {
  return [byte$866, acc$867];
});
})))([]);
  return list_fold(bytes$854)("")(((byte$880) => {
  return ((acc$881) => {
  return string_append(acc$881)(escape_byte$725(byte$880));
});
}));
});
  let encode_string$889 = ((text$890) => {
  return string_append(string_append("\"")(escape_text$852(text$890)))("\"");
});
  let encode_todo$902 = ((entry$903) => {
  let done$904 = (function($) { switch ($.$T) {
case 'True':   return ((_$909) => {
  return "true";
})($.$V)
case 'False':   return ((_$914) => {
  return "false";
})($.$V)
}})(entry$903.completed);
  return string_append(string_append(string_append(string_append(string_append("{\"id\":")(int_to_string(entry$903.id)))(",\"title\":"))(encode_string$889(entry$903.title)))(",\"completed\":"))(string_append(done$904)("}"));
});
  let join_strings$953 = fix(((self$956) => {
  return ((items$957) => {
  return ((acc$958) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$963) => {
  let head$964 = $$963.head;
  let tail$968 = $$963.tail;
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$976) => {
  return string_append(acc$958)(head$964);
})($.$V)
default:   return ((_$982) => {
  return bind(self$956(tail$968), (($k15) => {
  return $k15(string_append(acc$958)(string_append(head$964)(",")));
}));
})($)}})(int_compare(list_fold(tail$968)(0)(((entry$1005) => {
  return ((count$1006) => {
  return int_add(count$1006)(1);
});
})))(0));
})($.$V)
case 'Error':   return ((_$1016) => {
  return acc$958;
})($.$V)
}})(list_pop(items$957));
});
});
}));
  let encode_state$1022 = ((state$1023) => {
  let todos_json$1024 = join_strings$953(map_list$14(encode_todo$902)(state$1023.todos))("");
  let head$1036 = string_append(string_append("{\"todos\":[")(todos_json$1024))("],\"next_id\":");
  let with_id$1046 = string_append(head$1036)(int_to_string(state$1023.next_id));
  let with_filter$1056 = string_append(with_id$1046)(string_append(",\"filter\":")(encode_string$889(state$1023.filter)));
  return string_append(with_filter$1056)("}");
});
  let active_count$1075 = ((state$1076) => {
  return int_subtract(list_fold(state$1076.todos)(0)(((entry$1088) => {
  return ((count$1089) => {
  return int_add(count$1089)(1);
});
})))(completed_count$541(state$1076));
});
  let bytes_of$1098 = ((text$1099) => {
  return reverse_list$573(binary_fold(string_to_binary(text$1099))([])(((byte$1111) => {
  return ((acc$1112) => {
  return [byte$1111, acc$1112];
});
})))([]);
});
  let string_of_bytes$1119 = ((bytes$1120) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((text$1125) => {
  return text$1125;
})($.$V)
case 'Error':   return ((_$1130) => {
  return "";
})($.$V)
}})(string_from_binary(binary_from_integers(bytes$1120)));
});
  let skip_ws$1138 = fix(((self$1141) => {
  return ((bytes$1142) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$1147) => {
  let head$1148 = $$1147.head;
  let tail$1152 = $$1147.tail;
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$1160) => {
  return self$1141(tail$1152);
})($.$V)
case 'Lt':   return ((_$1167) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$1172) => {
  return self$1141(tail$1152);
})($.$V)
default:   return ((_$1176) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$1181) => {
  return self$1141(tail$1152);
})($.$V)
default:   return ((_$1185) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$1190) => {
  return self$1141(tail$1152);
})($.$V)
default:   return ((_$1194) => {
  return bytes$1142;
})($)}})(int_compare(head$1148)(13));
})($)}})(int_compare(head$1148)(10));
})($)}})(int_compare(head$1148)(9));
})($.$V)
default:   return ((_$1211) => {
  return bytes$1142;
})($)}})(int_compare(head$1148)(32));
})($.$V)
case 'Error':   return ((_$1221) => {
  return bytes$1142;
})($.$V)
}})(list_pop(bytes$1142));
});
}));
  let expect_byte$1227 = ((bytes$1228) => {
  return ((target$1229) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$1234) => {
  let head$1235 = $$1234.head;
  let tail$1239 = $$1234.tail;
  return (function($) { switch ($.$T) {
case 'True':   return ((_$1247) => {
  return {$T: "Ok", $V: tail$1239};
})($.$V)
case 'False':   return ((_$1254) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(equal(head$1235)(target$1229));
})($.$V)
case 'Error':   return ((_$1267) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(list_pop(skip_ws$1138(bytes$1228)));
});
});
  let expect_literal$1277 = fix(((self$1280) => {
  return ((word$1281) => {
  return ((bytes$1282) => {
  return (function($) { switch ($.$T) {
case 'Error':   return ((_$1287) => {
  return {$T: "Ok", $V: bytes$1282};
})($.$V)
case 'Ok':   return (($$1294) => {
  let expected$1295 = $$1294.head;
  let rest_word$1299 = $$1294.tail;
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$1307) => {
  let head$1308 = $$1307.head;
  let tail$1312 = $$1307.tail;
  return (function($) { switch ($.$T) {
case 'True':   return ((_$1320) => {
  return bind(self$1280(rest_word$1299), (($k16) => {
  return $k16(tail$1312);
}));
})($.$V)
case 'False':   return ((_$1329) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(equal(head$1308)(expected$1295));
})($.$V)
case 'Error':   return ((_$1342) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(list_pop(bytes$1282));
})($.$V)
}})(list_pop(word$1281));
});
});
}));
  let hex_value$1354 = ((byte$1355) => {
  return (function($) { switch ($.$T) {
case 'Lt':   return ((_$1360) => {
  return {$T: "Error", $V: ({})};
})($.$V)
case 'Gt':   return ((_$1367) => {
  return (function($) { switch ($.$T) {
case 'Gt':   return ((_$1372) => {
  return (function($) { switch ($.$T) {
case 'Lt':   return ((_$1377) => {
  return (function($) { switch ($.$T) {
case 'Lt':   return ((_$1382) => {
  return {$T: "Error", $V: ({})};
})($.$V)
case 'Gt':   return ((_$1389) => {
  return (function($) { switch ($.$T) {
case 'Gt':   return ((_$1394) => {
  return {$T: "Error", $V: ({})};
})($.$V)
default:   return ((_$1398) => {
  return {$T: "Ok", $V: int_subtract(byte$1355)(55)};
})($)}})(int_compare(byte$1355)(70));
})($.$V)
default:   return ((_$1411) => {
  return {$T: "Ok", $V: 10};
})($)}})(int_compare(byte$1355)(65));
})($.$V)
default:   return ((_$1420) => {
  return (function($) { switch ($.$T) {
case 'Gt':   return ((_$1425) => {
  return {$T: "Error", $V: ({})};
})($.$V)
default:   return ((_$1429) => {
  return {$T: "Ok", $V: int_subtract(byte$1355)(87)};
})($)}})(int_compare(byte$1355)(102));
})($)}})(int_compare(byte$1355)(97));
})($.$V)
default:   return ((_$1447) => {
  return {$T: "Ok", $V: int_subtract(byte$1355)(48)};
})($)}})(int_compare(byte$1355)(57));
})($.$V)
default:   return ((_$1460) => {
  return {$T: "Ok", $V: 0};
})($)}})(int_compare(byte$1355)(48));
});
  let parse_hex4$1469 = fix(((self$1472) => {
  return ((bytes$1473) => {
  return ((remaining$1474) => {
  return ((acc$1475) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$1480) => {
  return {$T: "Ok", $V: ({value: acc$1475, rest: bytes$1473})};
})($.$V)
default:   return ((_$1492) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$1497) => {
  let head$1498 = $$1497.head;
  let tail$1502 = $$1497.tail;
  return (function($) { switch ($.$T) {
case 'Ok':   return ((digit$1510) => {
  return bind(self$1472(tail$1502), (($k17) => {
  return bind($k17(int_subtract(remaining$1474)(1)), (($k18) => {
  return $k18;
}))(int_add(int_multiply(acc$1475)(16))(digit$1510));
}));
})($.$V)
case 'Error':   return ((_$1533) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(hex_value$1354(head$1498));
})($.$V)
case 'Error':   return ((_$1544) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(list_pop(bytes$1473));
})($)}})(int_compare(remaining$1474)(0));
});
});
});
}));
  let parse_string_body$1557 = fix(((self$1560) => {
  return ((bytes$1561) => {
  return ((acc$1562) => {
  return (function($) { switch ($.$T) {
case 'Error':   return ((_$1567) => {
  return {$T: "Error", $V: ({})};
})($.$V)
case 'Ok':   return (($$1574) => {
  let head$1575 = $$1574.head;
  let tail$1579 = $$1574.tail;
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$1587) => {
  return {$T: "Ok", $V: ({value: string_of_bytes$1119(reverse_list$573(acc$1562)([])), rest: tail$1579})};
})($.$V)
default:   return ((_$1605) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$1610) => {
  return (function($) { switch ($.$T) {
case 'Error':   return ((_$1615) => {
  return {$T: "Error", $V: ({})};
})($.$V)
case 'Ok':   return (($$1622) => {
  let esc$1623 = $$1622.head;
  let rest$1627 = $$1622.tail;
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$1635) => {
  return bind(self$1560(rest$1627), (($k19) => {
  return $k19([34, acc$1562]);
}));
})($.$V)
default:   return ((_$1645) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$1650) => {
  return bind(self$1560(rest$1627), (($k20) => {
  return $k20([92, acc$1562]);
}));
})($.$V)
default:   return ((_$1660) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$1665) => {
  return bind(self$1560(rest$1627), (($k21) => {
  return $k21([47, acc$1562]);
}));
})($.$V)
default:   return ((_$1675) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$1680) => {
  return bind(self$1560(rest$1627), (($k22) => {
  return $k22([10, acc$1562]);
}));
})($.$V)
default:   return ((_$1690) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$1695) => {
  return bind(self$1560(rest$1627), (($k23) => {
  return $k23([13, acc$1562]);
}));
})($.$V)
default:   return ((_$1705) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$1710) => {
  return bind(self$1560(rest$1627), (($k24) => {
  return $k24([9, acc$1562]);
}));
})($.$V)
default:   return ((_$1720) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$1725) => {
  return bind(parse_hex4$1469(rest$1627)(4), (($k26) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$1730) => {
  let code$1731 = $$1730.value;
  let after$1735 = $$1730.rest;
  return (function($) { switch ($.$T) {
case 'Lt':   return ((_$1743) => {
  return bind(self$1560(after$1735), (($k25) => {
  return $k25([code$1731, acc$1562]);
}));
})($.$V)
default:   return ((_$1753) => {
  return {$T: "Error", $V: ({})};
})($)}})(int_compare(code$1731)(256));
})($.$V)
case 'Error':   return ((_$1765) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})($k26(0));
}));
})($.$V)
default:   return ((_$1777) => {
  return {$T: "Error", $V: ({})};
})($)}})(int_compare(esc$1623)(117));
})($)}})(int_compare(esc$1623)(116));
})($)}})(int_compare(esc$1623)(114));
})($)}})(int_compare(esc$1623)(110));
})($)}})(int_compare(esc$1623)(47));
})($)}})(int_compare(esc$1623)(92));
})($)}})(int_compare(esc$1623)(34));
})($.$V)
}})(list_pop(tail$1579));
})($.$V)
default:   return ((_$1820) => {
  return bind(self$1560(tail$1579), (($k27) => {
  return $k27([head$1575, acc$1562]);
}));
})($)}})(int_compare(head$1575)(92));
})($)}})(int_compare(head$1575)(34));
})($.$V)
}})(list_pop(bytes$1561));
});
});
}));
  let parse_string$1844 = ((bytes$1845) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$1850) => {
  let head$1851 = $$1850.head;
  let tail$1855 = $$1850.tail;
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$1863) => {
  return parse_string_body$1557(tail$1855)([]);
})($.$V)
default:   return ((_$1869) => {
  return {$T: "Error", $V: ({})};
})($)}})(int_compare(head$1851)(34));
})($.$V)
case 'Error':   return ((_$1881) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(list_pop(bytes$1845));
});
  let neg_if$1889 = ((negative$1890) => {
  return ((acc$1891) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$1896) => {
  return int_subtract(0)(acc$1891);
})($.$V)
case 'False':   return ((_$1905) => {
  return acc$1891;
})($.$V)
}})(negative$1890);
});
});
  let parse_number$1909 = fix(((self$1912) => {
  return ((bytes$1913) => {
  return ((negative$1914) => {
  return ((acc$1915) => {
  return ((seen$1916) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$1921) => {
  let head$1922 = $$1921.head;
  let tail$1926 = $$1921.tail;
  return (function($) { switch ($.$T) {
case 'Lt':   return ((_$1934) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$1939) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$1944) => {
  return {$T: "Error", $V: ({})};
})($.$V)
case 'False':   return ((_$1951) => {
  return bind(self$1912(tail$1926), (($k28) => {
  return bind(bind($k28({$T: "True", $V: ({})}), (($k29) => {
  return $k29;
}))(acc$1915), (($k30) => {
  return $k30;
}))({$T: "True", $V: ({})});
}));
})($.$V)
}})(seen$1916);
})($.$V)
default:   return ((_$1967) => {
  return {$T: "Ok", $V: ({value: neg_if$1889(negative$1914)(acc$1915), rest: bytes$1913})};
})($)}})(int_compare(head$1922)(45));
})($.$V)
case 'Gt':   return ((_$1991) => {
  return (function($) { switch ($.$T) {
case 'Gt':   return ((_$1996) => {
  return {$T: "Ok", $V: ({value: neg_if$1889(negative$1914)(acc$1915), rest: bytes$1913})};
})($.$V)
default:   return ((_$2012) => {
  return bind(self$1912(tail$1926), (($k31) => {
  return bind(bind($k31(negative$1914), (($k32) => {
  return $k32;
}))(int_add(int_multiply(acc$1915)(10))(int_subtract(head$1922)(48))), (($k33) => {
  return $k33;
}))({$T: "True", $V: ({})});
}));
})($)}})(int_compare(head$1922)(57));
})($.$V)
default:   return ((_$2041) => {
  return bind(self$1912(tail$1926), (($k34) => {
  return bind(bind($k34(negative$1914), (($k35) => {
  return $k35;
}))(int_add(int_multiply(acc$1915)(10))(int_subtract(head$1922)(48))), (($k36) => {
  return $k36;
}))({$T: "True", $V: ({})});
}));
})($)}})(int_compare(head$1922)(48));
})($.$V)
case 'Error':   return ((_$2073) => {
  return {$T: "Ok", $V: ({value: neg_if$1889(negative$1914)(acc$1915), rest: bytes$1913})};
})($.$V)
}})(list_pop(bytes$1913));
});
});
});
});
}));
  let parse_array_dispatch$2093 = fix(((self$2096) => {
  return ((parse$2097) => {
  return ((bytes$2098) => {
  return ((acc$2099) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((after$2104) => {
  return {$T: "Ok", $V: ({value: reverse_list$573(acc$2099)([]), rest: after$2104})};
})($.$V)
case 'Error':   return ((_$2123) => {
  return bind(parse$2097(bytes$2098), (($k39) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$2128) => {
  let item$2129 = $$2128.value;
  let after$2133 = $$2128.rest;
  return (function($) { switch ($.$T) {
case 'Ok':   return ((rest$2141) => {
  return bind(self$2096(parse$2097), (($k37) => {
  return bind($k37(rest$2141), (($k38) => {
  return $k38;
}))([item$2129, acc$2099]);
}));
})($.$V)
case 'Error':   return ((_$2156) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((closed$2161) => {
  return {$T: "Ok", $V: ({value: reverse_list$573([item$2129, acc$2099])([]), rest: closed$2161})};
})($.$V)
case 'Error':   return ((_$2184) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(expect_byte$1227(after$2133)(93));
})($.$V)
}})(expect_byte$1227(after$2133)(44));
})($.$V)
case 'Error':   return ((_$2203) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})($k39);
}));
})($.$V)
}})(expect_byte$1227(bytes$2098)(93));
});
});
});
}));
  let parse_object_dispatch$2217 = fix(((self$2220) => {
  return ((parse$2221) => {
  return ((bytes$2222) => {
  return ((acc$2223) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((after$2228) => {
  return {$T: "Ok", $V: ({value: reverse_list$573(acc$2223)([]), rest: after$2228})};
})($.$V)
case 'Error':   return ((_$2247) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$2252) => {
  let key$2253 = $$2252.value;
  let after_key$2257 = $$2252.rest;
  return (function($) { switch ($.$T) {
case 'Ok':   return ((rest$2265) => {
  return bind(parse$2221(rest$2265), (($k42) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$2270) => {
  let field_value$2271 = $$2270.value;
  let after_value$2275 = $$2270.rest;
  return (function($) { switch ($.$T) {
case 'Ok':   return ((rest$2283) => {
  return bind(self$2220(parse$2221), (($k40) => {
  return bind($k40(rest$2283), (($k41) => {
  return $k41;
}))([({key: key$2253, value: field_value$2271}), acc$2223]);
}));
})($.$V)
case 'Error':   return ((_$2306) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((closed$2311) => {
  return {$T: "Ok", $V: ({value: reverse_list$573([({key: key$2253, value: field_value$2271}), acc$2223])([]), rest: closed$2311})};
})($.$V)
case 'Error':   return ((_$2342) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(expect_byte$1227(after_value$2275)(125));
})($.$V)
}})(expect_byte$1227(after_value$2275)(44));
})($.$V)
case 'Error':   return ((_$2361) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})($k42);
}));
})($.$V)
case 'Error':   return ((_$2372) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(expect_byte$1227(after_key$2257)(58));
})($.$V)
case 'Error':   return ((_$2385) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(parse_string$1844(skip_ws$1138(bytes$2222)));
})($.$V)
}})(expect_byte$1227(bytes$2222)(125));
});
});
});
}));
  let wrap_number$2401 = ((bytes$2402) => {
  return bind(parse_number$1909(bytes$2402)({$T: "False", $V: ({})}), (($k43) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$2407) => {
  let number$2408 = $$2407.value;
  let after$2412 = $$2407.rest;
  return {$T: "Ok", $V: ({value: ({kind: "integer", value: number$2408}), rest: after$2412})};
})($.$V)
case 'Error':   return ((_$2438) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(bind($k43(0), (($k44) => {
  return $k44;
}))({$T: "False", $V: ({})}));
}));
});
  return bind(((parse$2457) => {
  return ((bytes$2458) => {
  let rest$2459 = skip_ws$1138(bytes$2458);
  return (function($) { switch ($.$T) {
case 'Error':   return ((_$2467) => {
  return {$T: "Error", $V: ({})};
})($.$V)
case 'Ok':   return (($$2474) => {
  let head$2475 = $$2474.head;
  let tail$2479 = $$2474.tail;
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$2487) => {
  return bind(parse_object_dispatch$2217(parse$2457), (($k45) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$2492) => {
  let fields$2493 = $$2492.value;
  let after$2497 = $$2492.rest;
  return {$T: "Ok", $V: ({value: ({kind: "object", fields: fields$2493}), rest: after$2497})};
})($.$V)
case 'Error':   return ((_$2523) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(bind($k45(tail$2479), (($k46) => {
  return $k46;
}))([]));
}));
})($.$V)
default:   return ((_$2535) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$2540) => {
  return bind(parse_array_dispatch$2093(parse$2457), (($k47) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$2545) => {
  let items$2546 = $$2545.value;
  let after$2550 = $$2545.rest;
  return {$T: "Ok", $V: ({value: ({kind: "array", items: items$2546}), rest: after$2550})};
})($.$V)
case 'Error':   return ((_$2576) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(bind($k47(tail$2479), (($k48) => {
  return $k48;
}))([]));
}));
})($.$V)
default:   return ((_$2588) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$2593) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$2598) => {
  let text$2599 = $$2598.value;
  let after$2603 = $$2598.rest;
  return {$T: "Ok", $V: ({value: ({kind: "string", text: text$2599}), rest: after$2603})};
})($.$V)
case 'Error':   return ((_$2629) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(parse_string$1844(rest$2459));
})($.$V)
default:   return ((_$2637) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$2642) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((after$2647) => {
  return {$T: "Ok", $V: ({value: ({kind: "boolean", value: {$T: "True", $V: ({})}}), rest: after$2647})};
})($.$V)
case 'Error':   return ((_$2672) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(expect_literal$1277(bytes_of$1098("true"))(rest$2459));
})($.$V)
default:   return ((_$2684) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$2689) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((after$2694) => {
  return {$T: "Ok", $V: ({value: ({kind: "boolean", value: {$T: "False", $V: ({})}}), rest: after$2694})};
})($.$V)
case 'Error':   return ((_$2719) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(expect_literal$1277(bytes_of$1098("false"))(rest$2459));
})($.$V)
default:   return ((_$2731) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$2736) => {
  return wrap_number$2401(rest$2459);
})($.$V)
default:   return ((_$2740) => {
  return (function($) { switch ($.$T) {
case 'Lt':   return ((_$2745) => {
  return {$T: "Error", $V: ({})};
})($.$V)
case 'Gt':   return ((_$2752) => {
  return (function($) { switch ($.$T) {
case 'Gt':   return ((_$2757) => {
  return {$T: "Error", $V: ({})};
})($.$V)
default:   return ((_$2761) => {
  return wrap_number$2401(rest$2459);
})($)}})(int_compare(head$2475)(57));
})($.$V)
default:   return ((_$2770) => {
  return wrap_number$2401(rest$2459);
})($)}})(int_compare(head$2475)(48));
})($)}})(int_compare(head$2475)(45));
})($)}})(int_compare(head$2475)(102));
})($)}})(int_compare(head$2475)(116));
})($)}})(int_compare(head$2475)(34));
})($)}})(int_compare(head$2475)(91));
})($)}})(int_compare(head$2475)(123));
})($.$V)
}})(list_pop(rest$2459));
});
}), ((parse_value_dispatch$2456) => {
  let parse_value$2813 = fix(((self$2816) => {
  return ((bytes$2817) => {
  return parse_value_dispatch$2456(self$2816)(bytes$2817);
});
}));
  let find_field$2823 = fix(((self$2826) => {
  return ((fields$2827) => {
  return ((key$2828) => {
  return (function($) { switch ($.$T) {
case 'Error':   return ((_$2833) => {
  return {$T: "Error", $V: ({})};
})($.$V)
case 'Ok':   return (($$2840) => {
  let head$2841 = $$2840.head;
  let tail$2845 = $$2840.tail;
  return (function($) { switch ($.$T) {
case 'True':   return ((_$2853) => {
  return {$T: "Ok", $V: head$2841.value};
})($.$V)
case 'False':   return ((_$2862) => {
  return bind(self$2826(tail$2845), (($k49) => {
  return $k49(key$2828);
}));
})($.$V)
}})(equal(head$2841.key)(key$2828));
})($.$V)
}})(list_pop(fields$2827));
});
});
}));
  let as_integer$2880 = ((value$2881) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$2886) => {
  return {$T: "Ok", $V: value$2881.value};
})($.$V)
case 'False':   return ((_$2895) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(equal(value$2881.kind)("integer"));
});
  let as_string$2907 = ((value$2908) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$2913) => {
  return {$T: "Ok", $V: value$2908.text};
})($.$V)
case 'False':   return ((_$2922) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(equal(value$2908.kind)("string"));
});
  let as_boolean$2934 = ((value$2935) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$2940) => {
  return {$T: "Ok", $V: value$2935.value};
})($.$V)
case 'False':   return ((_$2949) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(equal(value$2935.kind)("boolean"));
});
  let decode_todo$2961 = ((value$2962) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$2967) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((id_value$2972) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((id$2977) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((title_value$2982) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((title$2987) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((done_value$2992) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((completed$2997) => {
  return {$T: "Ok", $V: ({id: id$2977, title: title$2987, completed: completed$2997})};
})($.$V)
case 'Error':   return ((_$3016) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(as_boolean$2934(done_value$2992));
})($.$V)
case 'Error':   return ((_$3027) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(find_field$2823(value$2962.fields)("completed"));
})($.$V)
case 'Error':   return ((_$3042) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(as_string$2907(title_value$2982));
})($.$V)
case 'Error':   return ((_$3053) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(find_field$2823(value$2962.fields)("title"));
})($.$V)
case 'Error':   return ((_$3068) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(as_integer$2880(id_value$2972));
})($.$V)
case 'Error':   return ((_$3079) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(find_field$2823(value$2962.fields)("id"));
})($.$V)
default:   return ((_$3091) => {
  return {$T: "Error", $V: ({})};
})($)}})(equal(value$2962.kind)("object"));
});
  let decode_todos$3102 = fix(((self$3105) => {
  return ((items$3106) => {
  return ((acc$3107) => {
  return (function($) { switch ($.$T) {
case 'Error':   return ((_$3112) => {
  return {$T: "Ok", $V: reverse_list$573(acc$3107)([])};
})($.$V)
case 'Ok':   return (($$3123) => {
  let head$3124 = $$3123.head;
  let tail$3128 = $$3123.tail;
  return (function($) { switch ($.$T) {
case 'Ok':   return ((entry$3136) => {
  return bind(self$3105(tail$3128), (($k50) => {
  return $k50([entry$3136, acc$3107]);
}));
})($.$V)
case 'Error':   return ((_$3149) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(decode_todo$2961(head$3124));
})($.$V)
}})(list_pop(items$3106));
});
});
}));
  let decode_state$3161 = ((text$3162) => {
  return (function($) { switch ($.$T) {
case 'Error':   return ((_$3167) => {
  return {$T: "Error", $V: ({})};
})($.$V)
case 'Ok':   return (($$3174) => {
  let value$3175 = $$3174.value;
  let rest$3179 = $$3174.rest;
  return (function($) { switch ($.$T) {
case 'Ok':   return ((_$3187) => {
  return {$T: "Error", $V: ({})};
})($.$V)
case 'Error':   return ((_$3194) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$3199) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((todos_value$3204) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$3209) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((todos$3214) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((next_value$3219) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((next_id$3224) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((filter_value$3229) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((filter$3234) => {
  return {$T: "Ok", $V: ({todos: todos$3214, next_id: next_id$3224, filter: filter$3234})};
})($.$V)
case 'Error':   return ((_$3253) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(as_string$2907(filter_value$3229));
})($.$V)
case 'Error':   return ((_$3264) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(find_field$2823(value$3175.fields)("filter"));
})($.$V)
case 'Error':   return ((_$3279) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(as_integer$2880(next_value$3219));
})($.$V)
case 'Error':   return ((_$3290) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(find_field$2823(value$3175.fields)("next_id"));
})($.$V)
case 'Error':   return ((_$3305) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(decode_todos$3102(todos_value$3204.items)([]));
})($.$V)
default:   return ((_$3317) => {
  return {$T: "Error", $V: ({})};
})($)}})(equal(todos_value$3204.kind)("array"));
})($.$V)
case 'Error':   return ((_$3331) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(find_field$2823(value$3175.fields)("todos"));
})($.$V)
default:   return ((_$3343) => {
  return {$T: "Error", $V: ({})};
})($)}})(equal(value$3175.kind)("object"));
})($.$V)
}})(list_pop(skip_ws$1138(rest$3179)));
})($.$V)
}})(parse_value$2813(bytes_of$1098(text$3162)));
});
  let todos$3366 = ({empty_state: empty_state$0, add: (...args) => add$162(args[0])(args[1]), toggle: (...args) => toggle$229(args[0])(args[1]), toggle_all: toggle_all$309, edit: (...args) => edit$349(args[0])(args[1])(args[2]), remove: (...args) => remove$387(args[0])(args[1]), clear_completed: clear_completed$410, set_filter: (...args) => set_filter$442(args[0])(args[1]), visible: visible$450, active_count: active_count$1075, completed_count: completed_count$541, all_completed: all_completed_state$548, encode_state: encode_state$1022, decode_state: decode_state$3161});
  return todos$3366;
}));
}));
export default run(program)
