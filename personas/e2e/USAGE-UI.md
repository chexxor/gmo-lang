# Using the grout browser UI

Why this document exists: grout is a structured editor for EYG programs —
you edit a program as a tree of holes, never as text — and the browser UI
is its visible surface. This document is the complete interface
description: what the UI shows, what each control does, and how you know
when a program is complete. It contains everything you need; there is no
other grout context to consult.

## The model in one paragraph

A grout program is a tree with **holes** (`todo`) where work is still owed.
You start from the **empty root hole**: one hole, the whole program owed.
Every gesture either moves the cursor, edits the in-progress token, or
inserts a structure at the cursor's position. A program is **complete**
when it has no holes left. The result panel below the canvas is derived
from the document, never stored — it shows what the current program
evaluates to, or where and why it stopped.

## The UI

From the repository root, run:

```sh
NODE_PATH="$(npm root -g)" node personas/e2e/ui-driver.mjs <script-file>
```

The driver starts the shell, performs each gesture in a real browser
(clicks, field fills, keystrokes), and prints one line per gesture plus a
summary:

```
---
status: complete        # or: refused / incomplete
keys: 5
holes: 0                # unfinished spots remaining
text: "..."             # the program, projected
```

Exit code 0 = completed with no holes, 1 = refused or incomplete,
2 = the script itself has an error, 3 = the environment is not set up.
Every run starts from the empty root hole, so a script is always the
complete build.

## The script format

One gesture per line. `#` starts a comment; blank lines are ignored. Each
verb below maps to the same-named control in the UI:

| line | what happens in the UI |
|---|---|
| `left` / `right` / `up` | click the ← / → / ↑ motion button |
| `tab` / `shift-tab` | click the tab / shift-tab button (next / previous hole) |
| `expand` / `shrink` | click the expand / shrink button |
| `char <text>` | type `<text>` at the cursor's hole, character by character |
| `enter` | press Enter — commit the in-progress token (digits → number, `"..."` → string, `!name` → builtin, identifier → variable) |
| `escape` | press Escape — abandon the in-progress token |
| `int <n>` | type `<n>` into the label field, click **int** |
| `string <text>` | type `<text>` into the label field, click **string** |
| `var <name>` | type `<name>` into the label field, click **var** |
| `member <kind> <label>` | choose `<kind>` (record, list, match, argument) in the member picker, type `<label>`, click **member** |
| `wrap <kind> <label>` | choose `<kind>` (lambda, list, record, let, apply_fun, apply_arg, match) in the wrap picker, type `<label>`, click **wrap** |
| `empty` / `nocases` / `hole` / `else` | click the matching button |
| `delete` / `undo` / `redo` | click the matching button |

The canvas shows one clickable shard per token; the selected shard is
highlighted and holes render in red. The status line reports
`holes: N`, the selection, and any refusal with its reason.

**Keyboard-only editing.** Every gesture above is reachable from the
keyboard; the buttons and pickers are the discoverable equivalent, not
the only path. Motions: arrows, Tab / Shift+Tab, Ctrl+Z / Ctrl+Shift+Z
(undo/redo), Delete or Backspace (delete at cursor), Ctrl+Alt+. (expand),
Ctrl+Alt+, (shrink). Leaf values are typed at a hole and committed with
Enter (see below). Structure gestures start with a chord, then a kind
key, then a typed label, then Enter:

| chord | gesture | kind keys |
|---|---|---|
| Ctrl+Alt+W | wrap | `r` record, `l` lambda, `s` list, `t` let, `a` apply_fun, `g` apply_arg, `m` match |
| Ctrl+Alt+M | member | `r` record, `l` list, `m` match, `a` argument |
| Ctrl+Alt+F | fill (membrane) | type a whole term, Enter — parsed by the editor |
| Ctrl+Alt+E / H / N / O / D | empty / hole / nocases / else / delete | — |

While a chord gesture waits for its label, Backspace edits the label
and Escape cancels it. The status line shows what it is waiting for.

**Typing at a hole (in-progress state).** Typed characters collect as
an in-progress token shown live on the hole, dashed-underlined, and
named in the status line (`token: "..."`). While a token is in
progress you may move to other holes with Tab/arrows — the token
stays put. A token that is not yet a committable shape (digits, a
quoted string, `!name`, an identifier, or `todo`) is outlined red
and dashed, exactly at that hole, like Hazel's parse-error highlight;
the rest of the document is unaffected. Enter commits the token
(digits → number, `"..."` → string, `!name` → builtin, identifier →
variable); Escape abandons it and restores the hole. A commit the
editor rejects is reported in the status line with its reason — the
red outline is a preview, the editor's refusal is the decision.

## A worked example (a record, not the task)

```
# build {name: "A", age: 31}
empty
member record name
string A
member record age
int 31
```

Run it: the canvas grows member by member, the status line reaches
`holes: 0`, and the result panel shows the record's value.

## What "complete" means, and what it does not

`holes: 0` means every hole is filled — the document is a finished
program. It does not claim anything about what the program means: whether
the finished program is well-typed or evaluates to what you wanted is
checked outside the editor, by the task's own criteria. Your job is the
build: from the empty root hole, to a complete program, with the trace as
your only view.
