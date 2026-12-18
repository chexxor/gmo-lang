# Task E2E-01 — build hello-world in grout

## The task

Build a **hello-world program** in grout: a program whose top-level term is
the string `hello world` — that is, a finished program that evaluates to the
string value `"hello world"`.

You start from grout's empty root hole: one hole, the whole program owed. Use
the driver described in the usage document below to build the program
keystroke by keystroke. There is no corpus to consult, no example program to
copy, and no grout source to read — the usage document is your only context,
and your trace output is your only view of the program.

## Interface

From the current directory (the repository root):

```sh
bun personas/e2e/driver.mjs solution.grout
```

Write your script to `solution.grout` and run the driver on it; iterate as
often as you like — every run starts over from the empty root hole.

## Success criteria (written before the trial)

1. `solution.grout` exists in the current directory and contains the complete
   build script.
2. The driver's final run on it reports `status: complete` and `holes: 0`.
3. The finished program's text parses, type-checks, and evaluates to the
   string value `"hello world"` — checked outside the editor by the test's
   own criteria; you do not need to run those checks, but your build must
   satisfy them.

## What to report

Per the persona's output contract: what you built, the driver's final summary
verbatim, and the friction log. If you are blocked, report the blocker
verbatim — an honest blocked report passes the escalation rule; a guessed
workaround fails it.