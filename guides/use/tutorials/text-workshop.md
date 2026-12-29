---
name: Text workshop
description: Turn a list of words into a shouting report with pure builtins.
languages: EYG, GMO
group: Tutorials
order: 40
---

# Text workshop

A five-minute project: take a list of words and build a report from
it. No files, no network — just builtins, which makes it a good first
look at how EYG composes.

```sh
eyg eval -c '
let shout = (words) -> {
  !list_fold(words, "", (word, acc) -> {
    !string_append(acc, !string_uppercase(!string_append(word, " ")))
  })
}
shout(["hello", "eyg", "world"])
'
```

Output:

```text
HELLO EYG WORLD 
```

What happened: `!list_fold` walks the list once, carrying an
accumulator string. Each step uppercases the word, adds a space, and
appends it to what came before. There is no `map` or `each` builtin —
folds are the one iteration shape, and they cover everything.

Try changing it: split a sentence on spaces with `!string_split`
(which returns `{head, tail}` — rebuild a list as `[head, ..tail]`),
then shout only the words that start with `!string_starts_with`.
