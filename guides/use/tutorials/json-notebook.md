---
name: JSON notebook
description: Parse a JSON note and fingerprint it with a hash.
languages: EYG, GMO
group: Tutorials
order: 45
---

# JSON notebook

Two host helpers, `DecodeJSON` and `Hash`, do the heavy lifting.
Both are deterministic — same input, same answer, every runtime —
so they need no policy permission to run.

```sh
eyg run -c '
match perform DecodeJSON(!string_to_binary("{\"name\": \"Ada\"}")) {
  Ok(events) -> {
    perform StandardOut(!int_to_string(!list_fold(events, 0, (event, acc) -> { !int_add(acc, 1) })))
  }
  Error(reason) -> { perform StandardOut(reason) }
}
'
```

Output: `3` — the parser flattens JSON into a list of small events
(object, field, value), and the fold counts them.

```sh
eyg run -c '
let digest = perform Hash({algorithm: SHA256({}), bytes: !string_to_binary("abc")})
perform StandardOut(!string_append("digest bytes: ", !int_to_string(!binary_size(digest))))
'
```

Output: `digest bytes: 32` — a SHA-256 digest is always 32 bytes,
whatever you hash.

Turn it into a notebook: decode a note, count its events, hash the
original text, and `WriteFile` a line pairing the two. Same note
in, same fingerprint out — change one word and the digest changes
completely, which is exactly what a fingerprint is for.
