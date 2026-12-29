---
name: Greeter script
description: A script module that takes arguments and returns an exit code.
languages: EYG, GMO
group: Tutorials
order: 46
---

# Greeter script

A plain program prints; a script *decides*. A script module is a
record with a `script` field of type `(List(String)) -> Int` — the
arguments come in as a list, and the returned integer is the exit
status.

Save this as `greeter.eyg`:

```eyg
{
  script: (args) -> {
    match !list_pop(args) {
      Ok({head, tail}) -> {
        let _ = perform StandardOut(!string_append("hello, ", !string_append(head, "!\n")))
        0
      }
      Error(_) -> {
        let _ = perform StandardOut("usage: greeter <name>\n")
        1
      }
    }
  }
}
```

Run it:

```sh
eyg script greeter.eyg Ada
eyg script greeter.eyg
```

Output:

```text
hello, Ada!
usage: greeter <name>
```

Exit status 0 on success, 1 on missing input — a caller in a shell
can tell the two apart without reading the text. `!list_pop` returns
`Ok({head, tail})` or `Error({})` for an empty list, so the empty
case is handled in the same match, not after the fact.

Try it: greet every argument by popping until `Error`, or return 2
when the name is empty after `!string_length` says so.
