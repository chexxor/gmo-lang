---
name: seq errors
description: Diagnostic formats, exit codes, and how parse and check errors are reported.
group: Use
order: 120
languages: SEQ
---
# seq errors

Why this document exists: when a seq program fails, the message
tells you whether the lexer, parser or checker rejected it, and
where. This page is the reference for those diagnostics.

## Exit codes

| Code | Meaning |
| --- | --- |
| `0` | Success |
| `1` | Read or compile error (parse, check, or runtime) |
| `2` | Usage error — unknown flag, bad `--runtime`, missing engine |

## Parse errors

Parse errors carry a byte span (`... at N..M`) and print a source
excerpt with the offending bytes marked:

```seq-fail
let x: Int = ;
x
```

Rendering lives in `seq/diagnostics.gleam`; golden tests in
`test/seq/golden_test.gleam` pin the exact output.

## Check errors

Check errors name the rule that failed — for example a type
mismatch or a linearity violation:

```seq-fail
let x: Int = "hi"
x
```

```seq-fail
let linear x: Int = 41
!int_add(x, x)
```

The second program is rejected because a `linear` binding must
be used exactly once. `--format json` renders every diagnostic as
JSON instead of text.

## Runtime errors

`run`/`eval` compile first (so you still get real diagnostics),
then evaluate. A runtime error prints the break reason and exits
1; inside the sandbox it crosses back through the `seq.log`
host function. See [compiling-to-javascript.md](compiling-to-javascript.md).
