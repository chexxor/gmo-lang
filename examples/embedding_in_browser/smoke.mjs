// Headless smoke test for the compiled EYG rules core.
// Run: node examples/embedding_in_browser/smoke.mjs
//
// The page and this test use the same integration: evaluate the compiled
// file's text; its last expression is the rules record.
import { readFileSync } from "node:fs"
import { strict as assert } from "node:assert"

const here = new URL(".", import.meta.url)
const src = readFileSync(new URL("rules.js", here), "utf8")
const rules = eval(src)

// EYG curries, and the compiled functions keep that shape: they take one
// argument and return a function. Apply them one at a time.
// EYG lists are cons-pairs, not JS arrays: [40, 42, 99] is [40, [42, [99, []]]].
const toEygs = (xs) => xs.reduceRight((tail, x) => [x, tail], [])

// judge: the three verdicts.
assert.equal(rules.judge(30)(42), "higher")
assert.equal(rules.judge(90)(42), "lower")
assert.equal(rules.judge(42)(42), "correct")
// judge is pure: same inputs, same answer.
assert.equal(rules.judge(30)(42), rules.judge(30)(42))

// tally: a win stops at the correct guess, even with later guesses.
const win = rules.tally(toEygs([40, 42, 99]))(42)
assert.equal(win.count, 2)
assert.equal(win.won.$T, "True")

// tally: a loss counts every guess.
const loss = rules.tally(toEygs([1, 2]))(42)
assert.equal(loss.count, 2)
assert.equal(loss.won.$T, "False")

// tally: no guesses, no win. [] is the empty EYG list.
const none = rules.tally([])(42)
assert.equal(none.count, 0)
assert.equal(none.won.$T, "False")

console.log("smoke ok: the EYG rules core behaves")