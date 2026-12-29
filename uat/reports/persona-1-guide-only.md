# Persona 1 - guide-only first-time user

- Date: 2026-12-17
- Worktree HEAD: `d9cfbcc4` (branch `feat/package-manager`)
- CLI identity: `languages/gmo/packages/gleam_cli/dist/eyg-pkg-mgr version` prints `eyg "dev"`, exit 0
- Documentation used: `guides/` only. I did not read `uat/reports/` or
  `uat/currency/README.md`. I did read the package source
  `uat/currency/currency.eyg` itself, because nothing in the guides explains how
  to discover a package's API (finding P1.2) - a real user inspects the code
  they are about to install.

- Note on worktree state: uncommitted edits appeared in the worktree during
  this session (`guides/cli.md`, `guides/packages.md`, `guides/syntax.md`,
  `languages/gmo/packages/gleam_cli/src/eyg/cli/args.gleam`, `resolve.gleam`,
  `args_test.gleam`; mtimes 04:21-04:24). I did not make them - my only
  writes were under `/tmp/eyg-uat-persona-1/` and this report. The diff renames
  the help text `pack` to `bundle`, i.e. it fixes exactly what finding P1.1
  describes, but the CLI binary I tested (`dist/eyg-pkg-mgr`, built 02:18) was
  not rebuilt during the session and still prints the old help. Every finding
  below is against the binary as tested at HEAD `d9cfbcc4`.

## Mission

Start from zero, get the currency package (`uat/currency/currency.eyg`) into a
fresh project under `/tmp/eyg-uat-persona-1/project/` using only what the
guides teach, then evaluate:

1. the rent payment: 30% of a $4,500.00 monthly salary;
2. a bucket split of that salary: 30% rent, 25% food, 15% hobbies.

Amounts in the package are integer cents; getting the package into the project
was itself part of the test.

## What you did

1. **Environment.** Created `/tmp/eyg-uat-persona-1` and `project/`. Every CLI
   invocation used `HOME=/tmp/eyg-uat-persona-1` and
   `EYG_ORIGIN=http://127.0.0.1:1` (a dead origin), so no command could reach
   the real hub.

2. **CLI identity.**

   ```
   $ languages/gmo/packages/gleam_cli/dist/eyg-pkg-mgr version
   eyg "dev"
   ```

3. **Read the guides.** `cli.md` (streams, `--format`), `first_program.md`
   (`eval`, `run`, `perform StandardOut`), `packages.md` (the flow:
   `eyg bundle --entry hello.eyg --out hello.eygpkg` →
   `eyg add hello.eygpkg --as hello` → import `@hello` by name),
   `syntax.md` (package-reference forms, `import`, blocks),
   `builtins_reference.md` (int builtins).

4. **Bundled the package, exactly as `packages.md` writes it:**

   ```
   $ eyg bundle --entry uat/currency/currency.eyg --out /tmp/eyg-uat-persona-1/currency.eygpkg
   baguqeeralabsox4igjwztvfmjgig3b3rmf3ahxnmizo7jimsbjxub4f764sq
   ```

   Worked first try; printed the root CID as the guide promises. (Note:
   `eyg help` does not list `bundle`; it lists a `pack` command that does not
   exist - finding P1.1.)

5. **Landed the bundle under a name:**

   ```
   $ eyg add /tmp/eyg-uat-persona-1/currency.eygpkg --as currency
   Added currency baguqeeralabsox4igjwztvfmjgig3b3rmf3ahxnmizo7jimsbjxub4f764sq
   requires (derived from 1 block):
     builtins: !int_add, !int_compare, !int_divide, !int_multiply, !int_subtract, !int_to_string, !list_fold, !string_append
     host grants needed: none
     contract: baguqeerai6jjjoisyhjbvv2f3zkr2fp5cptoiwdjsu7lwp6mdtocq7av3f3q (.../spec/builtins.json)
   declared effects (under your declarations): none
   attestations in the local store: none
   ```

   The report matches the guide's description field for field (derived builtin
   list, contract address, declared-effects row, attestation count).

6. **First project file, the guide's "complete program" form.**
   `project/main.eyg` containing just `@currency`:

   ```
   $ eyg eval /tmp/eyg-uat-persona-1/project/main.eyg
   {
     bucket: fn(amount) { ... },
     format: fn(amount) { ... },
     rent_payment: fn(income) { ... },
     split: fn(amount) { ... },
   }
   ```

   Works as documented. But the guide stops here: it never shows how to *call*
   the package's functions (finding P1.2).

7. **Learned the API from the package source** (`uat/currency/currency.eyg`):
   exports `{bucket, rent_payment, split, format}`; amounts are integer cents
   ("EYG has no floating point"); `rent_payment(income, percent)`;
   `split(amount, [{name, percent}, ...])` returns
   `{buckets, allocated, remainder}`; `format` renders "$1350.00".

8. **Bound and called the exports by guessing** the destructuring form
   (nothing in the guides shows it; `syntax.md` shows the analogous
   `let {list} = import "path"` for relative imports):

   ```
   $ eyg eval -c 'let {rent_payment, split, format} = @currency
   format(rent_payment(450000, 30))'
   "$1350.00"
   ```

   **Rent: 30% of $4,500.00 = $1350.00 (135000 cents).**

9. **The bucket split:**

   ```
   $ eyg eval -c 'let {split} = @currency
   split(450000, [
     {name: "rent", percent: 30},
     {name: "food", percent: 25},
     {name: "hobbies", percent: 15},
   ])'
   {
     allocated: 315000,
     buckets: [
       {cents: 135000, name: "rent"},
       {cents: 112500, name: "food"},
       {cents: 67500, name: "hobbies"},
     ],
     remainder: 135000,
   }
   ```

   **Split: rent 135000, food 112500, hobbies 67500 cents; allocated 315000;
   remainder 135000.** Arithmetic checked by hand: 30+25+15 = 70% of 450000.

10. **Wrote the real project file** `/tmp/eyg-uat-persona-1/project/main.eyg`
    (destructure `@currency`, compute both numbers, return a formatted record)
    and evaluated it:

    ```
    $ eyg eval /tmp/eyg-uat-persona-1/project/main.eyg
    {
      allocated: 315000,
      buckets: [
        {cents: 135000, name: "rent"},
        {cents: 112500, name: "food"},
        {cents: 67500, name: "hobbies"},
      ],
      remainder: 135000,
      rent: "$1350.00",
      rent_cents: 135000,
    }
    ```

11. **The `run`/`StandardOut` path** (per `first_program.md`, "anything you
    want to see on screen must go through `StandardOut`"): a program with two
    top-level `perform`s failed:

    ```
    error: unexpected `perform` at position 291 — the expression is complete but there are leftover tokens
    hint: write the operation as a call (e.g. !int_add(a, b)), or declare the operator with `let infix` ...
    ```

    The hint is about operators, not about the leftover token. The workaround -
    `let`-binding each perform - works but is documented nowhere (finding
    P1.3):

    ```
    $ eyg run -c '
    let a = perform StandardOut("one\n")
    let b = perform StandardOut("two\n")
    perform StandardOut("done\n")
    '
    one
    two
    done
    ```

12. **Pinned the resolution** per `packages.md`:

    ```
    $ eyg lock /tmp/eyg-uat-persona-1/project/main.eyg
    Locked 1 package in /tmp/eyg-uat-persona-1/project/eyg.lock

    $ cat project/eyg.lock
    {"spec":"eyg/lock/1","entries":[{"name":"currency","cid":"baguqeeralabsox4igjwztvfmjgig3b3rmf3ahxnmizo7jimsbjxub4f764sq","record":"local"}]}

    $ eyg lock --verify /tmp/eyg-uat-persona-1/project/main.eyg
    The lockfile at /tmp/eyg-uat-persona-1/project/eyg.lock is current
    ```

    Provenance `"local"` (record registry) exactly as the guide says.

13. **Offline check** (guide: "once a bundle is added, resolution never needs
    the network again"):

    ```
    $ eyg check --offline /tmp/eyg-uat-persona-1/project/main.eyg
    {
      rent: String,
      rent_cents: Integer,
      allocated: Integer,
      remainder: Integer,
      buckets: List({name: String, cents: Integer}),
    }
    ```

14. **Guide claims probed negatively:**
    - Double add refuses, as documented:
      `error: a record for `currency` already exists; an unkeyed add never overwrites a record`, exit 1.
    - `eyg cid uat/currency/currency.eyg` prints the same CID the bundle
      reported, as the guide promises ("all three run the same loader").
    - `eyg eval @currency` (package as a direct argument) works.
    - `eyg lock` on a file with `@nonexistent_pkg`:
      `the package @nonexistent_pkg could not be resolved: package undefined: @nonexistent_pkg`,
      exit 1, and no lockfile written - as documented.
    - Fresh HOME + dead origin, `eval -c '@currency'`:
      `error: package undefined: @currency` - no origin named (finding P1.5).
      With three dead origins on the CID path, `eyg fetch <cid>` *does* name
      every host tried, so the guide's "a refusal names every host tried"
      holds for the path it was written about.

15. **`eyg pack` investigation** (help vs guide): `eyg help` lists
    `pack --entry <ref> --out <file>`, but `eyg pack --entry ... --out ...`
    fails with `error: no such file: /home/chexxor/Git/eyg-pkg-mgr/pack` -
    `pack` is not a command; it falls through to the script runner. Bare
    `eyg bundle` prints `usage: eyg bundle --entry <ref> --out <file.eygpkg>
    [--classes <table>]`. The guide is right; the help text is wrong
    (finding P1.1).

## Findings

### P1.1 - `eyg help` advertises a `pack` command that does not exist, and omits `bundle`

- Tried: cross-checked `guides/packages.md` (which teaches `eyg bundle`)
  against `eyg help` (which lists `pack --entry <ref> --out <file>` and no
  `bundle`), per `cli.md`'s claim that "`eyg help` lists every command and
  flag".
- Command: `eyg pack --entry uat/currency/currency.eyg --out /tmp/.../currency2.eygpkg`
- Guides predicted: `eyg help` lists every command; `eyg bundle` packs a module.
- Actual: `eyg pack ...` → `error: no such file: /home/chexxor/Git/eyg-pkg-mgr/pack`
  (falls through to "run a script named pack"). `eyg bundle` works exactly as
  `packages.md` writes it, and its usage line matches the guide.
- Severity: **wart** - I finished using the guide, but a user who trusts the
  help over the guide (or vice versa) is misled in both directions; a phantom
  command fails with a file-not-found error that reads like a user mistake.
- Disposition: **fix** - correct the help text: drop `pack`, add `bundle`
  with its real usage line.

### P1.2 - No guide shows how to bind or call an added package's exports

- Tried: following `packages.md` "Using the package" to the end. It shows a
  bare `@hello` file and `eyg eval app/main.eyg` printing "the package's
  value" - then stops. `syntax.md` documents the `@name` reference forms but
  never shows one as the right-hand side of a `let`.
- Command: (nothing to run - the guides are silent here.)
- Guides predicted: the reader can use the package.
- Actual: I had to guess `let {rent_payment, split, format} = @currency`
  (it works; the analogous `let {list} = import "path"` in `syntax.md` made
  the guess reasonable) and read the package source to learn the export names.
  A first-time user with no source access is stuck at "now what?".
- Severity: **friction** - finished with guesswork.
- Disposition: **fix** - add one example to `packages.md` "Using the package",
  e.g. `let {greet} = @hello` followed by a call, and mention that the shell
  (`eyg shell @<pkg>`) is the exploration surface if it is meant to be one.

### P1.3 - A program has exactly one top-level expression; the multi-effect pattern and the error hint do not say so

- Tried: printing three lines via `eyg run -c` with three top-level
  `perform StandardOut(...)` statements, the natural reading of
  `first_program.md` ("anything you want to see on screen must go through
  `StandardOut`").
- Command: `eyg run -c 'perform StandardOut("one")' ...` with a second perform on the next line.
- Guides predicted: nothing. `syntax.md` says blocks are `let`s plus a final
  expression and "bare statements (without a `let`) are not support[ed]", but
  neither guide connects that rule to multiple `perform`s, and no guide shows
  a program that performs more than one effect.
- Actual: `error: unexpected `perform` ... the expression is complete but
  there are leftover tokens`, and the hint talks about operator calls
  (`!int_add`) and `let infix` - unrelated to a leftover token. The working
  pattern, `let a = perform StandardOut(...)`, is documented nowhere.
- Severity: **friction** - recovered by trial, but the error hint sent a
  first-time user looking in the wrong direction.
- Disposition: **fix** - make the hint say "a program is a block of `let`s
  followed by one final expression; bind each effect with `let`"; add the
  multi-effect pattern to `first_program.md` or `syntax.md`.

### P1.4 - The guides are silent on the integer-cents convention (the mission's "what that means")

- Tried: grepping all of `guides/` for cents/money/percent conventions before
  touching the package.
- Command: `grep -rn -i "cents\|money\|percent" guides/*.md`
- Guides predicted: the mission statement says "the guides should tell you
  what that means".
- Actual: the only hit is an example parameter name `amount_cents` in
  `extern.md`. `builtins_reference.md` gives `!int_divide` the signature
  `(Integer, Integer) -> Ok(Integer) | Error({})` but not the truncation
  direction the package relies on. I learned "amounts are integer cents" from
  the package's own header comment - arguably the right home for it, but the
  guides alone do not carry it.
- Severity: **wart** - the package's comments covered it; nothing broke.
- Disposition: **defer-with-named-trigger** - if a second money-shaped package
  appears in the standard library, state the convention once (builtins
  reference int section or a short money guide) instead of per-package
  comments.

### P1.5 - A name-path hub failure does not name the origin it tried

- Tried: fresh HOME, `EYG_ORIGIN=http://127.0.0.1:1` and
  `EYG_ORIGINS="http://127.0.0.1:2;http://127.0.0.1:3"`, then
  `eval -c '@currency'`.
- Guides predicted: `packages.md` - "a refusal names every host tried" (this
  is written for the CID fallback, and it holds there: `eyg fetch <cid>` with
  the same setup printed all three origins with their errors).
- Actual: the name path prints only `error: package undefined: @currency`
  with hint "publish the release or pin the reference" - no indication that a
  hub lookup was attempted, failed, or where. "Not published" and "hub
  unreachable" are indistinguishable.
- Severity: **wart** - safe behaviour (no fall-through to the real hub, fast
  failure), misleading report.
- Disposition: **defer-with-named-trigger** - fix when a user cannot tell
  "never published" from "origin down"; the CID path shows the report shape to
  copy.

## What worked well

- The `packages.md` flow end to end - `bundle` → `add --as` → `@currency` -
  worked on the first attempt for every step, offline, exactly as written;
  the add report matched the guide's description field for field (derived
  builtin list, contract address, declared-effects row, attestation count).
- The resolution ladder is real and testable: with a dead origin, everything
  resolved from the record registry and block store; `eyg check --offline`
  inferred the full program type with no network.
- `eyg lock` / `--verify` behaved exactly as documented, including provenance
  `"local"` and "written whole or not at all" (the `@nonexistent_pkg` refusal
  left no lockfile).
- The double-add refusal, `eyg cid` matching the bundle's CID, and
  `eyg eval @currency` all matched their guide claims.
- Stream discipline held throughout: results on stdout, reports on stderr,
  exit codes as `cli.md` describes.
- Nothing hung; no command reached the real hub (dead origin on every call).