---
name: EYG in a browser
description: Embed EYG in a web page - native JavaScript runs the page while EYG keeps the rules you can trust, shown with a small game.
group: Start here
order: 35
---

# EYG in a browser

You're building a web page. Most of it is ordinary web code - buttons, input, the
random secret a game hides from the player. But there's one part you really want
to be *right*: the rules. The logic that judges a guess, keeps a score, or decides
when the game ends. That's the part you don't want to get wrong, and the part you
would most like to trust.

EYG's answer is to embed, not replace. You don't rewrite the page in EYG. You
write the trustworthy rules in EYG, compile them to plain JavaScript, and call
them from the page. The native code stays native; EYG lives inside it where it
matters.

This guide shows exactly that with the smallest possible game: **Higher or
Lower**. Guess a number between 1 and 100. The page is native JavaScript. The
rules that judge your guesses and keep score are EYG.

## Two languages, one game

Here is the division of labour, stated plainly:

- **Native JavaScript** owns everything around the rules: drawing the page,
  reading clicks and typing, the game loop, and the random secret. This is the
  turf web code already knows.
- **EYG** owns the part that must be reliable: the rules core. It judges each
  guess - higher, lower, or correct - and replays the whole history of guesses to
  decide the authoritative result. EYG performs no effects and touches nothing;
  it just computes.

You are not replacing the page's language with EYG. You are embedding EYG where
trust matters, and letting it collaborate with the native code around it.

## The rules core, in EYG

The whole rules core is two functions. The first is `judge`, which says what the
player hears after a guess.

```eyg
// judge says what the player hears after a guess: the secret is
// higher than the guess, lower, or the guess is correct.
let judge = (guess, secret) -> {
  match !int_compare(guess, secret) {
    Lt(_) -> { "higher" }
    Gt(_) -> { "lower" }
    Eq(_) -> { "correct" }
  }
}
```

`judge` is pure. It takes a guess and a secret and answers with one of three
words. No effects, no host, no hidden state - which is exactly why you can trust
it. The same inputs always give the same answer, and you can test it without a
browser.

The second function, `tally`, is the referee. When the player stops, the page
hands it the whole history of guesses, and it replays them to decide whether the
player won and how many guesses it took.

```eyg
// tally replays a whole history of guesses and answers authoritatively:
// did the player win, and how many guesses did it take. The page keeps
// the history; the rules decide the result.
let tally = (guesses, secret) -> {
  !list_fold(guesses, {won: False({}), count: 0, done: False({})}, (guess, acc) -> {
    match !equal(acc.done, True({})) {
      True({}) -> { acc }
      False(_) -> {
        match !equal(judge(guess, secret), "correct") {
          True({}) -> { {won: True({}), count: !int_add(acc.count, 1), done: True({})} }
          False(_) -> { {won: False({}), count: !int_add(acc.count, 1), done: False({})} }
        }
      }
    }
  })
}
```

Notice that `tally` decides the result authoritatively. The page could keep its
own idea of the score, but it doesn't have to - it asks EYG, and EYG's answer is
the one that counts.

The last chunk is small: it gathers the two functions into a record, the API a
host evaluates to get at the rules.

```eyg
let rules = {judge, tally}
rules
```

## This page is a literate program

The code blocks above are not copies typed into prose. This page is woven from a
single file - [`guides/embedding_in_browser.lit`](embedding_in_browser.lit) -
where prose and EYG code live interleaved, in the tradition of Knuth's WEB and
noweb.

In that file, each block above is a named chunk: it runs from a line `<<judge>>=`
to a line that is just `@`. Everything between is the code, exactly as you see
it. Everything outside the chunks is the prose you are reading now.

Two tools read that one file:

- **Tangle** extracts the chunks into runnable EYG:
  [`guides/embedding_in_browser.eyg`](embedding_in_browser.eyg). That is the
  file the compiler eats.
- **Weave** renders the readable page:
  [`guides/embedding_in_browser.md`](embedding_in_browser.md). That is this
  document.

From the repository root:

```sh
eyg script eyg_packages/literate/cli.eyg build guides/embedding_in_browser.lit
eyg script eyg_packages/literate/cli.eyg check guides/embedding_in_browser.lit
```

`build` rewrites the two derived files; `check` changes nothing and fails if
they are stale against the literate source. The repository's test suite runs
`check` over every literate file it finds, so this page cannot drift from the
code it shows - if you edit a chunk, the suite fails until you rebuild.

## Compile it to JavaScript

EYG compiles to plain JavaScript with one command:

```sh
eyg compile guides/embedding_in_browser.eyg > examples/embedding_in_browser/rules.js
```

The compiled file is self-contained: a small runtime at the top, and at the very
bottom the rules record. The last thing it does is evaluate to that record, so
getting the API is just evaluating the file's text:

```js
let rules = eval(compiledSource)
// rules.judge and rules.tally are ready to call
```

No bundler, no module system, no server round-trips beyond fetching the file.
Compile once, call forever.

## Let the page call it

There are two small differences between how EYG and JavaScript shape things, and
you adapt them once, at the edge:

1. **EYG curries every function.** A compiled EYG function takes one argument and
   returns a function. So it is `judge(guess)(secret)`, not `judge(guess, secret)`.
2. **EYG lists are cons-pairs**, not JS arrays. `[40, 42, 99]` is really
   `[40, [42, [99, []]]]`, and the empty list is `[]`.

Both are handled with a couple of lines, so the rest of the page reads like
ordinary native code:

```js
// One-time edge adapters. Everything below reads like native JS.
const toEygs = (xs) => xs.reduceRight((tail, x) => [x, tail], [])
const judge = (guess, secret) => rules.judge(guess)(secret)
const tally = (guesses, secret) => rules.tally(toEygs(guesses))(secret)
```

That is the entire integration. The page fetches the compiled file, evaluates
it, wraps the two functions, and the game is live.

## The game around the rules

With the rules in hand, the page is just web code. The secret is random - that is
native, not EYG:

```js
secret = 1 + Math.floor(Math.random() * 100)
```

Each guess is judged by EYG, and when it is correct the authoritative result comes
from EYG replaying the history:

```js
const verdict = judge(guess, secret)
if (verdict === "correct") {
  const summary = tally(history, secret)
  const won = summary.won.$T === "True"
  // announce the win and the guess count
} else {
  say(verdict === "higher" ? "Higher." : "Lower.")
}
```

The `.$T` is how a compiled EYG boolean crosses into JavaScript: EYG's `True` and
`False` arrive as `{$T: "True"}` and `{$T: "False"}`. One more edge detail,
adapted once, and the page never thinks about it again.

The full page - the buttons, the input, the history line - is
[`examples/embedding_in_browser/index.html`](../examples/embedding_in_browser/index.html).
It is deliberately small: one screen, no assets, no build step beyond the compile
above.

## Run it

The page loads the compiled rules with `fetch`, which needs `http`, not `file://`,
so serve the folder with any static server:

```sh
cd examples/embedding_in_browser
python3 -m http.server 8000
# open http://localhost:8000
```

Click **New game**, guess a number, and watch the EYG rules do the judging.

## Prove it without a browser

You don't need to click to trust the rules. The same integration - evaluate the
compiled file's text - works headlessly in Node, so a smoke test can drive the
EYG logic directly:

```js
import { readFileSync } from "node:fs"
const rules = eval(readFileSync("rules.js", "utf8"))

assert.equal(rules.judge(30)(42), "higher")
assert.equal(rules.judge(90)(42), "lower")
assert.equal(rules.judge(42)(42), "correct")
```

[`examples/embedding_in_browser/smoke.mjs`](../examples/embedding_in_browser/smoke.mjs)
runs the whole set: the three verdicts, a win that stops at the correct guess, a
loss that counts every guess, and the empty history. If the rules ever drift, this
test fails - no browser required.

## What you just did

You didn't replace the page's language. You took the one part that had to be
right, wrote it in EYG, compiled it to plain JavaScript, and let it collaborate
with the native code around it. That is the whole pattern: **native JavaScript
runs the page; EYG keeps the rules.**

From here the same shape scales. Any pure, trustworthy logic - a rules engine, a
scoring system, a validator - can live in EYG and be called from any host that can
evaluate JavaScript.
