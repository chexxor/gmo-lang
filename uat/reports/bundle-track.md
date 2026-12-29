# Bundle-track transcript

2026-12-17, worktree `/home/chexxor/Git/eyg-pkg-mgr` @ f33711ac, CLI
`languages/gmo/packages/gleam_cli/dist/eyg-pkg-mgr` (built from this branch, reports
`eyg "dev"`). Two isolated machines: separate `HOME` dirs
(`/tmp/eyg-uat-sample-a`, `/tmp/eyg-uat-sample-b`); machine B is given
the bundle file directly, the way a bundle crosses a chat channel.
Machine B's runs set `EYG_ORIGIN=http://127.0.0.1:1` - a dead origin -
so every resolution that succeeds is served from the store and the
lockfile, with no network.

## 1. Alice packs the currency package

```
$ HOME=$HOME_A eyg bundle --entry uat/currency/currency.eyg --out /tmp/currency.eygpkg
baguqeeralabsox4igjwztvfmjgig3b3rmf3ahxnmizo7jimsbjxub4f764sq
```

The bundle carries the currency module and its (empty) local import
closure; the root CID is printed.

## 2. Machine A adds the bundle under the name `currency`

```
$ HOME=$HOME_A eyg add /tmp/currency.eygpkg --as currency
Added currency baguqeeralabsox4igjwztvfmjgig3b3rmf3ahxnmizo7jimsbjxub4f764sq
requires (derived from 1 block):
  builtins: !int_add, !int_compare, !int_divide, !int_multiply, !int_subtract, !int_to_string, !list_fold, !string_append
  host grants needed: none
  contract: baguqeerai6jjjoisyhjbvv2f3zkr2fp5cptoiwdjsu7lwp6mdtocq7av3f3q (/home/chexxor/Git/eyg-pkg-mgr/spec/builtins.json)
declared effects (under your declarations): none
attestations in the local store: none
```

## 3. The sample project evaluates through the name

`uat/projects/rent-budget/main.eyg` imports `@currency` and computes the
rent payment (30% of the salary) and the salary buckets (rent 30, food
25, hobbies 15):

```
$ HOME=$HOME_A eyg eval uat/projects/rent-budget/main.eyg
{
  plan: {
    allocated: 315000,
    buckets: [
      {cents: 135000, name: "rent"},
      {cents: 112500, name: "food"},
      {cents: 67500, name: "hobbies"},
    ],
    remainder: 135000,
  },
  rent: 135000,
  rent_formatted: "$1350.00",
  salary: 450000,
  salary_formatted: "$4500.00",
}
```

## 4. Lock, verify

```
$ HOME=$HOME_A eyg lock uat/projects/rent-budget/main.eyg
Locked 1 package in /home/chexxor/Git/eyg-pkg-mgr/uat/projects/rent-budget/eyg.lock

$ HOME=$HOME_A eyg lock --verify uat/projects/rent-budget/main.eyg
The lockfile at /home/chexxor/Git/eyg-pkg-mgr/uat/projects/rent-budget/eyg.lock is current
```

The lockfile (`eyg/lock/1`, committed beside the source) pins
`currency` to the bundle's root CID with provenance `local`:

```json
{"spec":"eyg/lock/1","entries":[{"name":"currency","cid":"baguqeeralabsox4igjwztvfmjgig3b3rmf3ahxnmizo7jimsbjxub4f764sq","record":"local"}]}
```

## 5. Offline on machine A: dead origin, same numbers

```
$ HOME=$HOME_A EYG_ORIGIN=http://127.0.0.1:1 eyg check --offline uat/projects/rent-budget/main.eyg
(types printed: the plan's shape, exit 0)

$ HOME=$HOME_A EYG_ORIGIN=http://127.0.0.1:1 eyg eval uat/projects/rent-budget/main.eyg
(same report as step 3, exit 0)
```

## 6. Machine B: fresh state, identical CID, same numbers

```
$ rm -rf $HOME_B && mkdir -p $HOME_B
$ HOME=$HOME_B eyg add /tmp/currency.eygpkg --as currency
Added currency baguqeeralabsox4igjwztvfmjgig3b3rmf3ahxnmizo7jimsbjxub4f764sq

$ HOME=$HOME_B EYG_ORIGIN=http://127.0.0.1:1 eyg eval uat/projects/rent-budget/main.eyg
(same report as step 3, exit 0)
```

The CID is the same number on both machines - the bundle's root, re-hashed
by the same loader - and the lockfile pin resolves on B through the store
the add landed, with the hub dead.

## What the transcript proves

- identical CIDs on two machines (steps 1, 2, 6);
- a current lockfile (step 4);
- offline reproduction of the rent and bucket numbers from a fresh
  state with no network (steps 5, 6).