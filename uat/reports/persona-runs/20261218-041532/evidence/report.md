# UAT report — guide-only first-time user, currency package

Docs used: `guides/packages.md`, `guides/cli.md`, `guides/first_program.md`,
`guides/writing_scripts.md`, `guides/builtins_reference.md`, and
`uat/currency/README.md`. CLI (`$CLI`):
`/home/chexxor/Git/eyg-pkg-mgr/packages/gleam_cli/dist/eyg-pkg-mgr` (reports `eyg dev`).

Every command ran with `HOME=/tmp/eyg-uat-persona-1` and
`EYG_ORIGIN=http://127.0.0.1:1` (dead origin) so nothing could reach the real hub.
Nothing hung; every command returned immediately.

## Steps

1. `mkdir -p /tmp/eyg-uat-persona-1/project` — created the fresh project.

2. `$CLI help` — command list. Confirmed the package commands the guide names
   exist: `bundle --entry <ref> --out <file>`, `add <file> --as <name>`,
   `lock <file>`, `lock --verify <src>`, `cid`, `fetch`, `cultivar resolve`.
   (`$CLI version` prints `eyg dev`.)

3. Bundle the package (guide: `eyg bundle --entry hello.eyg --out hello.eygpkg`):

   ```
   $CLI bundle --entry /home/chexxor/Git/eyg-pkg-mgr/uat/currency/currency.eyg \
        --out /tmp/eyg-uat-persona-1/project/currency.eygpkg
   baguqeeralabsox4igjwztvfmjgig3b3rmf3ahxnmizo7jimsbjxub4f764sq
   exit=0
   ```

   Prints the root CID, exactly as the guide says ("The command prints the root CID").

4. Land it under a name (guide: `eyg add hello.eygpkg --as hello`):

   ```
   $CLI add /tmp/eyg-uat-persona-1/project/currency.eygpkg --as currency
   Added currency baguqeeralabsox4igjwztvfmjgig3b3rmf3ahxnmizo7jimsbjxub4f764sq
   requires (derived from 1 block):
     builtins: !int_add, !int_compare, !int_divide, !int_multiply, !int_subtract, !int_to_string, !list_fold, !string_append
     host grants needed: none
     contract: none reachable - the checker's default table
   declared effects (under your declarations): none
   attestations in the local store: none
   exit=0
   ```

   The report shape matches the guide's "What the add reports" section.

5. Wrote `project/main.eyg` (first attempt) per the guide's "Using the cultivar":
   `let {rent_payment, split, format} = @currency`, compute rent (30% of 450000)
   and the split (30/25/15), print via `perform StandardOut`, final expression a
   record of the results.

6. `$CLI run main.eyg` (dead origin, no lockfile yet — record-registry tier):

   ```
   rent payment: 135000 cents ($1350.00)
   rent: 135000 cents ($1350.00)
   food: 112500 cents ($1125.00)
   hobbies: 67500 cents ($675.00)
   allocated: 315000 cents, remainder: 135000 cents
   exit=0
   ```

   `@currency` resolved offline with no hub contact, as the guide's ladder claims.
   Numbers match the package's own test contract (`uat/currency/test.eyg`).

7. `$CLI eval main.eyg`:

   ```
   error: unhandled effect StandardOut("rent payment: 135000 cents ($1350.00)\n")
   hint: handle this effect or run the program in a runtime that supports it
   exit=1
   ```

   eval refuses effects (cli.md: eval is "no side effects"). See Finding 1.

8. `$CLI main.eyg` and `$CLI script main.eyg` (first-attempt main.eyg):

   ```
   ... (printed the five lines above) ...
   error: record { ... } has no field: script
   exit=1
   ```

   Bare and `script` invocation need a `script` field. See Finding 2.

9. Rewrote `project/main.eyg` keeping the top-level effects (so `eyg run` works)
   and adding `script: (_) -> { 0 }` (shape per `guides/writing_scripts.md`).

10. All three run entry points, dead origin:

    ```
    $CLI run main.eyg        -> the five lines above, exit=0
    $CLI script main.eyg     -> the five lines above, exit=0
    $CLI main.eyg            -> the five lines above, exit=0
    ```

11. `$CLI check main.eyg` -> `{script: (? <?>) -> Integer}`, exit=0.

12. Pin the resolution (guide: `eyg lock app/main.eyg`):

    ```
    $CLI lock main.eyg
    Locked 1 cultivar in /tmp/eyg-uat-persona-1/project/eyg.lock
    exit=0

    $ cat project/eyg.lock
    {"spec":"eyg/lock/1","entries":[{"name":"currency","cid":"baguqeeralabsox4igjwztvfmjgig3b3rmf3ahxnmizo7jimsbjxub4f764sq","record":"local"}]}
    ```

    Lockfile sits beside the source and names `currency`, as the guide describes.

13. `$CLI lock --verify main.eyg` -> `The lockfile at .../eyg.lock is current`, exit=0.

14. Re-run through the lockfile tier, dead origin:
    `$CLI run main.eyg` -> same five lines, exit=0.

15. Package README claim (`eyg script uat/currency/run_tests.eyg`):

    ```
    $CLI script /home/chexxor/Git/eyg-pkg-mgr/uat/currency/run_tests.eyg
    PASS  format of zero
    ... (10 PASS lines) ...
    10 passed, 0 failed
    exit=0
    ```

16. `$CLI check --offline main.eyg` -> `{script: (? <?>) -> Integer}`, exit=0
    (guide's offline claim holds).

17. `$CLI cid /home/chexxor/Git/eyg-pkg-mgr/uat/currency/currency.eyg`
    -> `baguqeeralabsox4igjwztvfmjgig3b3rmf3ahxnmizo7jimsbjxub4f764sq` — the same
    number `bundle` reported, as the guide claims ("all three run the same loader").

18. Re-add the same bundle (guide: "adding the same file twice is a refusal"):

    ```
    $CLI add /tmp/eyg-uat-persona-1/project/currency.eygpkg --as currency
    a record for `currency` already exists; an unkeyed add never overwrites a record
    exit=1
    ```

19. `$CLI package resolve` (README names this command for first contact):

    ```
    `eyg package` is now `eyg cultivar`: a cultivar is the package - init, publish, show, resolve, procure; see `eyg --help`
    exit=1
    ```

    See Finding 3.

20. Run from a different cwd: `cd /tmp/eyg-uat-persona-1 && $CLI run
    /tmp/eyg-uat-persona-1/project/main.eyg` -> same five lines, exit=0.

21. Guide's "complete program" claim, bare file `bare.eyg` containing `@currency`:

    ```
    $CLI eval bare.eyg  -> prints the cultivar's record of functions, exit=0   (guide: true)
    $CLI run bare.eyg   -> info: the program produced nothing / exit=1
    $CLI bare.eyg       -> error: record {...} has no field: script / exit=1
    ```

## Findings

1. **friction** — `guides/packages.md` ("Using the cultivar") presents
   `eyg eval app/main.eyg` as the way to use a cultivar, and is silent on how a
   program that *consumes* the cultivar and prints results is run. A main.eyg that
   binds `@currency` and prints via `StandardOut` fails under `eyg eval`
   ("unhandled effect StandardOut", exit 1 — step 7). The fact I needed — `eyg run`
   executes programs for their effects, `eyg eval` is pure-only — lives in
   `guides/first_program.md` and `guides/cli.md`, not in the package guide that a
   first-time user would naturally follow for exactly this task. I finished by
   cross-referencing those guides and testing.

2. **wart** — `guides/packages.md` says a bare `@hello` saved as `app/main.eyg`
   "is a complete program" (runnable with `eyg eval`). True for `eval` only: the
   same file exits 1 under `eyg run` ("the program produced nothing") and under
   bare `eyg <file>` / `eyg script <file>` with "record ... has no field: script"
   (step 21, and step 8 for my first main.eyg whose final value was a plain record).
   The guide never mentions that `run`-family entry points need effects or a
   `script` field (that is in `guides/writing_scripts.md`). The wording implies the
   file runs, whatever the command; in reality two of the three run entry points
   refuse it. Misled me into a main.eyg I had to restructure (step 9).

3. **wart** — `uat/currency/README.md` ("How this package travels") names
   `eyg package resolve` (first contact) and `eyg package publish` (updates) for
   the anchor/record track. No `package` command exists in this CLI; the commands
   are `eyg cultivar resolve` / `eyg cultivar publish` (step 19 — the CLI itself
   answers "`eyg package` is now `eyg cultivar`"). The README wording misleads;
   the CLI's redirect error is helpful. I did not need this track (the bundle
   track sufficed), so it did not block me.

No blockers. Everything the mission needed is documented somewhere in guides/ +
README; the two warts and one friction cost guesswork and one file rewrite.

## What worked well

- The bundle → add → lock workflow in `guides/packages.md` is exactly right and
  complete for the offline track: `bundle --entry/--out`, `add --as`, then
  `let {rent_payment, split, format} = @currency` in the consumer — every command
  and flag worked verbatim, including the destructuring binding form.
- The resolution ladder is real and observable: record registry served `@currency`
  with a dead `EYG_ORIGIN`, the lockfile took over after `eyg lock`, and
  `lock --verify` confirmed currency. The add refusal, `cid` matching the bundle's
  CID, and `check --offline` all behaved exactly as documented.
- The add report ("requires (derived from 1 block) ... host grants needed: none")
  matched the guide's description section by section — genuinely useful for a
  first-time user to see what a package asks of the host.
- Stream/exit-code discipline from `guides/cli.md` held everywhere: failures went
  to stderr with a named error and exit 1, successes to stdout with exit 0.
- The currency README's cents explanation and its test command (`eyg script
  run_tests.eyg`) worked as written; 10/10 checks passed, and the mission's
  expected values (135000 / 112500 / 67500, remainder 135000) matched its contract.
