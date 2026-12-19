# Task E2E-UI-04 — build hello-world in the grout browser UI, keyboard only

## The task

Build a **hello-world program** in the grout browser UI: a program whose
top-level term is the string `hello world` — a finished program that
evaluates to the string value `"hello world"`.

**Keyboard only.** Every gesture must be a keystroke: run the UI driver
with `--keyboard-only`, and write your script so the driver performs it
with keystrokes alone — no clicks, no field fills, no picker selects.
You start from grout's empty root hole: one hole, the whole program owed.
Use the UI driver described in the usage document below to build the
program gesture by gesture through the rendered UI. There is no corpus to
consult, no example program to copy, and no grout source to read — the
usage document is your only context, and your trace output is your only
view of the program.

## Interface

From the current directory (the repository root):

```sh
NODE_PATH="$(npm root -g)" node personas/e2e/ui-driver.mjs solution-ui-04.grout --keyboard-only
```

Write your script to `solution-ui-04.grout` and run the UI driver on it
with `--keyboard-only`; iterate as often as you like — every run starts
over from the empty root hole.

## Success criteria (written before the trial)

1. `solution-ui-04.grout` exists in the current directory and contains the
   complete build script.
2. The UI driver's final run on it (with `--keyboard-only`) reports
   `status: complete` and `holes: 0`.
3. The finished program's text parses, type-checks, and evaluates to the
   string `"hello world"` — checked outside the editor by the test's own
   criteria; you do not need to run those checks, but your build must
   satisfy them.

## What to report

Report the script you wrote, the driver's final summary, and whether
the build completed. Do not claim a result the driver's output does not
show.
