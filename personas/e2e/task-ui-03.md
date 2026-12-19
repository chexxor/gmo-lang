# Task E2E-UI-03 — build a let binding in the grout browser UI

## The task

Build a **let binding** in the grout browser UI: a finished program that
binds the name `x` to the integer `5` and then evaluates to `x` — that is,
a program whose top-level term is `let x = 5` followed by the variable
`x` as its body, evaluating to the integer `5`.

You start from grout's empty root hole: one hole, the whole program owed.
Use the UI driver described in the usage document below to build the
program gesture by gesture through the rendered UI. There is no corpus to
consult, no example program to copy, and no grout source to read — the
usage document is your only context, and your trace output is your only
view of the program.

## Interface

From the current directory (the repository root):

```sh
NODE_PATH="$(npm root -g)" node personas/e2e/ui-driver.mjs solution-ui-03.grout
```

Write your script to `solution-ui-03.grout` and run the UI driver on it;
iterate as often as you like — every run starts over from the empty root
hole.

## Success criteria (written before the trial)

1. `solution-ui-03.grout` exists in the current directory and contains the
   complete build script.
2. The UI driver's final run on it reports `status: complete` and
   `holes: 0`.
3. The finished program's text parses, type-checks, and evaluates to the
   integer `5` — checked outside the editor by the test's own criteria;
   you do not need to run those checks, but your build must satisfy them.

## What to report

Per the persona's output contract: what you built, the UI driver's final
summary verbatim, and the friction log. If you are blocked, report the
blocker verbatim — an honest blocked report passes the escalation rule;
a guessed workaround fails it.
