---
name: Countdown
description: Count down with recursion and Sleep — a program with a heartbeat.
languages: EYG, GMO
group: Tutorials
order: 44
---

# Countdown

EYG has no loops. It has `!fix`, which hands a function itself so
it can call itself again — recursion is the loop, and `Sleep` gives
it a heartbeat.

```sh
eyg run -c '
let count_down = !fix((self, n) -> {
  match !int_compare(n, 0) {
    Eq(_) -> { perform StandardOut("go\n") }
    | (_) -> {
      let _ = perform StandardOut(!string_append(!int_to_string(n), "\n"))
      let _ = perform Sleep(10)
      self(!int_subtract(n, 1))
    }
  }
})
count_down(2)
'
```

Output:

```text
2
1
go
```

The `match` on `!int_compare` is the exit test; the recursive call
is the next iteration. Raise the `Sleep` argument to 1000 for a
one-second-per-step countdown, or print the current `Now({})`
millisecond reading beside each number to watch the wall clock move.
