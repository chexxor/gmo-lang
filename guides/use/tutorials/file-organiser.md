---
name: File organiser
description: List a directory, filter the names, and print a tidy report.
languages: EYG, GMO
group: Tutorials
order: 41
---

# File organiser

A tiny inventory tool: look inside a directory and print each entry
on its own line. Effects do the touching; folds do the tidying.

```sh
eyg run -c '
match perform ReadDirectory("/tmp/eyg-tut-dir") {
  Ok(entries) -> {
    perform StandardOut(!list_fold(entries, "", (entry, acc) -> {
      !string_append(acc, !string_append(entry.name, "\n"))
    }))
  }
  Error(reason) -> { perform StandardOut(reason) }
}
'
```

Output (for a directory holding `alpha.txt` and `beta.md`):

```text
alpha.txt
beta.md
```

`ReadDirectory` returns `Ok` with a list of `{name, type}` records or
`Error` with a reason — always match on it, never assume. The fold
turns the list into one printable string.

Make it yours: keep only entries whose name ends with `!string_ends_with(name, ".txt")`,
then `perform WriteFile` the filtered list to a `report.txt` with
`!string_to_binary` as the contents.
