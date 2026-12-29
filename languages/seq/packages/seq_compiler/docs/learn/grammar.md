---
name: seq grammar
description: EBNF grammar for the seq surface syntax.
group: Start here
order: 30
languages: SEQ
---
# seq grammar

Why this document exists: the [syntax guide](syntax.md) shows the
constructs; this page states them precisely as a grammar, so the
parser and the docs cannot silently drift apart. Every `seq` fence
in this guide is compiled by `scripts/docs-fence-check.mjs`.

```seq
let x: Int = 1; x
```

## Grammar

```
program     = decl* expr
decl        = data_decl | codata_decl | macro_decl | instance_decl | foreign_decl | host_decl
data_decl   = "data" ident ("<" ident ">")? "{" ctor ("," ctor)* "}"
ctor        = ident ("(" ty ")")?
codata_decl = "codata" ident ("<" ident ">")? "{" method ("," method)* "}"
method      = ident "(" params ")" ":" ty
macro_decl  = "macro" ident "(" params ")" "=" expr
instance_decl = "instance" ident "<" ty ("," ty)* ">" "{" imethod ("," imethod)* "}"
imethod     = ident "=" expr
foreign_decl = "foreign" ident
host_decl   = "host" ident "{" method ("," method)* "}"
expr        = "let" ["linear"] ident ":" ty "=" expr ";" expr
            | "fn" "(" params ")" ":" ty "{" expr "}"
            | "if" expr "then" expr "else" expr
            | "case" expr "{" arm ("," arm)* "}"
            | "with" ident ":" ty "=" expr "do" expr
            | record_lit | record_sel | app | infix | primary
record_lit  = "{" field ("," field)* "}"
field       = ident ":" expr
record_sel  = expr "." ident
app         = primary "(" args? ")"
infix       = expr ("==" | "<" | "<>" | "-" | "+" | "*") expr
primary     = int | string | ident | "(" expr ")" | "True" | "False"
params      = ident ":" ty ("," ident ":" ty)*
arm         = pattern "=>" expr
pattern     = ctor "(" ident? ")" | ident
ty          = ident ("<" ty ">")? | ty "->" ty | "Int" | "Str" | "Bool" | "Unit"
```

## Notes that bite

- `let` bindings need a type annotation (`let name: Type = ...`).
- Constructors take at most one argument.
- Codata literals are written `Name { ... }` with a capitalized
  name; a lowercase identifier followed by `{` is a variable, so
  `case a { ... }` matches on the variable directly.
- Binary operators are `== < <> - + *`, loosest to tightest.
  `<>`, `+`, `*` and `-` are dictionary dispatches (see
  [classes](../use/classes.md)); `<` and `==` are builtins.
- `if` is an expression: `if c then a else b`, not a statement.
- `foreign` declares an opaque type with no constructors; `host`
  declares accessors the JavaScript host supplies on
  `globalThis.__seq_host` (see
  [foreign handles](../use/foreign-handles.md)).

The grammar is implemented in `src/seq/parser.gleam`; the parser
tests in `test/seq/pipeline_test.gleam` pin its behaviour.
