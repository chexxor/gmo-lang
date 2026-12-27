# row_polymorphism

Row polymorphism (Tier 1 of the row-polymorphism proposal): rest
patterns and extension spread. One function is written for "any
record with these fields, plus rest" and reused across shapes:

- `let {name, ..rest} = person` binds `rest` to the record minus
  the named fields, in a `let` or a parameter pattern.
- `{admin: True({}), ..record}` extends any record with a new field,
  and `{age: 37, ..record}` overwrites an existing one.
- `hide_password` drops a named field with a rest pattern, so a
  record can be sanitised whatever else it carries.

`main.eyg` is a script that demonstrates each form with helpers
(`hide_password`, `promote`, `birthday`) defined in user code:
field-naming helpers belong there, not in the app-agnostic pantry.
The pantry is bound with a relative import of the same source the
published packet carries, for `records.equal`.

## Run it

```sh
eyg script examples/row_polymorphism/main.eyg
```

```
rest split name: Ada
rest split rest.age: 36
hide_password(ada).name: Ada
hide_password(bob).name: Bob
promote({name: Ada}).admin: True
promote(bob).admin: True
birthday(ada).age: 37
records.equal(ada, ada): True
```
