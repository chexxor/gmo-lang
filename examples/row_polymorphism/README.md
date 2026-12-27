# row_polymorphism

Row polymorphism (Tier 1 of the row-polymorphism proposal): named-field
destructuring and extension spread. One function is written for "any
record with these fields" and reused across shapes:

- `({name, age}) -> ...` destructures a parameter by name; unlisted
  fields are not read, so the same function runs on records that
  carry extra fields.
- `{admin: True({}), ..record}` extends any record with a new field,
  carrying every other field forward without naming it, and
  `{age: integer.add(age, 1), ..record}` overwrites an existing one.

There is no `..rest` binding: materialising "all other fields" would
need a field-deletion primitive the IR does not have.

`main.eyg` is a script that demonstrates each form with helpers
(`describe`, `promote`, `birthday`) defined in user code: field-naming
helpers belong there, not in the app-agnostic pantry. The pantry is
bound with a relative import of the same source the published packet
carries, for `records.equal`.

## Run it

```sh
eyg script examples/row_polymorphism/main.eyg
```

```
describe(ada): Ada is 36
describe(bob): Bob is 41
describe(carol): Carol is 29
promote(bob).admin: True
promote(bob).password: hunter2
promote(carol).city: Lisbon
birthday(ada).age: 37
birthday(bob).password: hunter2
birthday(ada) is ada aged: True
```
