---
name: Next: a real-world app in seq
description: Combine data, codata, capability effects and macros into a to-do app, compiled end to end.
group: Start here
order: 30
languages: SEQ
---
# Next: a real-world app in seq

Why this document exists: you finished
[getting started with seq](getting_started_with_seq.md) and want to
see the pieces combined. This guide builds a to-do core — data,
codata, capability effects and macros — and finishes by compiling
`examples/todos.seq`, the complete app. It mirrors
`examples/todomvc` in EYG, re-expressed in `seq`'s sequent style.

Every `seq` fence below is a complete program checked by
`scripts/docs-fence-check.mjs`.

## Data: a todo is one of two things

```seq
data Todo { Pending(Str), Done(Str) }
Pending("buy milk")
```

## Codata: a list as an interface

A data list needs constructors carrying two arguments, and `seq`
constructors take at most one. A codata list needs neither:

```seq
data Todo { Pending(Str), Done(Str) }

codata Todos {
  head(): Todo,
  tail(): Todos,
  is_nil(): Bool,
}

let nil: Todos = Todos {
  head = fn(): Todo { Pending("") },
  tail = fn(): Todos { nil },
  is_nil = fn(): Bool { true },
};

let cons: Todo -> Todos -> Todos = fn(t: Todo, rest: Todos): Todos {
  Todos {
    head = fn(): Todo { t },
    tail = fn(): Todos { rest },
    is_nil = fn(): Bool { false },
  }
};
cons(Pending("buy milk"), nil)
```

`nil` is recursive through its own methods — legal, because `let`
binds the name before checking the value. Zero-argument methods
(`head`, `tail`, `is_nil`) are lazy by the dummy-`Unit` convention.

## Case on a projection

```seq
data Todo { Pending(Str), Done(Str) }

codata Todos {
  head(): Todo,
  tail(): Todos,
  is_nil(): Bool,
}

let nil: Todos = Todos {
  head = fn(): Todo { Pending("") },
  tail = fn(): Todos { nil },
  is_nil = fn(): Bool { true },
};

let pending_count: Todos -> Int = fn(todos: Todos): Int {
  if todos.is_nil() then 0
  else
    case (todos.head()) {
      Pending(_) => 1 + pending_count(todos.tail()),
      Done(_) => pending_count(todos.tail())
    }
};
pending_count(nil)
```

Two rules from the getting-started guide do the work here: a `case`
on a bare variable needs parentheses (`todos.head()` is a
projection, so it needs none), and `if` lowers to a case on the
`Bool` tag.

## Capabilities: store and logger

```seq
data Todo { Pending(Str), Done(Str) }

codata Todos {
  head(): Todo,
  tail(): Todos,
  is_nil(): Bool,
}

codata Logger { log(msg: Str): Unit }
codata Store {
  add(t: Todo, todos: Todos): Todos,
  complete(title: Str, todos: Todos): Todos,
  pending(todos: Todos): Todos,
  pending_count(): Int,
}

let nil: Todos = Todos {
  head = fn(): Todo { Pending("") },
  tail = fn(): Todos { nil },
  is_nil = fn(): Bool { true },
};

let cons: Todo -> Todos -> Todos = fn(t: Todo, rest: Todos): Todos {
  Todos {
    head = fn(): Todo { t },
    tail = fn(): Todos { rest },
    is_nil = fn(): Bool { false },
  }
};

let count: Todos -> Int = fn(todos: Todos): Int {
  if todos.is_nil() then 0 else 1 + count(todos.tail())
};

let pending: Todos -> Todos = fn(todos: Todos): Todos {
  if todos.is_nil() then nil
  else
    case (todos.head()) {
      Pending(_) => cons(todos.head(), pending(todos.tail())),
      Done(_) => pending(todos.tail())
    }
};

let complete: Str -> Todos -> Todos = fn(title: Str, todos: Todos): Todos {
  if todos.is_nil() then nil
  else
    case (todos.head()) {
      Pending(t) =>
        if t == title then cons(Done(t), complete(title, todos.tail()))
        else cons(Pending(t), complete(title, todos.tail())),
      Done(t) => cons(Done(t), complete(title, todos.tail()))
    }
};

let initial: Todos = cons(Pending("buy milk"), cons(Done("write docs"), nil));

let store: Store = Store {
  add = fn(t: Todo, todos: Todos): Todos { cons(t, todos) },
  complete = fn(title: Str, todos: Todos): Todos { complete(title, todos) },
  pending = fn(todos: Todos): Todos { pending(todos) },
  pending_count = fn(): Int { count(pending(initial)) },
};

with log: Logger = Logger { log = fn(msg: Str): Unit { unit } } do
  with s: Store = store do s.pending_count()
```


Each `with` desugars to a `let`: the capability is an ordinary
lexical binding, so it can never escape its scope. There is no
handler stack and no new host effect — the store's methods are
functions, and "performing" an effect is a call.

## The whole app

`examples/todos.seq` puts it together: `count`, `pending` (filtering
to pending todos), `complete` (marking one todo `Done` by title), an
`initial` list built with `cons`, and a `Store` capability whose
`add`/`complete`/`pending`/`pending_count` wrap those functions. The
program ends by running `s.pending_count()` under two nested `with`
handlers — the logger and the store — which desugar to plain `let`s.

```sh
gleam run -m seq_compiler/main -- examples/todos.seq
```

## Where to go from here

- `docs/internals/pipeline.md` — how each construct desugars.
- `docs/internals/ir-mapping.md` — what the output IR looks like.
- `notes/seq-design.md` (repository root) — the gaps and pitfalls:
  multi-shot resume needs delimited continuations, generics are
  shorthands, dependent types are out of v1.
