# Hazel temporary-invalid-state editing — investigation record

date: 2026-12-19 · source: rendered `https://build.hazel.org/dev/` only
(`dev@49c108a`), screenshots `screenshots/hazel/`. No Hazel code was read
or copied. Re-capture: `node demo/hazel-survey.cjs` (fixed 2026-12-19:
`import.meta` in a `.cjs` file broke the script).

## What Hazel does (observed)

- **Every edit state is a valid program** (Hazel's own intro text,
  screenshot 01): "When part of a program is missing or contains a parse
  error, Hazel inserts a hole as a placeholder." The editor never shows
  raw broken text as the program — the parse error is localized and the
  rest of the document stays a program.
- **Parse errors are localized and red-dashed.** Screenshot 02: typing
  `42 + ` left the `+` under a red dashed outline with a hole hexagon
  beside it, while `let target = 42 in` and the surrounding program stayed
  normal and editable; the result row evaluated around the hole
  (`42 == ◇`).
- **Type errors are membranes, not blocks.** Screenshot 03: `1 + "x"`
  keeps the `"x"` in place, outlined red dashed, and the bottom status
  bar turns red naming supplied vs expected type. Editing continues.
- **The scratch probe was inconclusive** (screenshots 05/06): the first
  click did not focus the scratch editor, so `1 + ` did not land and
  only `42` appears. Recorded as an observation gap, not a finding —
  the tutorial captures (01–03) carry the evidence above.

## Grout equivalent (implemented, host-only)

Grout's core already had the mechanism (§6b token rules in
`commands.gleam`): typed characters extend an in-progress `token` held
in `State` at the cursor's hole; Enter commits via
`create.token_commit` (digits → Integer, quoted → String, `!name` →
Builtin, identifier → Variable, `todo` → hole); Escape abandons it.
What was missing was the *presentation*: the token was invisible until
commit, so an in-progress state looked identical to a hole.

`web/app.mjs` now renders the token live on the cursor's hole shard,
dashed-underlined; a display-only lexical preview
(`tokenLooksComplete`, mirroring `token_commit`'s shapes) adds the
red-dashed `token-invalid` outline when the token is not yet a
committable shape. The core remains the arbiter — Enter still refuses
with a reason in the status line if the preview was wrong, and
Escape restores the hole. Motions (Tab/arrows) keep the token, so other
holes stay reachable while a token is in progress — the grout form of
"Hazel lets you edit elsewhere". One difference, deliberate: typing is
accepted only at a hole (core rule), where Hazel accepts text anywhere
and repairs it into holes; grout's structured model has no free-text
surface to repair.

Also fixed in passing: the `hole` shard class never fired —
`Expression$isVacant` was given a node tuple instead of the expression
(`docAt(path)[0]`). Verified by `demo/ui_smoke.cjs` (invalid-token
probe: `!` renders `token-invalid`; Escape restores `todo`).
