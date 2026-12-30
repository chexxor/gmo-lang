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
parser and the docs cannot silently drift apart.

```seq
let x: Int = 1
x
```

## Grammar

```
program     = decl* infix_decl* expr
decl        = data_decl | codata_decl | macro_decl | instance_decl | foreign_decl | host_decl
data_decl   = "data" ident ("<" ident ("," ident)* ">")? "{" ctor ("," ctor)* "}"
ctor        = ident ("(" ty ")")?
codata_decl = "codata" ident ("<" ident ("," ident)* ">")? "{" method ("," method)* "}"
method      = ident "(" params ")" ":" ty
macro_decl  = "macro" ident "(" params ")" "=" expr
instance_decl = "instance" ident "<" ty ("," ty)* ">" "{" imethod ("," imethod)* "}"
imethod     = ident "=" expr
foreign_decl = "foreign" ident
host_decl   = "host" ident "{" method ("," method)* "}"
expr        = "let" ["linear"] ident [":" ty] "=" expr expr
            | "let" infix_decl "=" expr expr
            | "let" "{" destructure "}" "=" expr expr
            | "(" params ")" [":" ty] "->" "{" expr "}"      ; lambda
            | "if" expr "then" expr "else" expr
            | "match" expr "{" arm ("," arm)* ["|" else_arm] "}"
            | "with" ident ":" ty "=" expr "do" expr
            | infix_expr
infix_decl  = ("infixl" | "infixr" | "infix") int ident
infix_expr  = primary (ident primary)*    ; operators are user-declared, precedence-climbed
record_lit  = "{" field ("," field)* ["," ".." expr] "}"
field       = ident [":" expr]            ; shorthand "{ x }" binds the variable x
record_sel  = expr "." ident
app         = primary "(" args? ")"
builtin     = "!" ident "(" args? ")"
list_lit    = "[" [expr ("," expr)* ["," ".." expr]] "]"
primary     = int | string | bool | "()" | ident | "(" expr ")" | record_lit | app | builtin | list_lit
params      = [param ("," param)*]        ; possibly empty
param       = ident ":" ty | "_"            ; "_" is the zero-argument dummy
arm         = ctor ["(" ident? ")"] "->" "{" expr "}"
else_arm    = "(_) -> { expr }"
pattern     = ctor ["(" ident? ")"] | ident
ty          = ident ("<" ty ("," ty)* ">")? | ty "->" ty | "Int" | "Str" | "Bool" | "Unit" | "[" ty "]"
```

## Notes that bite

- `let` bindings are newline-separated: the body follows on the next
  line, not after a `;`. The annotation is optional when the type
  is inferable.
- Constructors take at most one argument.
- Codata literals are written `Name { ... }` with a capitalized
  name; a lowercase identifier followed by `{` is a variable, so
  `match a { ... }` matches on the variable directly.
- There is no fixed operator table: an infix operator is a
  `let infixl|infixr|infix N name = ...` declaration, and
  `a name b` desugars to `name(a, b)`. Precedence comes from `N`.
  `!name(args)` applies an EYG builtin directly.
- `if` is an expression: `if c then a else b`, not a statement.
- A `match` without an `| (_) -> { ... }` else arm must be
  exhaustive over the scrutinee's constructors.
- `foreign` declares an opaque type with no constructors; `host`
  declares accessors the JavaScript host supplies on
  `globalThis.__seq_host` (see
  [foreign handles](../use/foreign-handles.md)).

The grammar is implemented in `src/seq/parser.gleam`; the parser
tests in `test/seq/pipeline_test.gleam` pin its behaviour.
