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
let int_compare = (x) => (y) => {
  if (x < y) return {$T: "Lt", $V: {}}
  if (x > y) return {$T: "Gt", $V: {}}
  return {$T: "Eq", $V: {}}
};
let int_divide = (x) => (y) => y === 0 ? {$T: "Error", $V: {}} : {$T: "Ok", $V: Math.trunc(x / y)};
let int_multiply = (x) => (y) => x * y;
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
  return all_completed$264(state$549.todos);
});
let reverse_list$555 = fix(((self$558) => {
  return ((xs$559) => {
  return ((acc$560) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$565) => {
  let head$566 = $$565.head;
  let tail$570 = $$565.tail;
  return bind(self$558(tail$570), (($k7) => {
  return $k7([head$566, acc$560]);
}));
})($.$V)
case 'Error':   return ((_$586) => {
  return acc$560;
})($.$V)
}})(list_pop(xs$559));
});
});
}));
let hex_digits$592 = ["0", ["1", ["2", ["3", ["4", ["5", ["6", ["7", ["8", ["9", ["a", ["b", ["c", ["d", ["e", ["f", []]]]]]]]]]]]]]]]];
let hex_digit$658 = fix(((self$661) => {
  return ((index$662) => {
  return ((digits$663) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$668) => {
  let head$669 = $$668.head;
  let tail$673 = $$668.tail;
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$681) => {
  return head$669;
})($.$V)
default:   return ((_$683) => {
  return bind(self$661(int_subtract(index$662)(1)), (($k8) => {
  return $k8(tail$673);
}));
})($)}})(int_compare(index$662)(0));
})($.$V)
case 'Error':   return ((_$701) => {
  return "";
})($.$V)
}})(list_pop(digits$663));
});
});
}));
let escape_byte$707 = ((byte$708) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$713) => {
  return "\\\"";
})($.$V)
default:   return ((_$715) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$720) => {
  return "\\\\";
})($.$V)
default:   return ((_$722) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$727) => {
  return "\\n";
})($.$V)
default:   return ((_$729) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$734) => {
  return "\\r";
})($.$V)
default:   return ((_$736) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$741) => {
  return "\\t";
})($.$V)
default:   return ((_$743) => {
  return (function($) { switch ($.$T) {
case 'Lt':   return ((_$748) => {
  let hi$749 = int_divide(byte$708)(16);
  let lo$755 = int_subtract(byte$708)(int_multiply(hi$749)(16));
  return string_append(string_append("\\u00")(hex_digit$658(hi$749)(hex_digits$592)))(hex_digit$658(lo$755)(hex_digits$592));
})($.$V)
default:   return ((_$782) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((text$787) => {
  return text$787;
})($.$V)
case 'Error':   return ((_$792) => {
  return "";
})($.$V)
}})(string_from_binary(binary_from_integers([byte$708, []])));
})($)}})(int_compare(byte$708)(32));
})($)}})(int_compare(byte$708)(9));
})($)}})(int_compare(byte$708)(13));
})($)}})(int_compare(byte$708)(10));
})($)}})(int_compare(byte$708)(92));
})($)}})(int_compare(byte$708)(34));
});
let escape_text$834 = ((text$835) => {
  let bytes$836 = reverse_list$555(binary_fold(string_to_binary(text$835))([])(((byte$848) => {
  return ((acc$849) => {
  return [byte$848, acc$849];
});
})))([]);
  return list_fold(bytes$836)("")(((byte$862) => {
  return ((acc$863) => {
  return string_append(acc$863)(escape_byte$707(byte$862));
});
}));
});
let encode_string$871 = ((text$872) => {
  return string_append(string_append("\"")(escape_text$834(text$872)))("\"");
});
let encode_todo$884 = ((entry$885) => {
  let done$886 = (function($) { switch ($.$T) {
case 'True':   return ((_$891) => {
  return "true";
})($.$V)
case 'False':   return ((_$896) => {
  return "false";
})($.$V)
}})(entry$885.completed);
  return string_append(string_append(string_append(string_append(string_append("{\"id\":")(int_to_string(entry$885.id)))(",\"title\":"))(encode_string$871(entry$885.title)))(",\"completed\":"))(string_append(done$886)("}"));
});
let join_strings$935 = fix(((self$938) => {
  return ((items$939) => {
  return ((acc$940) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$945) => {
  let head$946 = $$945.head;
  let tail$950 = $$945.tail;
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$958) => {
  return string_append(acc$940)(head$946);
})($.$V)
default:   return ((_$964) => {
  return bind(self$938(tail$950), (($k9) => {
  return $k9(string_append(acc$940)(string_append(head$946)(",")));
}));
})($)}})(int_compare(list_fold(tail$950)(0)(((entry$987) => {
  return ((count$988) => {
  return int_add(count$988)(1);
});
})))(0));
})($.$V)
case 'Error':   return ((_$998) => {
  return acc$940;
})($.$V)
}})(list_pop(items$939));
});
});
}));
let encode_state$1004 = ((state$1005) => {
  let todos_json$1006 = join_strings$935(map_list$14(encode_todo$884)(state$1005.todos))("");
  let head$1018 = string_append(string_append("{\"todos\":[")(todos_json$1006))("],\"next_id\":");
  let with_id$1028 = string_append(head$1018)(int_to_string(state$1005.next_id));
  let with_filter$1038 = string_append(with_id$1028)(string_append(",\"filter\":")(encode_string$871(state$1005.filter)));
  return string_append(with_filter$1038)("}");
});
let active_count$1057 = ((state$1058) => {
  return int_subtract(list_fold(state$1058.todos)(0)(((entry$1070) => {
  return ((count$1071) => {
  return int_add(count$1071)(1);
});
})))(completed_count$541(state$1058));
});
let bytes_of$1080 = ((text$1081) => {
  return reverse_list$555(binary_fold(string_to_binary(text$1081))([])(((byte$1093) => {
  return ((acc$1094) => {
  return [byte$1093, acc$1094];
});
})))([]);
});
let string_of_bytes$1101 = ((bytes$1102) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((text$1107) => {
  return text$1107;
})($.$V)
case 'Error':   return ((_$1112) => {
  return "";
})($.$V)
}})(string_from_binary(binary_from_integers(bytes$1102)));
});
let skip_ws$1120 = fix(((self$1123) => {
  return ((bytes$1124) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$1129) => {
  let head$1130 = $$1129.head;
  let tail$1134 = $$1129.tail;
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$1142) => {
  return self$1123(tail$1134);
})($.$V)
case 'Lt':   return ((_$1149) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$1154) => {
  return self$1123(tail$1134);
})($.$V)
default:   return ((_$1158) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$1163) => {
  return self$1123(tail$1134);
})($.$V)
default:   return ((_$1167) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$1172) => {
  return self$1123(tail$1134);
})($.$V)
default:   return ((_$1176) => {
  return bytes$1124;
})($)}})(int_compare(head$1130)(13));
})($)}})(int_compare(head$1130)(10));
})($)}})(int_compare(head$1130)(9));
})($.$V)
default:   return ((_$1193) => {
  return bytes$1124;
})($)}})(int_compare(head$1130)(32));
})($.$V)
case 'Error':   return ((_$1203) => {
  return bytes$1124;
})($.$V)
}})(list_pop(bytes$1124));
});
}));
let expect_byte$1209 = ((bytes$1210) => {
  return ((target$1211) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$1216) => {
  let head$1217 = $$1216.head;
  let tail$1221 = $$1216.tail;
  return (function($) { switch ($.$T) {
case 'True':   return ((_$1229) => {
  return {$T: "Ok", $V: tail$1221};
})($.$V)
case 'False':   return ((_$1236) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(equal(head$1217)(target$1211));
})($.$V)
case 'Error':   return ((_$1249) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(list_pop(skip_ws$1120(bytes$1210)));
});
});
let expect_literal$1259 = fix(((self$1262) => {
  return ((word$1263) => {
  return ((bytes$1264) => {
  return (function($) { switch ($.$T) {
case 'Error':   return ((_$1269) => {
  return {$T: "Ok", $V: bytes$1264};
})($.$V)
case 'Ok':   return (($$1276) => {
  let expected$1277 = $$1276.expected;
  let rest_word$1281 = $$1276.rest_word;
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$1289) => {
  let head$1290 = $$1289.head;
  let tail$1294 = $$1289.tail;
  return (function($) { switch ($.$T) {
case 'True':   return ((_$1302) => {
  return bind(self$1262(rest_word$1281), (($k10) => {
  return $k10(tail$1294);
}));
})($.$V)
case 'False':   return ((_$1311) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(equal(head$1290)(expected$1277));
})($.$V)
case 'Error':   return ((_$1324) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(list_pop(bytes$1264));
})($.$V)
}})(list_pop(word$1263));
});
});
}));
let hex_value$1336 = ((byte$1337) => {
  return (function($) { switch ($.$T) {
case 'Lt':   return ((_$1342) => {
  return {$T: "Error", $V: ({})};
})($.$V)
case 'Gt':   return ((_$1349) => {
  return (function($) { switch ($.$T) {
case 'Gt':   return ((_$1354) => {
  return (function($) { switch ($.$T) {
case 'Lt':   return ((_$1359) => {
  return (function($) { switch ($.$T) {
case 'Lt':   return ((_$1364) => {
  return {$T: "Error", $V: ({})};
})($.$V)
case 'Gt':   return ((_$1371) => {
  return (function($) { switch ($.$T) {
case 'Gt':   return ((_$1376) => {
  return {$T: "Error", $V: ({})};
})($.$V)
default:   return ((_$1380) => {
  return {$T: "Ok", $V: int_subtract(byte$1337)(55)};
})($)}})(int_compare(byte$1337)(70));
})($.$V)
default:   return ((_$1393) => {
  return {$T: "Ok", $V: 10};
})($)}})(int_compare(byte$1337)(65));
})($.$V)
default:   return ((_$1402) => {
  return (function($) { switch ($.$T) {
case 'Gt':   return ((_$1407) => {
  return {$T: "Error", $V: ({})};
})($.$V)
default:   return ((_$1411) => {
  return {$T: "Ok", $V: int_subtract(byte$1337)(87)};
})($)}})(int_compare(byte$1337)(102));
})($)}})(int_compare(byte$1337)(97));
})($.$V)
default:   return ((_$1429) => {
  return {$T: "Ok", $V: int_subtract(byte$1337)(48)};
})($)}})(int_compare(byte$1337)(57));
})($.$V)
default:   return ((_$1442) => {
  return {$T: "Ok", $V: 0};
})($)}})(int_compare(byte$1337)(48));
});
let parse_hex4$1451 = fix(((self$1454) => {
  return ((bytes$1455) => {
  return ((remaining$1456) => {
  return ((acc$1457) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$1462) => {
  return {$T: "Ok", $V: ({value: acc$1457, rest: bytes$1455})};
})($.$V)
default:   return ((_$1474) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$1479) => {
  let head$1480 = $$1479.head;
  let tail$1484 = $$1479.tail;
  return (function($) { switch ($.$T) {
case 'Ok':   return ((digit$1492) => {
  return bind(self$1454(tail$1484), (($k11) => {
  return bind($k11(int_subtract(remaining$1456)(1)), (($k12) => {
  return $k12;
}))(int_add(int_multiply(acc$1457)(16))(digit$1492));
}));
})($.$V)
case 'Error':   return ((_$1515) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(hex_value$1336(head$1480));
})($.$V)
case 'Error':   return ((_$1526) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(list_pop(bytes$1455));
})($)}})(int_compare(remaining$1456)(0));
});
});
});
}));
let parse_string_body$1539 = fix(((self$1542) => {
  return ((bytes$1543) => {
  return ((acc$1544) => {
  return (function($) { switch ($.$T) {
case 'Error':   return ((_$1549) => {
  return {$T: "Error", $V: ({})};
})($.$V)
case 'Ok':   return (($$1556) => {
  let head$1557 = $$1556.head;
  let tail$1561 = $$1556.tail;
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$1569) => {
  return {$T: "Ok", $V: ({value: string_of_bytes$1101(reverse_list$555(acc$1544)([])), rest: tail$1561})};
})($.$V)
default:   return ((_$1587) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$1592) => {
  return (function($) { switch ($.$T) {
case 'Error':   return ((_$1597) => {
  return {$T: "Error", $V: ({})};
})($.$V)
case 'Ok':   return (($$1604) => {
  let esc$1605 = $$1604.esc;
  let rest$1609 = $$1604.rest;
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$1617) => {
  return bind(self$1542(rest$1609), (($k13) => {
  return $k13([34, acc$1544]);
}));
})($.$V)
default:   return ((_$1627) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$1632) => {
  return bind(self$1542(rest$1609), (($k14) => {
  return $k14([92, acc$1544]);
}));
})($.$V)
default:   return ((_$1642) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$1647) => {
  return bind(self$1542(rest$1609), (($k15) => {
  return $k15([47, acc$1544]);
}));
})($.$V)
default:   return ((_$1657) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$1662) => {
  return bind(self$1542(rest$1609), (($k16) => {
  return $k16([10, acc$1544]);
}));
})($.$V)
default:   return ((_$1672) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$1677) => {
  return bind(self$1542(rest$1609), (($k17) => {
  return $k17([13, acc$1544]);
}));
})($.$V)
default:   return ((_$1687) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$1692) => {
  return bind(self$1542(rest$1609), (($k18) => {
  return $k18([9, acc$1544]);
}));
})($.$V)
default:   return ((_$1702) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$1707) => {
  return bind(parse_hex4$1451(rest$1609)(4), (($k20) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$1712) => {
  let code$1713 = $$1712.value;
  let after$1717 = $$1712.rest;
  return (function($) { switch ($.$T) {
case 'Lt':   return ((_$1725) => {
  return bind(self$1542(after$1717), (($k19) => {
  return $k19([code$1713, acc$1544]);
}));
})($.$V)
default:   return ((_$1735) => {
  return {$T: "Error", $V: ({})};
})($)}})(int_compare(code$1713)(256));
})($.$V)
case 'Error':   return ((_$1747) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})($k20(0));
}));
})($.$V)
default:   return ((_$1759) => {
  return {$T: "Error", $V: ({})};
})($)}})(int_compare(esc$1605)(117));
})($)}})(int_compare(esc$1605)(116));
})($)}})(int_compare(esc$1605)(114));
})($)}})(int_compare(esc$1605)(110));
})($)}})(int_compare(esc$1605)(47));
})($)}})(int_compare(esc$1605)(92));
})($)}})(int_compare(esc$1605)(34));
})($.$V)
}})(list_pop(tail$1561));
})($.$V)
default:   return ((_$1802) => {
  return bind(self$1542(tail$1561), (($k21) => {
  return $k21([head$1557, acc$1544]);
}));
})($)}})(int_compare(head$1557)(92));
})($)}})(int_compare(head$1557)(34));
})($.$V)
}})(list_pop(bytes$1543));
});
});
}));
let parse_string$1826 = ((bytes$1827) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$1832) => {
  let head$1833 = $$1832.head;
  let tail$1837 = $$1832.tail;
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$1845) => {
  return parse_string_body$1539(tail$1837)([]);
})($.$V)
default:   return ((_$1851) => {
  return {$T: "Error", $V: ({})};
})($)}})(int_compare(head$1833)(34));
})($.$V)
case 'Error':   return ((_$1863) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(list_pop(bytes$1827));
});
let neg_if$1871 = ((negative$1872) => {
  return ((acc$1873) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$1878) => {
  return int_subtract(0)(acc$1873);
})($.$V)
case 'False':   return ((_$1887) => {
  return acc$1873;
})($.$V)
}})(negative$1872);
});
});
let parse_number$1891 = fix(((self$1894) => {
  return ((bytes$1895) => {
  return ((negative$1896) => {
  return ((acc$1897) => {
  return ((seen$1898) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$1903) => {
  let head$1904 = $$1903.head;
  let tail$1908 = $$1903.tail;
  return (function($) { switch ($.$T) {
case 'Lt':   return ((_$1916) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$1921) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$1926) => {
  return {$T: "Error", $V: ({})};
})($.$V)
case 'False':   return ((_$1933) => {
  return bind(self$1894(tail$1908), (($k22) => {
  return bind(bind($k22({$T: "True", $V: ({})}), (($k23) => {
  return $k23;
}))(acc$1897), (($k24) => {
  return $k24;
}))({$T: "True", $V: ({})});
}));
})($.$V)
}})(seen$1898);
})($.$V)
default:   return ((_$1949) => {
  return {$T: "Ok", $V: ({value: neg_if$1871(negative$1896)(acc$1897), rest: bytes$1895})};
})($)}})(int_compare(head$1904)(45));
})($.$V)
case 'Gt':   return ((_$1973) => {
  return (function($) { switch ($.$T) {
case 'Gt':   return ((_$1978) => {
  return {$T: "Ok", $V: ({value: neg_if$1871(negative$1896)(acc$1897), rest: bytes$1895})};
})($.$V)
default:   return ((_$1994) => {
  return bind(self$1894(tail$1908), (($k25) => {
  return bind(bind($k25(negative$1896), (($k26) => {
  return $k26;
}))(int_add(int_multiply(acc$1897)(10))(int_subtract(head$1904)(48))), (($k27) => {
  return $k27;
}))({$T: "True", $V: ({})});
}));
})($)}})(int_compare(head$1904)(57));
})($.$V)
default:   return ((_$2023) => {
  return bind(self$1894(tail$1908), (($k28) => {
  return bind(bind($k28(negative$1896), (($k29) => {
  return $k29;
}))(int_add(int_multiply(acc$1897)(10))(int_subtract(head$1904)(48))), (($k30) => {
  return $k30;
}))({$T: "True", $V: ({})});
}));
})($)}})(int_compare(head$1904)(48));
})($.$V)
case 'Error':   return ((_$2055) => {
  return {$T: "Ok", $V: ({value: neg_if$1871(negative$1896)(acc$1897), rest: bytes$1895})};
})($.$V)
}})(list_pop(bytes$1895));
});
});
});
});
}));
let parse_array_dispatch$2075 = fix(((self$2078) => {
  return ((parse$2079) => {
  return ((bytes$2080) => {
  return ((acc$2081) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((after$2086) => {
  return {$T: "Ok", $V: ({value: reverse_list$555(acc$2081)([]), rest: after$2086})};
})($.$V)
case 'Error':   return ((_$2105) => {
  return bind(parse$2079(bytes$2080), (($k33) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$2110) => {
  let item$2111 = $$2110.value;
  let after$2115 = $$2110.rest;
  return (function($) { switch ($.$T) {
case 'Ok':   return ((rest$2123) => {
  return bind(self$2078(parse$2079), (($k31) => {
  return bind($k31(rest$2123), (($k32) => {
  return $k32;
}))([item$2111, acc$2081]);
}));
})($.$V)
case 'Error':   return ((_$2138) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((closed$2143) => {
  return {$T: "Ok", $V: ({value: reverse_list$555([item$2111, acc$2081])([]), rest: closed$2143})};
})($.$V)
case 'Error':   return ((_$2166) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(expect_byte$1209(after$2115)(93));
})($.$V)
}})(expect_byte$1209(after$2115)(44));
})($.$V)
case 'Error':   return ((_$2185) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})($k33);
}));
})($.$V)
}})(expect_byte$1209(bytes$2080)(93));
});
});
});
}));
let parse_object_dispatch$2199 = fix(((self$2202) => {
  return ((parse$2203) => {
  return ((bytes$2204) => {
  return ((acc$2205) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((after$2210) => {
  return {$T: "Ok", $V: ({value: reverse_list$555(acc$2205)([]), rest: after$2210})};
})($.$V)
case 'Error':   return ((_$2229) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$2234) => {
  let key$2235 = $$2234.value;
  let after_key$2239 = $$2234.rest;
  return (function($) { switch ($.$T) {
case 'Ok':   return ((rest$2247) => {
  return bind(parse$2203(rest$2247), (($k36) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$2252) => {
  let field_value$2253 = $$2252.value;
  let after_value$2257 = $$2252.rest;
  return (function($) { switch ($.$T) {
case 'Ok':   return ((rest$2265) => {
  return bind(self$2202(parse$2203), (($k34) => {
  return bind($k34(rest$2265), (($k35) => {
  return $k35;
}))([({key: key$2235, value: field_value$2253}), acc$2205]);
}));
})($.$V)
case 'Error':   return ((_$2288) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((closed$2293) => {
  return {$T: "Ok", $V: ({value: reverse_list$555([({key: key$2235, value: field_value$2253}), acc$2205])([]), rest: closed$2293})};
})($.$V)
case 'Error':   return ((_$2324) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(expect_byte$1209(after_value$2257)(125));
})($.$V)
}})(expect_byte$1209(after_value$2257)(44));
})($.$V)
case 'Error':   return ((_$2343) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})($k36);
}));
})($.$V)
case 'Error':   return ((_$2354) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(expect_byte$1209(after_key$2239)(58));
})($.$V)
case 'Error':   return ((_$2367) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(parse_string$1826(skip_ws$1120(bytes$2204)));
})($.$V)
}})(expect_byte$1209(bytes$2204)(125));
});
});
});
}));
let parse_value_dispatch$2383 = ((parse$2384) => {
  return ((bytes$2385) => {
  let rest$2386 = skip_ws$1120(bytes$2385);
  return (function($) { switch ($.$T) {
case 'Error':   return ((_$2394) => {
  return {$T: "Error", $V: ({})};
})($.$V)
case 'Ok':   return (($$2401) => {
  let head$2402 = $$2401.head;
  let tail$2406 = $$2401.tail;
  return bind((function($) { switch ($.$T) {
case 'Eq':   return ((_$2414) => {
  return bind(parse_object_dispatch$2199(parse$2384), (($k37) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$2419) => {
  let fields$2420 = $$2419.value;
  let after$2424 = $$2419.rest;
  return {$T: "Ok", $V: ({value: ({kind: "object", fields: fields$2420}), rest: after$2424})};
})($.$V)
case 'Error':   return ((_$2450) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(bind($k37(tail$2406), (($k38) => {
  return $k38;
}))([]));
}));
})($.$V)
default:   return ((_$2462) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$2467) => {
  return bind(parse_array_dispatch$2075(parse$2384), (($k39) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$2472) => {
  let items$2473 = $$2472.value;
  let after$2477 = $$2472.rest;
  return {$T: "Ok", $V: ({value: ({kind: "array", items: items$2473}), rest: after$2477})};
})($.$V)
case 'Error':   return ((_$2503) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(bind($k39(tail$2406), (($k40) => {
  return $k40;
}))([]));
}));
})($.$V)
default:   return ((_$2515) => {
  return bind((function($) { switch ($.$T) {
case 'Eq':   return ((_$2520) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return (($$2525) => {
  let text$2526 = $$2525.value;
  let after$2530 = $$2525.rest;
  return {$T: "Ok", $V: ({value: ({kind: "string", text: text$2526}), rest: after$2530})};
})($.$V)
case 'Error':   return ((_$2556) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(parse_string$1826(rest$2386));
})($.$V)
default:   return ((_$2564) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$2569) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((after$2574) => {
  return {$T: "Ok", $V: ({value: ({kind: "boolean", value: {$T: "True", $V: ({})}}), rest: after$2574})};
})($.$V)
case 'Error':   return ((_$2599) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(expect_literal$1259(bytes_of$1080("true"))(rest$2386));
})($.$V)
default:   return ((_$2611) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$2616) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((after$2621) => {
  return {$T: "Ok", $V: ({value: ({kind: "boolean", value: {$T: "False", $V: ({})}}), rest: after$2621})};
})($.$V)
case 'Error':   return ((_$2646) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(expect_literal$1259(bytes_of$1080("false"))(rest$2386));
})($.$V)
default:   return ((_$2658) => {
  return (function($) { switch ($.$T) {
case 'Eq':   return ((_$2663) => {
  return bind(parse_number$1891(rest$2386)({$T: "False", $V: ({})}), (($k41) => {
  return bind($k41(0), (($k42) => {
  return $k42;
}))({$T: "False", $V: ({})});
}));
})($.$V)
default:   return ((_$2677) => {
  return (function($) { switch ($.$T) {
case 'Lt':   return ((_$2682) => {
  return {$T: "Error", $V: ({})};
})($.$V)
case 'Gt':   return ((_$2689) => {
  return (function($) { switch ($.$T) {
case 'Gt':   return ((_$2694) => {
  return {$T: "Error", $V: ({})};
})($.$V)
default:   return ((_$2698) => {
  return bind(parse_number$1891(rest$2386)({$T: "False", $V: ({})}), (($k43) => {
  return bind($k43(0), (($k44) => {
  return $k44;
}))({$T: "False", $V: ({})});
}));
})($)}})(int_compare(head$2402)(57));
})($.$V)
default:   return ((_$2717) => {
  return bind(parse_number$1891(rest$2386)({$T: "False", $V: ({})}), (($k45) => {
  return bind($k45(0), (($k46) => {
  return $k46;
}))({$T: "False", $V: ({})});
}));
})($)}})(int_compare(head$2402)(48));
})($)}})(int_compare(head$2402)(45));
})($)}})(int_compare(head$2402)(102));
})($)}})(int_compare(head$2402)(116));
})($)}}), (($k47) => {
  return $k47(int_compare(head$2402)(34));
}));
})($)}})(int_compare(head$2402)(91));
})($)}}), (($k48) => {
  return $k48(int_compare(head$2402)(123));
}));
})($.$V)
}})(list_pop(rest$2386));
});
});
let parse_value$2770 = fix(((self$2773) => {
  return ((bytes$2774) => {
  return parse_value_dispatch$2383(self$2773)(bytes$2774);
});
}));
let find_field$2780 = fix(((self$2783) => {
  return ((fields$2784) => {
  return ((key$2785) => {
  return (function($) { switch ($.$T) {
case 'Error':   return ((_$2790) => {
  return {$T: "Error", $V: ({})};
})($.$V)
case 'Ok':   return (($$2797) => {
  let head$2798 = $$2797.head;
  let tail$2802 = $$2797.tail;
  return (function($) { switch ($.$T) {
case 'True':   return ((_$2810) => {
  return {$T: "Ok", $V: head$2798.value};
})($.$V)
case 'False':   return ((_$2819) => {
  return bind(self$2783(tail$2802), (($k49) => {
  return $k49(key$2785);
}));
})($.$V)
}})(equal(head$2798.key)(key$2785));
})($.$V)
}})(list_pop(fields$2784));
});
});
}));
let as_integer$2837 = ((value$2838) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$2843) => {
  return {$T: "Ok", $V: value$2838.value};
})($.$V)
case 'False':   return ((_$2852) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(equal(value$2838.kind)("integer"));
});
let as_string$2864 = ((value$2865) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$2870) => {
  return {$T: "Ok", $V: value$2865.text};
})($.$V)
case 'False':   return ((_$2879) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(equal(value$2865.kind)("string"));
});
let as_boolean$2891 = ((value$2892) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$2897) => {
  return {$T: "Ok", $V: value$2892.value};
})($.$V)
case 'False':   return ((_$2906) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(equal(value$2892.kind)("boolean"));
});
let decode_todo$2918 = ((value$2919) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$2924) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((id_value$2929) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((id$2934) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((title_value$2939) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((title$2944) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((done_value$2949) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((completed$2954) => {
  return {$T: "Ok", $V: ({id: id$2934, title: title$2944, completed: completed$2954})};
})($.$V)
case 'Error':   return ((_$2973) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(as_boolean$2891(done_value$2949));
})($.$V)
case 'Error':   return ((_$2984) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(find_field$2780(value$2919.fields)("completed"));
})($.$V)
case 'Error':   return ((_$2999) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(as_string$2864(title_value$2939));
})($.$V)
case 'Error':   return ((_$3010) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(find_field$2780(value$2919.fields)("title"));
})($.$V)
case 'Error':   return ((_$3025) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(as_integer$2837(id_value$2929));
})($.$V)
case 'Error':   return ((_$3036) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(find_field$2780(value$2919.fields)("id"));
})($.$V)
default:   return ((_$3048) => {
  return {$T: "Error", $V: ({})};
})($)}})(equal(value$2919.kind)("object"));
});
let decode_todos$3059 = fix(((self$3062) => {
  return ((items$3063) => {
  return ((acc$3064) => {
  return (function($) { switch ($.$T) {
case 'Error':   return ((_$3069) => {
  return {$T: "Ok", $V: reverse_list$555(acc$3064)([])};
})($.$V)
case 'Ok':   return (($$3080) => {
  let head$3081 = $$3080.head;
  let tail$3085 = $$3080.tail;
  return (function($) { switch ($.$T) {
case 'Ok':   return ((entry$3093) => {
  return bind(self$3062(tail$3085), (($k50) => {
  return $k50([entry$3093, acc$3064]);
}));
})($.$V)
case 'Error':   return ((_$3106) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(decode_todo$2918(head$3081));
})($.$V)
}})(list_pop(items$3063));
});
});
}));
let decode_state$3118 = ((text$3119) => {
  return (function($) { switch ($.$T) {
case 'Error':   return ((_$3124) => {
  return {$T: "Error", $V: ({})};
})($.$V)
case 'Ok':   return (($$3131) => {
  let value$3132 = $$3131.value;
  let rest$3136 = $$3131.rest;
  return (function($) { switch ($.$T) {
case 'Ok':   return ((_$3144) => {
  return {$T: "Error", $V: ({})};
})($.$V)
case 'Error':   return ((_$3151) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$3156) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((todos_value$3161) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((_$3166) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((todos$3171) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((next_value$3176) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((next_id$3181) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((filter_value$3186) => {
  return (function($) { switch ($.$T) {
case 'Ok':   return ((filter$3191) => {
  return {$T: "Ok", $V: ({todos: todos$3171, next_id: next_id$3181, filter: filter$3191})};
})($.$V)
case 'Error':   return ((_$3210) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(as_string$2864(filter_value$3186));
})($.$V)
case 'Error':   return ((_$3221) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(find_field$2780(value$3132.fields)("filter"));
})($.$V)
case 'Error':   return ((_$3236) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(as_integer$2837(next_value$3176));
})($.$V)
case 'Error':   return ((_$3247) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(find_field$2780(value$3132.fields)("next_id"));
})($.$V)
case 'Error':   return ((_$3262) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(decode_todos$3059(todos_value$3161.items)([]));
})($.$V)
default:   return ((_$3274) => {
  return {$T: "Error", $V: ({})};
})($)}})(equal(todos_value$3161.kind)("array"));
})($.$V)
case 'Error':   return ((_$3288) => {
  return {$T: "Error", $V: ({})};
})($.$V)
}})(find_field$2780(value$3132.fields)("todos"));
})($.$V)
default:   return ((_$3300) => {
  return {$T: "Error", $V: ({})};
})($)}})(equal(value$3132.kind)("object"));
})($.$V)
}})(list_pop(skip_ws$1120(rest$3136)));
})($.$V)
}})(parse_value$2770(bytes_of$1080(text$3119)));
});
let todos$3323 = ({empty_state: empty_state$0, add: add$162, toggle: toggle$229, toggle_all: toggle_all$309, edit: edit$349, remove: remove$387, clear_completed: clear_completed$410, set_filter: set_filter$442, visible: visible$450, active_count: active_count$1057, completed_count: completed_count$541, all_completed: all_completed_state$548, encode_state: encode_state$1004, decode_state: decode_state$3118});
let program = todos$3323;
run(program)
