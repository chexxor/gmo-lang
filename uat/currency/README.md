# currency - the QA/UAT practice package

A small library for the package-system practice: amounts are integer
cents, percentages are whole percents of 100, and the arithmetic is
deterministic - no floating point, no effects, no network.

## Why cents

EYG has no floating point, and money is exactly the domain where
rounding matters. An amount is an Int counting cents. A bucket
(`amount * percent / 100`) truncates toward zero, so the buckets never
take more than the amount; the split reports the leftover as its
`remainder`. Amounts are non-negative; negative inputs are not
supported and their truncation is not part of the contract.

## What it exports

| function | shape | meaning |
| --- | --- | --- |
| `bucket` | `(amount, percent) -> amount` | the share a whole percent of an amount takes |
| `rent_payment` | `(income, percent) -> amount` | the share of income the rent percent takes |
| `split` | `(amount, allocations) -> {buckets, allocated, remainder}` | the amount split by a list of `{name, percent}`; buckets keep the allocation order |
| `format` | `(amount) -> "$1350.00"` | dollars and cents, two digits |

## Running the tests

```sh
eyg script uat/currency/run_tests.eyg
```

The runner compares every check in `test.eyg` - a plain list of
{name, value, expected}, no test framework - prints one line per
check, and exits non-zero when any failed. The checks are the package's
contract: a change that drifts a value fails the suite by name.

## How this package travels

This directory is standalone on purpose: it is practice material for
the package workflows, not part of the standard library (`eyg_packages/`
stays untouched). The distribution practice covers both tracks - the
bundle track (`eyg bundle` -> `eyg add` -> `eyg lock`, fully offline)
and the anchor/record track (a signed record at a local fixture anchor,
`eyg package resolve` first contact, `eyg package publish` updates).
The transcripts live in `uat/reports/`.