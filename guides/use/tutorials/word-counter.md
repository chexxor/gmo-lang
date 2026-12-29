---
name: Word counter
description: Write a note, read it back, and count its lines.
languages: EYG, GMO
group: Tutorials
order: 42
---

# Word counter

This program writes a note, reads it back, and counts its lines —
the whole read-write loop in one run, with no setup.

```sh
eyg run -c '
let _ = perform WriteFile({path: "/tmp/eyg-tutorial-note.txt", contents: !string_to_binary("hello eyg\nsecond line\n")})
match perform ReadFile({path: "/tmp/eyg-tutorial-note.txt", offset: 0, limit: 1000000}) {
  Ok(bytes) -> {
    match !string_from_binary(bytes) {
      Ok(text) -> {
        let split = !string_split(text, "\n")
        let lines = [split.head, ..split.tail]
        let count = !list_fold(lines, 0, (line, acc) -> { !int_add(acc, 1) })
        perform StandardOut(!string_append("lines: ", !int_to_string(count)))
      }
      Error(_) -> { perform StandardOut("not utf-8\n") }
    }
  }
  Error(reason) -> { perform StandardOut(reason) }
}
'
```

Output:

```text
lines: 3
```

Three conversions, each one explicit: bytes to text with
`!string_from_binary`, text to lines with `!string_split` (a
`{head, tail}` pair, rebuilt as a list), and lines to a count with a
fold. Nothing is implicit — when a conversion can fail, the `match`
says so.

Stretch it: count words by splitting on a space instead, or keep
only non-empty lines by filtering inside the fold's accumulator.
