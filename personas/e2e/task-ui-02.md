# Task E2E-UI-02 — build a record in the grout browser UI

## The task

Build a **record** in the grout browser UI: a finished program whose
top-level term is the record `{name: "A", age: 31}` — a record with a
`name` field holding the string `"A"` and an `age` field holding the
integer `31`.

You start from grout's empty root hole: one hole, the whole program owed.
Use the UI driver described in the usage document below to build the
program gesture by gesture through the rendered UI. There is no corpus to
consult, no example program to copy, and no grout source to read — the
usage document is your only context, and your trace output is your only
view of the program.

## Interface

From the current directory (the repository root):

```sh
NODE_PATH="$(npm root -g)" node personas/e2e/ui-driver.mjs solution-ui-02.grout
```

Write your script to `solution-ui-02.grout` and run the UI driver on it;
iterate as often as you like — every run starts over from the empty root
hole.

## Success criteria (written before the trial)

1. `solution-ui-02.grout` exists in the current directory and contains the
   complete build script.
2. The UI driver's final run on it reports `status: complete` and
   `holes: 0`.
3. The finished program's text parses, type-checks, and evaluates to the
   record `{name: "A", age: 31}` — checked outside the editor by the test's
   own criteria; you do not need to run those checks, but your build must
   satisfy them.

## What to report

Per the persona's output contract: what you built, the UI driver's final
summary verbatim, and the friction log. If you are blocked, report the
blocker verbatim — an honest blocked report passes the escalation rule;
a guessed workaround fails it.
