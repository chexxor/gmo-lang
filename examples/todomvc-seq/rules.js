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
let mk_todo$0 = ((id$1) => {
  return ((title$2) => {
  return ((completed$3) => {
  return ({id: ((__dummy$7) => {
  return id$1;
}), title: ((__dummy$12) => {
  return title$2;
}), completed: ((__dummy$17) => {
  return completed$3;
})});
});
});
});
let mk_state$20 = ((todos$21) => {
  return ((next_id$22) => {
  return ((filter$23) => {
  return ({todos: ((__dummy$27) => {
  return todos$21;
}), next_id: ((__dummy$32) => {
  return next_id$22;
}), filter: ((__dummy$37) => {
  return filter$23;
})});
});
});
});
let program = bind(((__seq_rec_f$43) => {
  return ((__seq_rec_x$45) => {
  return __seq_rec_f$43(((__seq_rec_v$48) => {
  return bind(__seq_rec_x$45(__seq_rec_x$45), (($k0) => {
  return $k0(__seq_rec_v$48);
}));
}));
})(((__seq_rec_x$54) => {
  return __seq_rec_f$43(((__seq_rec_v$57) => {
  return bind(__seq_rec_x$54(__seq_rec_x$54), (($k1) => {
  return $k1(__seq_rec_v$57);
}));
}));
}));
})(((__seq_rec_self$63) => {
  return ((__seq_rec_dummy$64) => {
  return ({head: ((__dummy$68) => {
  return mk_todo$0(0)("")({$T: "False", $V: ({})});
}), tail: ((__dummy$81) => {
  return __seq_rec_self$63(({}));
}), is_nil: ((__dummy$88) => {
  return {$T: "True", $V: ({})};
})});
});
})), (($k2) => {
  return bind($k2(({})), ((nil$40) => {
  let cons$94 = ((t$95) => {
  return ((rest$96) => {
  return ({head: ((__dummy$100) => {
  return t$95;
}), tail: ((__dummy$105) => {
  return rest$96;
}), is_nil: ((__dummy$110) => {
  return {$T: "False", $V: ({})};
})});
});
});
  let negate$115 = ((b$116) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((__seq_if_payload$121) => {
  return {$T: "False", $V: ({})};
})($.$V)
case 'False':   return ((__seq_if_payload$128) => {
  return {$T: "True", $V: ({})};
})($.$V)
}})(b$116);
});
  return bind(((__seq_rec_f$137) => {
  return ((__seq_rec_x$139) => {
  return __seq_rec_f$137(((__seq_rec_v$142) => {
  return bind(__seq_rec_x$139(__seq_rec_x$139), (($k3) => {
  return $k3(__seq_rec_v$142);
}));
}));
})(((__seq_rec_x$148) => {
  return __seq_rec_f$137(((__seq_rec_v$151) => {
  return bind(__seq_rec_x$148(__seq_rec_x$148), (($k4) => {
  return $k4(__seq_rec_v$151);
}));
}));
}));
})(((__seq_rec_self$157) => {
  return ((__seq_rec_dummy$158) => {
  return ((f$159) => {
  return ((todos$160) => {
  return (function($) { switch ($.$T) {
case 'Mk':   return ((g$165) => {
  return bind(todos$160.is_nil(({})), (($k11) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((__seq_if_payload$170) => {
  return nil$40;
})($.$V)
case 'False':   return ((__seq_if_payload$175) => {
  return bind(todos$160.head(({})), (($k5) => {
  return cons$94(bind(g$165($k5), (($k6) => {
  return $k6;
})))(bind(__seq_rec_self$157(({})), (($k7) => {
  return bind(bind($k7(f$159), (($k8) => {
  return $k8;
}))(bind(todos$160.tail(({})), (($k9) => {
  return $k9;
}))), (($k10) => {
  return $k10;
}));
})));
}));
})($.$V)
}})($k11);
}));
})($.$V)
}})(f$159);
});
});
});
})), (($k12) => {
  return bind($k12(({})), ((map_todos$134) => {
  return bind(((__seq_rec_f$209) => {
  return ((__seq_rec_x$211) => {
  return __seq_rec_f$209(((__seq_rec_v$214) => {
  return bind(__seq_rec_x$211(__seq_rec_x$211), (($k13) => {
  return $k13(__seq_rec_v$214);
}));
}));
})(((__seq_rec_x$220) => {
  return __seq_rec_f$209(((__seq_rec_v$223) => {
  return bind(__seq_rec_x$220(__seq_rec_x$220), (($k14) => {
  return $k14(__seq_rec_v$223);
}));
}));
}));
})(((__seq_rec_self$229) => {
  return ((__seq_rec_dummy$230) => {
  return ((pred$231) => {
  return ((todos$232) => {
  return (function($) { switch ($.$T) {
case 'Mk':   return ((p$237) => {
  return bind(todos$232.is_nil(({})), (($k23) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((__seq_if_payload$242) => {
  return nil$40;
})($.$V)
case 'False':   return ((__seq_if_payload$247) => {
  return bind(todos$232.head(({})), ((t$248) => {
  return bind(p$237(t$248), (($k22) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((__seq_if_payload$258) => {
  return bind(__seq_rec_self$229(({})), (($k15) => {
  return cons$94(t$248)(bind(bind($k15(pred$231), (($k16) => {
  return $k16;
}))(bind(todos$232.tail(({})), (($k17) => {
  return $k17;
}))), (($k18) => {
  return $k18;
})));
}));
})($.$V)
case 'False':   return ((__seq_if_payload$277) => {
  return bind(__seq_rec_self$229(({})), (($k19) => {
  return bind($k19(pred$231), (($k20) => {
  return $k20;
}))(bind(todos$232.tail(({})), (($k21) => {
  return $k21;
})));
}));
})($.$V)
}})($k22);
}));
}));
})($.$V)
}})($k23);
}));
})($.$V)
}})(pred$231);
});
});
});
})), (($k24) => {
  return bind($k24(({})), ((filter_todos$206) => {
  return bind(((__seq_rec_f$305) => {
  return ((__seq_rec_x$307) => {
  return __seq_rec_f$305(((__seq_rec_v$310) => {
  return bind(__seq_rec_x$307(__seq_rec_x$307), (($k25) => {
  return $k25(__seq_rec_v$310);
}));
}));
})(((__seq_rec_x$316) => {
  return __seq_rec_f$305(((__seq_rec_v$319) => {
  return bind(__seq_rec_x$316(__seq_rec_x$316), (($k26) => {
  return $k26(__seq_rec_v$319);
}));
}));
}));
})(((__seq_rec_self$325) => {
  return ((__seq_rec_dummy$326) => {
  return ((pred$327) => {
  return ((todos$328) => {
  return (function($) { switch ($.$T) {
case 'Mk':   return ((p$333) => {
  return bind(todos$328.is_nil(({})), (($k33) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((__seq_if_payload$338) => {
  return 0;
})($.$V)
case 'False':   return ((__seq_if_payload$343) => {
  return bind(todos$328.head(({})), (($k27) => {
  return int_add((function($) { switch ($.$T) {
case 'True':   return ((__seq_if_payload$351) => {
  return 1;
})($.$V)
case 'False':   return ((__seq_if_payload$356) => {
  return 0;
})($.$V)
}})(bind(p$333($k27), (($k28) => {
  return $k28;
}))))(bind(__seq_rec_self$325(({})), (($k29) => {
  return bind(bind($k29(pred$327), (($k30) => {
  return $k30;
}))(bind(todos$328.tail(({})), (($k31) => {
  return $k31;
}))), (($k32) => {
  return $k32;
}));
})));
}));
})($.$V)
}})($k33);
}));
})($.$V)
}})(pred$327);
});
});
});
})), (($k34) => {
  return bind($k34(({})), ((count_if$302) => {
  return bind(((__seq_rec_f$389) => {
  return ((__seq_rec_x$391) => {
  return __seq_rec_f$389(((__seq_rec_v$394) => {
  return bind(__seq_rec_x$391(__seq_rec_x$391), (($k35) => {
  return $k35(__seq_rec_v$394);
}));
}));
})(((__seq_rec_x$400) => {
  return __seq_rec_f$389(((__seq_rec_v$403) => {
  return bind(__seq_rec_x$400(__seq_rec_x$400), (($k36) => {
  return $k36(__seq_rec_v$403);
}));
}));
}));
})(((__seq_rec_self$409) => {
  return ((__seq_rec_dummy$410) => {
  return ((todos$411) => {
  return bind(todos$411.is_nil(({})), (($k40) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((__seq_if_payload$416) => {
  return {$T: "True", $V: ({})};
})($.$V)
case 'False':   return ((__seq_if_payload$423) => {
  return bind(todos$411.head(({})), ((t$424) => {
  return bind(t$424.completed(({})), (($k39) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((__seq_if_payload$434) => {
  return bind(__seq_rec_self$409(({})), (($k37) => {
  return $k37(bind(todos$411.tail(({})), (($k38) => {
  return $k38;
})));
}));
})($.$V)
case 'False':   return ((__seq_if_payload$447) => {
  return {$T: "False", $V: ({})};
})($.$V)
}})($k39);
}));
}));
})($.$V)
}})($k40);
}));
});
});
})), (($k41) => {
  return bind($k41(({})), ((all_completed_rest$386) => {
  let all_completed$464 = ((todos$465) => {
  return bind(todos$465.is_nil(({})), (($k44) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((__seq_if_payload$470) => {
  return {$T: "False", $V: ({})};
})($.$V)
case 'False':   return ((__seq_if_payload$477) => {
  return bind(todos$465.head(({})), ((t$478) => {
  return bind(t$478.completed(({})), (($k43) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((__seq_if_payload$488) => {
  return bind(todos$465.tail(({})), (($k42) => {
  return all_completed_rest$386($k42);
}));
})($.$V)
case 'False':   return ((__seq_if_payload$499) => {
  return {$T: "False", $V: ({})};
})($.$V)
}})($k43);
}));
}));
})($.$V)
}})($k44);
}));
});
  let add$515 = ((title$516) => {
  return ((state$517) => {
  return bind(state$517.next_id(({})), (($k45) => {
  return mk_state$20(cons$94(mk_todo$0($k45)(title$516)({$T: "False", $V: ({})}))(bind(state$517.todos(({})), (($k46) => {
  return $k46;
}))))(bind(state$517.next_id(({})), (($k47) => {
  return int_add($k47)(1);
})))(bind(state$517.filter(({})), (($k48) => {
  return $k48;
})));
}));
});
});
  let toggle$557 = ((id$558) => {
  return ((state$559) => {
  return bind(state$559.todos(({})), (($k53) => {
  return mk_state$20(bind(map_todos$134({$T: "Mk", $V: ((t$569) => {
  return bind(t$569.id(({})), (($k52) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((__seq_if_payload$574) => {
  return bind(t$569.id(({})), (($k49) => {
  return mk_todo$0($k49)(bind(t$569.title(({})), (($k50) => {
  return $k50;
})))(bind(t$569.completed(({})), (($k51) => {
  return negate$115($k51);
})));
}));
})($.$V)
case 'False':   return ((__seq_if_payload$599) => {
  return t$569;
})($.$V)
}})(equal($k52)(id$558));
}));
})})($k53), (($k54) => {
  return $k54;
})))(bind(state$559.next_id(({})), (($k55) => {
  return $k55;
})))(bind(state$559.filter(({})), (($k56) => {
  return $k56;
})));
}));
});
});
  let toggle_all$626 = ((state$627) => {
  return bind(state$627.todos(({})), (($k57) => {
  let target$628 = (function($) { switch ($.$T) {
case 'True':   return ((__seq_if_payload$633) => {
  return {$T: "False", $V: ({})};
})($.$V)
case 'False':   return ((__seq_if_payload$640) => {
  return {$T: "True", $V: ({})};
})($.$V)
}})(bind(all_completed$464($k57), (($k58) => {
  return $k58;
})));
  return bind(state$627.todos(({})), (($k61) => {
  return mk_state$20(bind(map_todos$134({$T: "Mk", $V: ((t$661) => {
  return bind(t$661.id(({})), (($k59) => {
  return mk_todo$0($k59)(bind(t$661.title(({})), (($k60) => {
  return $k60;
})))(target$628);
}));
})})($k61), (($k62) => {
  return $k62;
})))(bind(state$627.next_id(({})), (($k63) => {
  return $k63;
})))(bind(state$627.filter(({})), (($k64) => {
  return $k64;
})));
}));
}));
});
  let edit$692 = ((id$693) => {
  return ((title$694) => {
  return ((state$695) => {
  return bind(state$695.todos(({})), (($k68) => {
  return mk_state$20(bind(map_todos$134({$T: "Mk", $V: ((t$705) => {
  return bind(t$705.id(({})), (($k67) => {
  return (function($) { switch ($.$T) {
case 'True':   return ((__seq_if_payload$710) => {
  return bind(t$705.id(({})), (($k65) => {
  return mk_todo$0($k65)(title$694)(bind(t$705.completed(({})), (($k66) => {
  return $k66;
})));
}));
})($.$V)
case 'False':   return ((__seq_if_payload$729) => {
  return t$705;
})($.$V)
}})(equal($k67)(id$693));
}));
})})($k68), (($k69) => {
  return $k69;
})))(bind(state$695.next_id(({})), (($k70) => {
  return $k70;
})))(bind(state$695.filter(({})), (($k71) => {
  return $k71;
})));
}));
});
});
});
  let remove$756 = ((id$757) => {
  return ((state$758) => {
  return bind(state$758.todos(({})), (($k73) => {
  return mk_state$20(bind(filter_todos$206({$T: "Mk", $V: ((t$768) => {
  return bind(t$768.id(({})), (($k72) => {
  return negate$115(equal($k72)(id$757));
}));
})})($k73), (($k74) => {
  return $k74;
})))(bind(state$758.next_id(({})), (($k75) => {
  return $k75;
})))(bind(state$758.filter(({})), (($k76) => {
  return $k76;
})));
}));
});
});
  let clear_completed$795 = ((state$796) => {
  return bind(state$796.todos(({})), (($k78) => {
  return mk_state$20(bind(filter_todos$206({$T: "Mk", $V: ((t$806) => {
  return bind(t$806.completed(({})), (($k77) => {
  return negate$115($k77);
}));
})})($k78), (($k79) => {
  return $k79;
})))(bind(state$796.next_id(({})), (($k80) => {
  return $k80;
})))(bind(state$796.filter(({})), (($k81) => {
  return $k81;
})));
}));
});
  let set_filter$829 = ((filter$830) => {
  return ((state$831) => {
  return bind(state$831.todos(({})), (($k82) => {
  return mk_state$20($k82)(bind(state$831.next_id(({})), (($k83) => {
  return $k83;
})))(filter$830);
}));
});
});
  let visible$847 = ((state$848) => {
  return bind(state$848.filter(({})), (($k87) => {
  return (function($) { switch ($.$T) {
case 'All':   return ((__payload$853) => {
  return state$848.todos(({}));
})($.$V)
case 'Active':   return ((__payload$862) => {
  return bind(state$848.todos(({})), (($k85) => {
  return filter_todos$206({$T: "Mk", $V: ((t$868) => {
  return bind(t$868.completed(({})), (($k84) => {
  return negate$115($k84);
}));
})})($k85);
}));
})($.$V)
case 'Completed':   return ((__payload$884) => {
  return bind(state$848.todos(({})), (($k86) => {
  return filter_todos$206({$T: "Mk", $V: ((t$890) => {
  return t$890.completed(({}));
})})($k86);
}));
})($.$V)
}})($k87);
}));
});
  let active_count$907 = ((state$908) => {
  return bind(state$908.todos(({})), (($k89) => {
  return count_if$302({$T: "Mk", $V: ((t$914) => {
  return bind(t$914.completed(({})), (($k88) => {
  return negate$115($k88);
}));
})})($k89);
}));
});
  let completed_count$927 = ((state$928) => {
  return bind(state$928.todos(({})), (($k90) => {
  return count_if$302({$T: "Mk", $V: ((t$934) => {
  return t$934.completed(({}));
})})($k90);
}));
});
  let restore$945 = ((todos$946) => {
  return ((next_id$947) => {
  return ((filter$948) => {
  return mk_state$20(todos$946)(next_id$947)(filter$948);
});
});
});
  let empty_state$956 = mk_state$20(nil$40)(1)({$T: "All", $V: ({})});
  let store$966 = ({add: ((title$970) => {
  return ((state$971) => {
  return add$515(title$970)(state$971);
});
}), toggle: ((id$980) => {
  return ((state$981) => {
  return toggle$557(id$980)(state$981);
});
}), toggle_all: ((state$990) => {
  return toggle_all$626(state$990);
}), edit: ((id$997) => {
  return ((title$998) => {
  return ((state$999) => {
  return edit$692(id$997)(title$998)(state$999);
});
});
}), remove: ((id$1010) => {
  return ((state$1011) => {
  return remove$756(id$1010)(state$1011);
});
}), clear_completed: ((state$1020) => {
  return clear_completed$795(state$1020);
}), set_filter: ((filter$1027) => {
  return ((state$1028) => {
  return set_filter$829(filter$1027)(state$1028);
});
}), visible: ((state$1037) => {
  return visible$847(state$1037);
}), active_count: ((state$1044) => {
  return active_count$907(state$1044);
}), completed_count: ((state$1051) => {
  return completed_count$927(state$1051);
}), all_completed: ((state$1058) => {
  return bind(state$1058.todos(({})), (($k91) => {
  return all_completed$464($k91);
}));
}), restore: ((todos$1069) => {
  return ((next_id$1070) => {
  return ((filter$1071) => {
  return restore$945(todos$1069)(next_id$1070)(filter$1071);
});
});
})});
  return ({store: store$966, empty_state: empty_state$956});
}));
}));
}));
}));
}));
}));
}));
}));
}));
}));
run(program)