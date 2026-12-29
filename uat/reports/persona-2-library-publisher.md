# Persona 2 - library publisher

- Date: 2026-12-17 (session ran 04:30-10:50 UTC)
- Worktree HEAD: `d9cfbcc4` (branch `feat/package-manager`). Uncommitted edits
  existed under `docs/world/` when I arrived (not mine; I did not touch them).
- CLI identity: `languages/gmo/packages/gleam_cli/dist/eyg-pkg-mgr version` prints `eyg "dev"`,
  exit 0. Binary built 02:17, same HEAD.
- Chosen name: `persona2-currency`. Signatory: `persona2-pub` (alias).
  Private key path only: `/tmp/eyg-uat-persona-2/persona2-pub.key` (0600;
  never printed, copied, or committed). Record-tier key id
  (public, out-of-band): `F370BE097593B9438D1D1E7FF6730662A021915458FFAA65D534BF61E69E7B33`.
- Anchor: fixture `http://127.0.0.1:18940` (already running, serving
  `uat/anchor/www/`). Every command ran with `EYG_ORIGIN=http://127.0.0.1:1`
  (dead origin) so nothing could reach the real hub; the anchor was named
  explicitly with `--anchor` on every publish/resolve. Bearer token: the dummy
  `EYG_ANCHOR_TOKEN=persona2-fixture-token` (the fixture accepts any value;
  this is a test value, not a credential).
- Constraint interpretation: the brief allows creating anchor paths "for your
  own chosen name". The anchor's module and key paths are keyed by CID and
  keyid, not by name. I read the rule as "paths belonging to your package's
  ceremony, never shared state": every path I created is referenced only by my
  record, and I verified each target did not exist before writing it. Nothing
  under `currency` or `hello` was overwritten; I deleted nothing. Files created
  under `uat/anchor/www/`: `_eyg/persona2-currency`,
  `records/bafyreibozohp...` + `records/bafyreiahlk...` (my two record
  envelopes), `.well-known/eyg/modules/baguqeera246p6...` +
  `...glqraz...` (my two module blocks), `.well-known/eyg/keys/F370BE09...`
  and its lowercase twin (my public key, PEM - public by design; the publisher's
  duty per `guides/publishing_modules.md`).

## Mission

Take the currency package (or a copy), publish it as a library under a
new name (`persona2-currency`) at the local fixture anchor - never the real
hub; create a signatory; run the genesis publish so the name has a first
record; subscribe from a second isolated HOME (first contact, pin lands);
publish an update (new release token -> new module version) and watch the
subscriber receive it (sequence number bumps); record every refusal, every
surprising message, and every place the guides and the real CLI disagree.

## What you did

1. **Guides read first**: `guides/publishing_modules.md` (the record tier:
   `eyg package init|publish|show`, placement = POST record bytes then PUT
   pointer, the publisher's key/module serving duty, the out-of-band
   fingerprint), `guides/managing_signatories.md` (`eyg signatory initial`,
   "Creation requires the hub to be available"), `guides/syntax.md` (package
   reference forms).

2. **Signatory, the documented way - refused** (a hub is not available to me
   under the hard constraints):

   ```
   $ HOME=/tmp/eyg-uat-persona-2 EYG_ORIGIN=http://127.0.0.1:1 \
       eyg signatory initial persona2-pub
   Network Error: TypeError: ECONNREFUSED: Unable to connect. Is the computer able to access the url?
   (exit 1; no signatory file written)
   ```

   Finding P2.1.

3. **Signatory, hand-crafted in the CLI's own store format** (the workaround;
   P2.1's disposition in practice). `openssl genpkey -algorithm ed25519` for
   the keypair; the signatory file `{"principal": <cid>, "keypair": <PEM>}`
   written to `$HOME/.config/eyg/signatories/persona2-pub.json` (0600). The
   principal CID was computed the way the hub computes it: CIDv1 / dag-json
   codec / sha2-256 over the canonical (sorted-key, compact) JSON of the
   `add_key` entry - verified against the existing `currency` anchor track's
   cached principal, which my derivation reproduced exactly. The CLI agrees:

   ```
   $ eyg signatory list
   Alias: "persona2-pub"
   Principal CID: baguqeeranntdbp6okgvxhjh65igvzggfuwncsojkkrlmhyt7az6ng2g4weqa
   Key ID: "GAVDABIGAMVWK4ADEEAKUPVHMPUPPB2YRSBGHMY6MOX2XSWR2QENIHLFQDMJKEQWSEZVHIQ="
   Key fingerprint (SHA-256, public-key DER): SHA256:iltR4YY9bnkGxtDNT4kvSd2RlNSSjM/sN8iLF5LCQF0
   ...
   Hub status: Network Error: TypeError: ECONNREFUSED: ...   (exit 0)
   ```

   Note the two different fingerprints in play - finding P2.2.

4. **The library**. Comments do not change a module's CID (content-addressed
   IR), so a copy with a touched header comment would collide with `currency`
   v1.0.0's CID. I made two genuinely distinct variants of
   `uat/currency/currency.eyg`: v1.0.0 adds `dollars_to_cents`, v1.1.0 adds
   `total` (the `currency_v2.eyg` addition). Bundled both:

   ```
   $ eyg bundle --entry persona2_currency.eyg --out persona2-currency-1.0.0.eygpkg
   baguqeera246p6kwbxxtgel4rb436l7cxgvqfoxnw6bbxrfsw7pdxj7gha77q
   $ eyg bundle --entry persona2_currency_v2.eyg --out persona2-currency-1.1.0.eygpkg
   baguqeeraglqraz5ogomzu25dim2u4dcqmarpfrccmd5nvu6f7sbs2kqanx6q
   ```

   `eyg check` refuses both variants - and also refuses the ORIGINAL
   `uat/currency/currency.eyg` ("error: code incomplete" at the unreachable
   `Error(_) -> { todo }` branch). Pre-existing, inherited; finding P2.6.

5. **Landed both bundles** in the publisher store under throwaway names
   (`eyg add ... --as persona2-v1-tmp`, `...-v2-tmp`); the add report printed
   the derived builtins and `contract: none reachable - the checker's default
   table` (cwd-relative; from the repo root persona-1 saw the contract CID -
   finding P2.7). Blocks now under
   `$HOME/.local/share/eyg/blocks/<cid>` for both CIDs.

6. **Placed the module bytes at the anchor** (the publisher's duty): copied
   both blocks to `.well-known/eyg/modules/<cid>` after verifying the paths
   did not exist; GET 200 on both. Served the public key (PEM) at
   `.well-known/eyg/keys/<keyid>` in both letter cases, mirroring how the
   currency track's key is served.

7. **Genesis publish**:

   ```
   $ HOME=/tmp/eyg-uat-persona-2 EYG_ANCHOR_TOKEN=persona2-fixture-token \
       eyg package init persona2-currency --key persona2-pub \
       --release 1.0.0=baguqeera246p6... --latest 1.0.0 \
       --anchor http://127.0.0.1:18940
   created record persona2-currency
     seq: 1
     cid: bafyreibozohpjplcwipef4uu4u3upeyqxxgfqjwdo4ytntozus66bdbqee
     key: F370BE097593B9438D1D1E7FF6730662A021915458FFAA65D534BF61E69E7B33
     latest: 1.0.0
     placed at: http://127.0.0.1:18940
   (exit 0)
   ```

   Server log shows the spec's write order: `POST /records/<cid>` then
   `PUT /_eyg/persona2-currency`. Local chain written under
   `name-records/persona2-currency/` + `record-blocks/`.

8. **Subscriber first contact** (isolated HOME `/tmp/eyg-uat-persona-2-sub`,
   fingerprint mode - the fingerprint taken from the out-of-band file, not
   from the anchor):

   ```
   $ HOME=/tmp/eyg-uat-persona-2-sub \
       eyg package resolve persona2-currency --anchor http://127.0.0.1:18940 \
       --fingerprint F370BE097593B9438D1D1E7FF6730662A021915458FFAA65D534BF61E69E7B33
   resolved persona2-currency from the anchor
     record: bafyreibozohpjplcwipef4uu4u3upeyqxxgfqjwdo4ytntozus66bdbqee (seq 1)
     key: F370BE097593B9438D1D1E7FF6730662A021915458FFAA65D534BF61E69E7B33
     module: baguqeera246p6... (1.0.0) - landed in the store
     pinned: later runs resolve offline through the witness tier
   (exit 0)
   ```

   Pin written: `trust/persona2-currency.json` with `seq_high_water: 1`;
   witness record under `record-blocks/`; module block under `blocks/`.
   Server log shows the ladder: pointer GET, key GET, pointer re-GET (the
   ladder re-fetches it as verification truth), record GET, module GET.

9. **The subscriber cannot reference the package by name.** Trying to use
   the pin the way a subscriber would (`@name`):

   ```
   $ eyg eval -c 'let {rent_payment, format} = @persona2-currency
   format(rent_payment(450000, 30))'
   error: unexpected `-` at position 38
   hint: view the syntax guide at https://eyg.run/guides/eyg-syntax-guide
   (exit 1)
   ```

   The lexer's `Name` token accepts lowercase letters, digits and
   underscores - no hyphens - while the record tier's `ns.name_problem`
   accepts any name without `/`, `\` or `..`. `@persona2_currency` parses
   but is a different, unpublished name ("package undefined"). Finding
   P2.3 - the brief's own suggested name (`persona2-currency`) is one the
   record tier signs but the language cannot reference.

10. **The update** (v1.1.0): bundle already done (step 4), block landed in
    the publisher store (step 5) and copied to the anchor's modules path
    (step 6):

    ```
    $ HOME=/tmp/eyg-uat-persona-2 EYG_ANCHOR_TOKEN=persona2-fixture-token \
        eyg package publish persona2-currency --key persona2-pub \
        --release 1.1.0=baguqeeraglqraz... --latest 1.1.0 \
        --anchor http://127.0.0.1:18940
    published persona2-currency
      seq: 2
      cid: bafyreiahlkdzhs3hbkhm3mkj3rtw7ze5go4mewpto52rols2wmhapqvddu
      releases added:
        1.1.0  baguqeeraglqraz5ogomzu25dim2u4dcqmarpfrccmd5nvu6f7sbs2kqanx6q
      placed at: http://127.0.0.1:18940
    (exit 0)
    ```

    Anchor pointer now names the seq-2 record; server log again shows
    POST-record-then-PUT-pointer.

11. **The subscriber receives it**:

    ```
    $ eyg package resolve persona2-currency --anchor http://127.0.0.1:18940 --fingerprint F370BE09...
    `persona2-currency` is already pinned to key F370BE09...; resolve will not
    overwrite a pin - pass --force to overwrite it          (exit 1)

    $ ... same command with --force
    resolved persona2-currency from the anchor
      record: bafyreiahlkdzhs3hbkhm3mkj3rtw7ze5go4mewpto52rols2wmhapqvddu (seq 2)
      module: baguqeeraglqraz... (1.1.0) - landed in the store
    (exit 0)
    ```

    `eyg trust list` now prints `persona2-currency ... seq >= 2`. The store
    carries BOTH module blocks (v1.0.0 and v1.1.0) and both record envelopes
    - the update is additive, the v1.0.0 pin keeps serving v1.0.0 bytes.
    The no-force refusal fires even though nothing had to move - finding
    P2.5.

12. **Safety probes** (all refused, all naming the cause, nothing moved):

    ```
    $ eyg package init persona2-currency ...          (again)
    a record for persona2-currency already exists locally; `eyg package publish`
    extends it - `eyg package init` makes genesis, once            (exit 1)

    $ eyg package publish persona2-currency --release 1.0.0=<v2 cid> ...
    the token 1.0.0 already names a different CID: releases are append-only,
    and a changed mapping is a fork                                    (exit 1)

    $ eyg package resolve ... --fingerprint <zeros>        (no --force)
    `persona2-currency` is already pinned to key F370BE09...; ... pass --force   (exit 1)

    $ ... --fingerprint <zeros> --force
    the pointer for `persona2-currency` names key F370BE09..., not the fingerprint
    you were told (0000...); nothing is pinned                          (exit 1)

    $ eyg package resolve ...                       (no key form at all)
    resolve needs the key, one way or another: --fingerprint <fp> for the
    out-of-band form, --key <pubkey> to supply the key directly        (exit 1)

    $ eyg package resolve persona2-nonexistent --anchor ... --fingerprint ...
    the anchor answered 404 for the pointer of `persona2-nonexistent` (exit 1)
    ```

    The pin was unchanged after every probe (`seq_high_water` still 2,
    `pinned_at` unchanged).

13. **`eyg package show persona2-currency`** renders the local chain: two
    records, both `sigs: verifies`, seq 2 `prev` = the genesis CID, releases
    `1.0.0 -> baguqeera246p6...`, `1.1.0 -> baguqeeraglqraz...`. Exit 0.

14. **Help surface cross-check**: `eyg help` lists `record init`,
    `record publish`, `record show` - but `eyg record show persona2-currency`
    fails with `error: no such file: /home/chexxor/Git/eyg-pkg-mgr/record`
    (exit 1): the bare `record` verb is not wired; only `eyg package ...` is
    (`["package", ..rest] -> record_args(rest)` in `args.gleam`). And
    `record resolve` - the subscriber's entry point - appears nowhere in
    help, though it works. Finding P2.4.

## Findings

### P2.1 - Signatory creation requires a hub; the record tier has no offline identity path, and the refusal does not name the origin

- Tried: the documented `eyg signatory initial persona2-pub` under the hard
  constraint that no command may reach the real hub (dead origin; the fixture
  anchor is not a hub - its POST returns 201 `{"placed":true}` while
  `submit_signatory_response` demands 200 + an archived entry, per
  `languages/gmo/packages/gleam_hub/src/eyg/hub/client.gleam:32-50`, so it cannot stand in).
- Command: `HOME=... EYG_ORIGIN=http://127.0.0.1:1 eyg signatory initial persona2-pub`
- Expected: a refusal that names what was tried, or an offline path - the
  record tier is advertised as evidence verifiable "without trusting the
  anchor or the hub", yet the identity needed to sign a record can only be
  created through the hub.
- Actual: `Network Error: TypeError: ECONNREFUSED: Unable to connect. Is the
  computer able to access the url?`, exit 1, no signatory saved. The origin
  is not named anywhere in the message (compare the CID path, which names
  every host tried). `guides/managing_signatories.md` does say "Creation
  requires the hub to be available", so this is documented - but no guide
  covers the hub-less record-tier workflow this repository's own UAT uses.
- Severity: **friction** - I finished by hand-crafting the store file (step
  3; the format is `{principal, keypair-PEM}` per
  `languages/gmo/packages/gleam_cli/src/eyg/cli/internal/store.gleam:100-140`, and the CLI
  accepted the result without complaint).
- Disposition: **fix** - either an offline signatory creation (the record
  tier needs no hub for anything after the key exists) or, at minimum, name
  the tried origin in the refusal and point the guide at a hub-less path.

### P2.2 - One key, two different "fingerprints"; the one `signatory show` prints is not the one `resolve` accepts

- Tried: reading the subscriber's out-of-band fingerprint from the signatory.
- Command: `eyg signatory show persona2-pub` vs the fingerprint
  `eyg package resolve --fingerprint` accepts.
- Expected: one fingerprint per key.
- Actual: `signatory show` prints
  `Key fingerprint (SHA-256, public-key DER): SHA256:iltR4YY9bnkGxtDNT4kvSd2RlNSSjM/sN8iLF5LCQF0`
  (base64 SHA-256 of the 44-byte SPKI DER - the hub tier's id), while the
  record tier's key id is the hex SHA-256 of the raw 32-byte public key
  (`F370BE09...`, `internal/keyids.gleam`). Handing a subscriber the
  fingerprint `signatory show` prints gets
  "the pointer for ... names key ..., not the fingerprint you were told".
- Severity: **friction** - a publisher following the guide's "tell your
  subscribers the fingerprint" duty from the signatory's own output publishes
  the wrong string.
- Disposition: **fix** - either unify the derivation or have `signatory
  show` print the record-tier key id alongside (it is the one subscribers
  need).

### P2.3 - Name rules diverge across layers: the record tier accepts hyphens, the `@name` grammar does not - a published library can be unreferenceable

- Tried: publishing under `persona2-currency` (the brief's own suggestion),
  then referencing it as a subscriber would: `@persona2-currency`.
- Command: `eyg eval -c 'let {rent_payment, format} = @persona2-currency ...'`
- Expected: the name the record tier signed is the name the language
  references.
- Actual: the record tier (`ns.name_problem`: refuses only empty, `/`, `\`,
  `..`) signed and placed the name; the parser's `Name` token accepts
  `[a-z][a-z0-9_]*` only, so `@persona2-currency` fails to parse
  ("unexpected `-`", with an operator-shaped hint), and `@persona2_currency`
  is a different, unpublished name. No existing `eyg_packages/` name uses a
  hyphen, so the divergence has never had to resolve. The refusal arrives at
  the subscriber's consumption point, not at `package init` - the earliest
  possible warning is one the publisher never gets. `guides/syntax.md` never
  states the `@name` charset (its example is `@standard`);
  `spec/ns_format.md` calls `name` just a string.
- Severity: **friction** (a hyphenated name is a dead end end-to-end; a
  publisher who picks a legal name is unaffected, but nothing tells them the
  charset).
- Disposition: **fix** - align the rules: refuse surface-illegal names at
  `package init` with the reason named, and state the charset in
  `syntax.md` + `publishing_modules.md`. (Escalate only if the intended fix
  is to widen the `@` grammar instead - that is a language decision.)

### P2.4 - Help advertises a `record` command family that does not exist, and omits `package resolve` entirely

- Tried: running the commands exactly as `eyg help` lists them.
- Command: `eyg record show persona2-currency`
- Expected: the chain render.
- Actual: `error: no such file: /home/chexxor/Git/eyg-pkg-mgr/record`
  (exit 1) - `record` is not a wired verb; it falls through to the script
  runner. Only `eyg package init|publish|show|resolve` exist
  (`args.gleam:408`). Help lists `record init/publish/show` and never lists
  `resolve` - the subscriber's entry point - anywhere. Same family as
  persona-1's P1.1 (`pack`), now on the record tier.
- Severity: **friction** - a new subscriber reading help cannot find the one
  command they need; the guides' `eyg package ...` spelling works.
- Disposition: **fix** - correct the help text (the `record` rows become
  `package` rows; add the `resolve` row with `resolve_usage`'s text).

### P2.5 - Every resolve against a pinned name demands `--force`, even a no-op; the "will not overwrite a pin" framing overstates

- Tried: re-running the resolve ceremony when the anchor and the pin are
  both at seq 2 (nothing to move), and before that, a resolve whose
  fingerprint was wrong.
- Command: `eyg package resolve persona2-currency --anchor ... --fingerprint <correct>`
- Expected (per `uat/reports/anchor-track.md` section 5): "a resolve that
  would move a pin is refused first".
- Actual: the refusal fires for ANY resolve against a pinned name, before
  any fetch, whether or not the pin would move - a pure no-op refresh exits
  1 and demands `--force`. The wrong-fingerprint refusal is also shadowed
  (probe order: pin refusal first, pointer comparison only under `--force`).
- Severity: **friction** - safe, but a subscriber re-running the ceremony
  after an anchor hiccup is told to force an overwrite that would not
  overwrite anything.
- Disposition: **fix** - refuse only when the resolve would move the pin
  (seq or key change), and let a no-op say so; or reword the message and
  the anchor-track claim to "any re-resolve of a pinned name".

### P2.6 - `eyg check` refuses the currency practice package, which `publishing_modules.md` tells publishers to run before publishing

- Tried: `eyg check` on my variants and on the original `uat/currency/currency.eyg`.
- Command: `eyg check uat/currency/currency.eyg`
- Expected: the guide's "Run `eyg check` before you publish" applies to the
  practice package.
- Actual: `error: code incomplete / hint: this expression is not yet
  implemented` at the unreachable `Error(_) -> { todo }` branch (line 18) -
  on the ORIGINAL file too, so pre-existing and inherited, not introduced by
  my variants. Bundle/eval/script work (the branch never runs); `check` is
  the strict static pass. The package's own contract is checked by
  `uat/currency/run_tests.eyg`, not by `check`.
- Severity: **wart** - nothing broke; the guide's advice and the practice
  package disagree.
- Disposition: **defer-with-named-trigger** - fix the practice package (make
  the impossible branch unnecessary) the first time `check` must pass on it,
  or add a line to `publishing_modules.md` noting `check` is stricter than
  eval on `todo`.

### P2.7 - The `add` report's `contract:` line depends on the current directory

- Tried: `eyg add` from `/tmp/eyg-uat-persona-2` (where my bundles live).
- Command: `eyg add persona2-currency-1.0.0.eygpkg --as persona2-v1-tmp`
- Expected: the same report persona-1 saw from the repo root (which printed
  the contract CID `baguqeerai6jjj...`).
- Actual: `contract: none reachable - the checker's default table`. The
  bundle is identical in substance; the report's contract line resolves
  against the cwd, so the same bundle reports differently in different
  directories. A publisher could read "none reachable" as "this bundle
  carries no contract".
- Severity: **wart** - cosmetic report variance, no behavioural difference.
- Disposition: **defer-with-named-trigger** - fix when a publisher is
  actually misled by it (the report should say where it looked).

## What worked well

- **The whole ceremony worked first try, in the guide's order**: bundle ->
  add -> place module bytes -> `package init` -> first contact ->
  `package publish` -> `--force` resolve. No retry was needed on any
  happy-path command.
- **Placement discipline is real**: both publishes show POST-record-then-
  PUT-pointer in the server log, exactly the spec's write order; the pointer
  never named bytes that were not there.
- **Every refusal named its cause** - re-init on an existing chain, the
  append-only fork ("a changed mapping is a fork"), the pin overwrite, the
  fingerprint mismatch (naming both the pointer's key and the told one),
  the missing key form, the 404 pointer - and none of them moved the pin,
  the chain, or the anchor (verified: `seq_high_water` and `pinned_at`
  unchanged after the whole probe set).
- **Append-only held end to end**: after the update the subscriber's store
  carries both module blocks and both record envelopes; `trust list` reads
  `seq >= 2`; the v1.0.0 bytes are still there, untouched.
- **The ladder's verification is visible**: the pointer is re-fetched
  mid-resolve as verification truth (server log), and the wrong-key fetch
  would be refused by hash, not by home.
- `package show` re-verified the whole chain on demand ("2 record(s),
  verified", both sigs verify) - a publisher can audit their own chain
  locally.
- The hand-crafted signatory was accepted without complaint: the store
  format is small and stable, and the CLI's own derivations (`signatory
  list`'s Key ID, the keyid in the record) matched mine exactly - the
  format is a usable interface, not just an implementation detail.
- Nothing hung; every command was local and sub-second; no command reached
  the real hub (dead origin on every call, anchor named explicitly).

Not exercised (out of scope for this brief): direct-key mode (`--key`
resolve), the witness tier answering a lost record, rollback and fork
refusals at the subscriber (all covered by `uat/reports/anchor-track.md`),
and `eyg publish` (the hub tier - unreachable under the constraints).