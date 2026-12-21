// Headless smoke test for the compiled EYG to-do core.
// Run: node examples/todomvc/smoke.mjs
//
// The page and this test use the same integration: import the
// compiled ES module; its default export is the todos record, with
// the --uncurried façade taking ordinary multi-argument calls.
// EYG lists are cons-pairs, not JS arrays: [1, 2] is [1, [2, []]],
// and booleans are {$T: "True"}.
import { strict as assert } from "node:assert"
import * as jsonHost from "./js/json_host.mjs"
// rules.js calls eygForeign at load, so the host must be registered
// under the exact --extern module string before the module is imported.
globalThis.__eygFfiHosts = { "./js/json_host.mjs": jsonHost }
const { default: todos } = await import("./rules.js")
// Adapt once at the edge, as the page does.
const fromEygs = (xs) => {
  const out = []
  let node = xs
  while (Array.isArray(node) && node.length === 2) {
    out.push(node[0])
    node = node[1]
  }
  return out
}
const done = (entry) => entry.completed.$T === "True"

const add = (state, title) => todos.add(state, title)
const toggle = (state, id) => todos.toggle(state, id)
const toggle_all = (state) => todos.toggle_all(state)
const edit = (state, id, title) => todos.edit(state, id, title)
const remove = (state, id) => todos.remove(state, id)
const clear_completed = (state) => todos.clear_completed(state)
const set_filter = (state, filter) => todos.set_filter(state, filter)
const visible = (state) => fromEygs(todos.visible(state))
const active_count = (state) => todos.active_count(state)
const completed_count = (state) => todos.completed_count(state)

// empty_state: nothing to show, nothing counted.
const empty = todos.empty_state
assert.deepEqual(fromEygs(empty.todos), [])
assert.equal(empty.next_id, 1)
assert.equal(empty.filter, "all")
assert.equal(active_count(empty), 0)
assert.equal(completed_count(empty), 0)

// add: newest first, ids increase, nothing completed.
let state = add(empty, "Buy milk")
state = add(state, "Call mum")
assert.deepEqual(fromEygs(state.todos).map((t) => t.id), [2, 1])
assert.deepEqual(fromEygs(state.todos).map((t) => t.title), ["Call mum", "Buy milk"])
assert.equal(state.next_id, 3)
assert.equal(active_count(state), 2)
assert.equal(completed_count(state), 0)

// toggle: flips one todo, leaves the other alone.
state = toggle(state, 1)
assert.equal(done(fromEygs(state.todos).find((t) => t.id === 1)), true)
assert.equal(done(fromEygs(state.todos).find((t) => t.id === 2)), false)
assert.equal(active_count(state), 1)
assert.equal(completed_count(state), 1)

// toggle_all: completes everything, then un-completes everything.
assert.equal(done(fromEygs(toggle_all(state).todos).find((t) => t.id === 2)), true)
assert.equal(done(fromEygs(toggle_all(toggle_all(state)).todos).find((t) => t.id === 1)), false)

// edit: renames one todo.
state = edit(state, 2, "Call dad")
assert.equal(fromEygs(state.todos).find((t) => t.id === 2).title, "Call dad")

// set_filter / visible: active shows only incomplete, completed only done.
assert.deepEqual(visible(set_filter(state, "active")).map((t) => t.id), [2])
assert.deepEqual(visible(set_filter(state, "completed")).map((t) => t.id), [1])
assert.deepEqual(visible(set_filter(state, "all")).map((t) => t.id), [2, 1])

// clear_completed: drops completed todos, keeps the rest.
assert.deepEqual(fromEygs(clear_completed(state).todos).map((t) => t.id), [2])

// remove: drops one todo.
assert.deepEqual(fromEygs(remove(state, 2).todos).map((t) => t.id), [1])

// all_completed: true only when there is at least one todo and every
// todo is completed (empty state is not all-completed).
assert.equal(todos.all_completed(empty).$T, "False")
assert.equal(todos.all_completed(state).$T, "False")
assert.equal(todos.all_completed(toggle(state, 2)).$T, "True")

// encode_state / decode_state: the persistence shape lives in the
// EYG core. Exact JSON for a known state, a round-trip, escaping,
// and malformed input rejected with Error.
assert.equal(
  todos.encode_state(empty),
  '{"todos":[],"next_id":1,"filter":"all"}')
const roundTripped = todos.decode_state(todos.encode_state(state))
assert.equal(roundTripped.$T, "Ok")
assert.deepEqual(fromEygs(roundTripped.$V.todos).map((t) => t.id), [2, 1])
assert.equal(roundTripped.$V.next_id, 3)
assert.equal(roundTripped.$V.filter, "all")
const tricky = add(empty, 'He said "hi" \\ back\nline')
const trickyBack = todos.decode_state(todos.encode_state(tricky))
assert.equal(trickyBack.$T, "Ok")
assert.equal(fromEygs(trickyBack.$V.todos)[0].title, 'He said "hi" \\ back\nline')
assert.equal(todos.decode_state("{nope}").$T, "Error")
assert.equal(todos.decode_state('{"todos":[],"next_id":1}').$T, "Error")
assert.equal(todos.decode_state('{"todos":[],"next_id":1,"filter":"bogus"}').$T, "Error")
assert.equal(todos.decode_state('{"todos":[{"id":1.5,"title":"x","completed":false}],"next_id":2,"filter":"all"}').$T, "Error")
assert.equal(todos.decode_state('{"todos":[{"id":1,"title":"x","completed":"yes"}],"next_id":2,"filter":"all"}').$T, "Error")

// Purity: the same inputs give the same answer, and inputs are not
// mutated by a transition.
const again = add(empty, "Buy milk")
assert.deepEqual(fromEygs(again.todos).map((t) => t.id), [1])
assert.deepEqual(fromEygs(empty.todos), [])

console.log("smoke ok: the EYG to-do core behaves")
