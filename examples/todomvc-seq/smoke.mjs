// Headless smoke test for the compiled SEQ to-do core.
// Run: node examples/todomvc-seq/smoke.mjs
//
// The page and this test use the same integration: fetch the
// compiled rules.js text and eval it; its last expression is the
// { store, empty_state } record. SEQ codata methods take one
// argument (the dummy Unit the emitted JS passes as {}), SEQ
// functions are curried, booleans are {$T: "True"} tags, and a
// Todos value is a linked list walked via head/tail/is_nil.
import { readFileSync } from "node:fs"
import { strict as assert } from "node:assert"

const here = new URL(".", import.meta.url)
const rules = eval(readFileSync(new URL("rules.js", here), "utf8"))
const store = rules.store

const TRUE = { $T: "True", $V: {} }
const FALSE = { $T: "False", $V: {} }
const isTrue = (value) => value.$T === "True"
const done = (todo) => isTrue(todo.completed({}))
const idOf = (todo) => todo.id({})
const titleOf = (todo) => todo.title({})
const filterTag = (name) => ({ $T: name, $V: {} })

const fromTodos = (node) => {
  const out = []
  while (!isTrue(node.is_nil({}))) {
    out.push(node.head({}))
    node = node.tail({})
  }
  return out
}
const todos = (state) => fromTodos(state.todos({}))
const visible = (state) => fromTodos(store.visible(state))

const add = (state, title) => store.add(title)(state)
const toggle = (state, id) => store.toggle(id)(state)
const toggle_all = (state) => store.toggle_all(state)
const edit = (state, id, title) => store.edit(id)(title)(state)
const remove = (state, id) => store.remove(id)(state)
const clear_completed = (state) => store.clear_completed(state)
const set_filter = (state, filter) => store.set_filter(filterTag(filter))(state)
const active_count = (state) => store.active_count(state)
const completed_count = (state) => store.completed_count(state)
const all_completed = (state) => isTrue(store.all_completed(state))

// empty_state: nothing to show, nothing counted.
const empty = rules.empty_state
assert.deepEqual(todos(empty), [])
assert.equal(empty.next_id({}), 1)
assert.equal(empty.filter({}).$T, "All")
assert.equal(active_count(empty), 0)
assert.equal(completed_count(empty), 0)
assert.equal(all_completed(empty), false)

// add: newest first, ids increase, nothing completed.
let state = add(empty, "Buy milk")
state = add(state, "Call mum")
assert.deepEqual(todos(state).map(idOf), [2, 1])
assert.deepEqual(todos(state).map(titleOf), ["Call mum", "Buy milk"])
assert.equal(state.next_id({}), 3)
assert.equal(active_count(state), 2)
assert.equal(completed_count(state), 0)

// toggle: flips one todo, leaves the other alone.
state = toggle(state, 1)
assert.equal(done(todos(state).find((t) => idOf(t) === 1)), true)
assert.equal(done(todos(state).find((t) => idOf(t) === 2)), false)
assert.equal(active_count(state), 1)
assert.equal(completed_count(state), 1)

// toggle_all: completes everything, then un-completes everything.
assert.equal(done(todos(toggle_all(state)).find((t) => idOf(t) === 2)), true)
assert.equal(done(todos(toggle_all(toggle_all(state))).find((t) => idOf(t) === 1)), false)
assert.equal(all_completed(toggle_all(state)), true)
assert.equal(all_completed(empty), false)

// edit: renames one todo.
state = edit(state, 2, "Call dad")
assert.equal(todos(state).find((t) => idOf(t) === 2).title({}), "Call dad")

// set_filter / visible: active shows only incomplete, completed only done.
assert.deepEqual(visible(set_filter(state, "Active")).map(idOf), [2])
assert.deepEqual(visible(set_filter(state, "Completed")).map(idOf), [1])
assert.deepEqual(visible(set_filter(state, "All")).map(idOf), [2, 1])

// clear_completed: drops completed todos, keeps the rest.
assert.deepEqual(todos(clear_completed(state)).map(idOf), [2])

// remove: drops one todo.
assert.deepEqual(todos(remove(state, 2)).map(idOf), [1])

// restore: rebuilds a state from a host-built Todos chain,
// preserving order, next_id and filter — the host's localStorage
// round trip. A Todos value is a plain object of one-argument
// functions, so the host can build one exactly as SEQ does.
const makeTodos = (entries) => entries.reduceRight(
  (tail, todo) => ({ head: () => todo, tail: () => tail, is_nil: () => FALSE }),
  { head: () => null, tail: () => null, is_nil: () => TRUE })
const restored = store.restore(makeTodos(todos(state)))(state.next_id({}))(filterTag("Completed"))
assert.deepEqual(todos(restored).map(idOf), [2, 1])
assert.deepEqual(todos(restored).map(done), [false, true])
assert.equal(restored.next_id({}), state.next_id({}))
assert.equal(restored.filter({}).$T, "Completed")

// Purity: the same inputs give the same answer, and inputs are not
// mutated by a transition.
const again = add(empty, "Buy milk")
assert.deepEqual(todos(again).map(idOf), [1])
assert.deepEqual(todos(empty), [])

console.log("smoke ok: the SEQ to-do core behaves")
