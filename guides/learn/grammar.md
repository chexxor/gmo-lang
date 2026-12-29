---
name: EYG grammar
description: The surface grammar of EYG text, derived from the parser, with a one-line semantics note per production. The syntax guide teaches the language; this page pins its shape.
languages: EYG, GMO
group: Start here
order: 22
---

# EYG grammar

The syntax guide teaches EYG by example, and examples leave the shape
implicit: what may follow what, what is a call and what is a grouping,
which productions exist at all. The grammar below is derived from the
parser in
`languages/gmo/packages/gleam_parser/src/eyg/parser/` (`parser.gleam` for productions,
`lexer.gleam` for tokens) — where the two disagree, the parser is right and
this guide is the bug. Each production carries a one-line semantics note; the
full semantics live in the [IR semantics reference](/guides/ir-semantics-reference)
and the teaching guide is the [EYG syntax guide](/guides/eyg-syntax-guide).

EYG has no statements: a program is one block of `let`/`extern` declarations
ending in an expression. There are no parenthesised expressions — `(` opens
only a call or a lambda's parameter list.

## Lexicals

```ebnf
name        ::= [a-z_][a-z0-9_]*          (* lowercase: variables, fields, builtins, infix names *)
uppername   ::= [A-Z][A-Za-z0-9_]*         (* tags, effect names *)
integer     ::= [0-9]+                     (* a leading `-` is part of the literal *)
string      ::= '"' ... '"'                (* escapes processed by the lexer *)
stringblock ::= '"""' ... '"""'            (* only when --classes is given; see below *)
keyword     ::= let | match | perform | deep | handle | import | todo | extern
whitespace, comment ::= ...                (* dropped before parsing; `//` to end of line *)
```

- `name` / `uppername` — case distinguishes variables and fields from tags
  and effect names; the parser will not accept an `uppername` where a `name`
  belongs.
- `integer` — a `-` immediately before digits is a negative literal, not
  subtraction; EYG has no infix minus unless you declare one.
- `stringblock` — a multi-line string with layout and escape rules of its
  own; the lexer produces it only while `--classes` is on, and it is the
  same IR string node as an ordinary string.
- `deep` — lexed as a keyword but has no parser production today; writing it
  is an `UnexpectedToken` error. The other keywords start productions below.

## Program

```ebnf
program     ::= { declaration } expression
declaration ::= let_head '=' expression
              | extern name ':' ascription
let_head    ::= pattern
              | infix_word integer name        (* infix_word ::= infix | infixl | infixr *)
```

- `program` — declarations bind names for the following body only; a name is
  not in scope for its own value.
- `extern` — declares a dependency without an implementation; desugars to a
  vacant (`todo`) binding, filled at link time (see
  [Externs and link](/guides/externs-and-link)). The ascription is
  recorded in a declaration table, not in the binding.
- `infix_word integer name` — declares `name` an infix operator at that
  precedence (`infix` non-associative, `infixl` left, `infixr` right), in
  scope for the body only. `let infix = 5` is an ordinary binding: the
  modifier is recognised only when an integer follows.

## Expressions

```ebnf
expression  ::= primary postfix*
postfix    ::= '(' expression { ',' expression } ')'
             | '.' name
             | infix_op expression          (* only a declared infix operator *)
primary    ::= integer | string | stringblock | name | uppername | todo
             | let_head '=' expression expression
             | '(' patterns ')' '->' '{' expression '}'
             | '[' { expression { ',' expression } [ ',' '..' expression ] } ']'
             | '{' { field { ',' field } [ '..' expression ] } '}'
             | 'match' [ expression ] '{' clauses '}'
             | 'perform' uppername
             | 'handle' uppername
             | '!' name
             | '#' name                      (* content reference: name must parse as a CID *)
             | '@' name [ ':' integer [ ':' name ] ]
             | 'import' string
             | 'extern' name ':' ascription expression
patterns   ::= pattern { ',' pattern }
pattern    ::= name | '{' { name [ ':' name ] { ',' name [ ':' name ] } } '}'
field      ::= name ':' expression | name
clauses    ::= { uppername expression } [ '|' expression ]
ascription ::= ascription_simple { '->' ascription_simple }
ascription_simple ::= name | uppername | '(' [ ascription ] ')'
```

Semantics, one line per production:

- `integer` / `string` / `stringblock` — literal values; a string block
  evaluates to the same plain string as an ordinary string.
- `name` — a variable; unbound names are an error, except a class name under
  `--classes` (see [class dictionaries](/guides/class-dictionaries)).
- `uppername` — a tag (variant constructor), a value in its own right.
- `todo` — the vacant expression: running it is the undefined-symbol
  condition; `extern` is `todo` with a name and ascription.
- `let_head '=' value body` — binds the pattern in `body`; a `{field: var}`
  pattern destructures a record by selecting fields from the value.
- `'(' patterns ')' '->' '{' body '}'` — a lambda; each pattern becomes one
  parameter, destructuring as in `let`. `()` with no parameters is the
  zero-argument form.
- `'(' expr {',' expr} ')'` — application, left-nested: `f(a, b)` is
  `(f a) b`. Every call needs parentheses; there is no juxtaposition call.
- `'.' name` — record field selection, applied to the expression on its
  left.
- `infix_op expression` — an infix operator declared by a `let infix…`
  declaration; the right operand's minimum precedence depends on
  associativity (left/non-associative bind tighter on the right, right
  binds at the same level), and a non-associative operator may not be
  followed by another operator of the same precedence.
- `'[' … ']'` — a list built with `Cons` over a `Tail`; `, .. expr` splices
  an existing list as the tail instead of a fresh empty tail.
- `'{' field … '}'` — a record built with `Extend` over an empty record;
  a bare `name` field is shorthand for `name: name`; a trailing
  `'..' expression` overwrites fields of a base record with `Overwrite`.
  The first field may not be `'..'`.
- `'match' [subject] '{' clauses '}'` — case analysis on the subject (or on
  the previous clause's result when the subject is omitted); each clause is
  a tag followed by a branch expression, and a final `'|' expression` is
  the otherwise branch. There is no wildcard pattern beyond that.
- `'perform' uppername` / `'handle' uppername` — an effect request and a
  request for that effect's handler function; the name must be an
  `uppername`. See [Advanced effects](/guides/advanced-effects).
- `'!' name` — a builtin, e.g. `!int_add`; the name must be lowercase.
- `'#' name` — a content reference, only when `name` parses as a CID.
- `'@' name [':' integer [':' name]]` — package reference, version
  reference, or pinned release (`@pkg`, `@pkg:3`, `@pkg:3:#cid`); a
  version, when present, must be positive.
- `'import' string` — a relative import: the module at that path, relative
  to the importing file.
- `'extern' … expression` — the same declaration as in a program block,
  usable wherever an expression begins.

## Notes on what is not in the grammar

- No `if`, no `while`, no assignment, no comments inside strings — control
  flow is `match` and recursion through `let`-bound lambdas.
- No parenthesised expressions: `(x)` is a call of `x` with no arguments
  only when `x` is followed by `(`; a lone `(x)` is parsed as a lambda
  parameter list and fails without the `-> { … }` that follows.
- No operators except declared infix operators: `+`, `*`, `==` and friends
  are not keywords and must be declared with `let infix …` (and then mean
  whatever the bound name means).
- The ascription grammar is minimal: names and parenthesised chains only.
  It is normalised (whitespace around `->` collapsed) so two spellings of
  one ascription share one identity.

## Keeping this page true

This page is derived, not authoritative: `languages/gmo/packages/gleam_parser/src/eyg/parser/parser.gleam`
and `token.gleam` are. A change to either file that adds, removes or re-spells a keyword
or punctuation token must update this page in the same commit —
`languages/gmo/packages/gleam_parser/test/eyg/grammar_guide_test.gleam` reads this file and fails when a
keyword from `token.keywords()` is unmentioned here. Productions that change meaning without
changing spelling are caught only by review: when you touch `parser.gleam`, re-read the
production you changed against the semantics note under it.
