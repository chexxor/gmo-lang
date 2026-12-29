---
name: m5-binder-audit
description: Pre-M5 binder audit of examples/macros/ and guides/use/macros.md at M5, before declarative-form removal (plan §4.2).
date: 2026-12-26
---

# Pre-M5 binder audit

Audit run 2026-12-26, after the M3 rewrite, before deleting
the declarative form from `expand.gleam`.

Commands:

```
grep -rn '{macro:\|_instance\|guard:' examples/macros/ guides/use/macros.md
grep -rln '{macro:' --include='*.eyg' --include='*.md' .   (excluding build/)
```

Result: no hits in `examples/macros/` or `guides/use/macros.md`.
Both examples and the guide's first fence are in transformer
form after M3; there is no declarative template left to
audit, and therefore no template with a template variable in
binder position. Nothing is kept on the declarative form,
and no behaviour is lost by the M5 removal. The only
remaining `{macro:` occurrences in the tree are historical
records: `notes/transformer-macros-plan.md`,
`notes/userland-macros-plan.md`, archived goal files, and
handoff/STATE notes.

The 17 definition-driven tests in
`languages/gmo/packages/gleam_analysis/test/eyg/analysis/macro_/expand_test.gleam`
were retired with the form they tested (§4.3); transformer
coverage lives in `transformer_collect_test.gleam`,
`syntax_encoding_test.gleam`, and the CLI
`transformer_test.gleam` / `imported_transformer_test.gleam`.
`True`/`False` sugar remains built-in in
`languages/gmo/packages/gleam_cli/src/eyg/cli/internal/macro_expand.gleam`
and is untouched by this removal.
