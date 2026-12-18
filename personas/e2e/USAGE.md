# Using the grout headless driver

Why this document exists: grout is a structured editor for EYG programs — you
edit a program as a tree of holes, never as text — and the headless driver is
its keyboard. This document is the complete interface description: what the
driver is, what a keystroke script looks like, every key it understands, and
how you know when a program is complete. It contains everything you need;
there is no other grout context to consult.

## The model in one paragraph

A grout program is a tree with **holes** (`Vacant` nodes) where work is still
owed. You start from the **empty root hole**: one hole, the whole program
owed. Every keystroke either moves the cursor, edits the in-progress token, or
inserts a structure at the cursor's position. The driver runs a whole script
in one go, from the empty root hole, and stops at the first keystroke that is
refused — telling you why. A program is **complete** when it has no holes left.

## The driver

From the repository root, run:

```sh
bun personas/e2e/driver.mjs <script-file>
```

The driver prints one line per keystroke — the key, whether it landed, and the
program's projected text after it — then a summary:

```
---
status: complete        # or: refused
keys: 14
holes: 0                # unfinished spots remaining
text: "..."             # the program, projected
```

- `status: complete` with `holes: 0` means the script ran to the end and the
  program has no holes left.
- `status: refused` means a keystroke did not land; `reason` says why, and the
  script stops there. Refusals are normal: they tell you a key was pressed
  where it cannot apply. Edit the script and run it again — every run starts
  over from the empty root hole, so a script is always the complete build.
- Exit code 0 = completed, 1 = refused, 2 = the script itself has an error
  (bad command name, missing argument), 3 = the environment is not set up.

Your iteration loop: write the script, run it, read the trace, fix the
script, run it again.

## The script format

One command per line. `#` starts a comment; blank lines are ignored. Argument
commands take their argument after the command name (everything after the
first space, up to end of line).

### Motion keys (the cursor)

| line | what it does |
|---|---|
| `right` | next position in the program |
| `left` | previous position |
| `up` | move up to the enclosing node |
| `expand` | widen the selection to the enclosing node |
| `shrink` | narrow the selection |
| `tab` | next hole |
| `shift-tab` | previous hole |

### The token (typing text)

| line | what it does |
|---|---|
| `char <text>` | type `<text>` at the cursor's hole — each character extends the in-progress token. Typing only works at a hole. |
| `enter` | commit the in-progress token: its lexical shape decides what it becomes (digits → a number, a quoted `"..."` → a string, `!name` → a builtin call, an identifier → a variable) |
| `escape` | abandon the in-progress token |

### Insert commands (structure at the cursor)

| line | what it does |
|---|---|
| `int <n>` | insert the number `<n>` |
| `string <text>` | insert the string `<text>` |
| `var <name>` | insert a variable reference |
| `builtin <name>` | insert a builtin call, e.g. `!string_append` |
| `ref <location>` | insert a reference to `<location>` |
| `tagged <label>` | insert a tagged value |
| `field <label>` | insert a field access |
| `overwrite <label>` | insert a record update |
| `empty` | insert an empty record |
| `nocases` | insert an empty match chain |
| `hole` | insert a new hole |
| `spread` | turn a list tail into a spread |
| `else` | turn a match chain's empty terminator into an else branch |
| `split` | hollow out the structural term at the cursor |
| `abstract <name>` | bind the term at the cursor to `<name>` |
| `sibling <label>` | insert a sibling hole |
| `member <kind> <label>` | insert a chain member: kind is `record`, `list`, `match` or `argument` |
| `wrap <kind> <label>` | wrap the term at the cursor: kind is `lambda`, `list`, `record`, `let`, `apply_fun`, `apply_arg` or `match` |

## A worked loop (a number, not the task)

To build a program that is just the number `42`:

```
# build: 42
char 4
char 2
enter
```

Run it: the trace shows the token growing at the hole, `enter` committing it
to a number, and the summary shows `holes: 0` — the program is complete. The
same number could be inserted whole with `int 42`; the insert commands exist
for structure, the token for text.

## What "complete" means, and what it does not

`holes: 0` means every hole is filled — the document is a finished program.
It does not claim anything about what the program means: whether the finished
program is well-typed, what it evaluates to, or whether it is the program you
wanted are checked outside the editor, by the task's own criteria. Your job is
the build: from the empty root hole, to a complete program, with the trace as
your only view.