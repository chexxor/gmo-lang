---
name: Party picker
description: Roll dice and flip coins with the Random and Flip effects.
languages: EYG, GMO
group: Tutorials
order: 43
---

# Party picker

Chance is an effect, not a global state: `Random` and `Flip` ask
the runtime for a fresh value each time, and the policy decides
whether they may answer.

```sh
eyg run -c '
let dice = !int_add(perform Random(6), 1)
perform StandardOut(!string_append("you rolled ", !int_to_string(dice)))
'
```

```sh
eyg run -c '
match perform Flip({}) {
  True({}) -> { perform StandardOut("heads\n") }
  False({}) -> { perform StandardOut("tails\n") }
}
'
```

`Random(6)` returns 0–5, so adding 1 makes a die. `Flip` returns a
tagged `True({})` or `False({})` — match on the tag, as with every
other effect.

Build the picker: draw a die, then use `!list_pop` on a guest list to
take the first name, and roll again until the list is empty — a
fold over the list, printing one name per roll. The list shrinks
each round, so the draw is without replacement by construction.
