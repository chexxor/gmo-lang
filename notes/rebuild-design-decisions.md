---
name: rebuild-design-decisions
description: The trade-offs behind `eyg rebuild` (P2) - what "recompile from IR" means here, how the repro/v1 pins fill, why the contract Default refuses, and what P3 inherits.
date: 2026-12-16
---

# `eyg rebuild`: design decisions (P2)

The mechanism is in `languages/gmo/packages/gleam_cli/src/eyg/cli/rebuild.gleam`'s header;
this note carries the trade-offs the code does not show.

## 1. "Recompile from IR" is re-emission, not codegen

The plan's P2 says "recompiles a module from IR and compares the emitted
bytes' CID". The verify contract is the authority: "rebuild of a known module
reproduces the same bytes (CID match)". The artifact a CID addresses is the
module's IR block, so the rebuild decodes the block and re-emits it through
the toolchain's canonical encoder; the emitted bytes must hash back to the
CID. Running codegen (IR -> JavaScript) was rejected as the check: there is
no stored expected JavaScript CID to compare against, and codegen
determinism is already the compile cache's territory (M5.5 keys on program
CID + compiler version + target + contract + foreign + backend - the same
components the repro predicate pins). The two claims stay separate: rebuild
attests the IR bytes; the cache attests the codegen path.
**Trigger:** a JS-level reproducible-build claim is requested - then the
rebuild grows a codegen step and the cache key's components become its pins.

## 2. The contract `Default` refuses the attestation, not the verdict

`contract.resolve` returns `Default` when no contract file is reachable (the
checker's default table carries the names). The byte verdict is premise-free
and still runs; the attestation refuses, because it pins premises by address
and the default table has no address - "a check against an unnamed premise is
the hole the contract's address closes" (the contract ladder's own rule,
response 10's Change 2). The refusal names `--contract`.
**Trigger:** the default table grows an address of its own (a contract
document for it) - then `Default` fills the pin instead of refusing.

## 3. The host declaration pin: three fills, one refusal

- No `--certificate` named: the declaration in force is the module's own - it
  travels inside the module's bytes - so the subject CID IS its address.
- Exactly one certificate: the CID its bytes hash to, the same construction
  the contract's address uses (`contract.cid_of_file`).
- Two or more: refuse - the pin is one CID, and a digest-of-digests would be
  a new artifact shape invented before a consumer asked for it.

The certificate-provenance rule (`refuse_extracted_certificates`) is not
re-applied here: that rule guards GRANTING, and the pin grants nothing - it
addresses.
**Trigger:** the interface block's reserved `requires` slot is ruled on (the
9/10 reconciliation) - the host declaration may then pin that artifact
instead, and the fill changes with it.

## 4. `analysis_version` is filled by the pipeline constant

`ReproPredicate.analysis_version` has no runtime identifier to fill from:
`gleam_analysis` exposes no version constant, and a package's `gleam.toml`
version is not readable at runtime. `version.version` - the compiler
pipeline's version constant - names the toolchain era, which is what the pin
is for. `backend` fills from `version.target` ("javascript"), matching the
field's documented examples.
**Trigger:** analysis grows its own runtime version constant, or diverges
from the pipeline's versioning - then that constant fills the field and the
semantics bump in the same commit.

## 5. Timestamps are seconds; the clock is milliseconds

The container documents the predicate timestamps as Unix seconds; the host's
`Now` effect reports milliseconds (`loam/system.gleam`'s
`seconds * 1000 + nanos / 1_000_000`). The command divides by 1000. Two
rebuilds inside one second yield the same statement CID - a feature for
stability, not a bug. Changing the unit later is a container change.

## 6. No signing in P2; "before anything is signed" reads as "produced"

The shipped container (chunk e) carries subject, predicateType and predicate,
and no signature slot. The plan's P2 says "a signed repro/v1 attestation";
the container cannot carry a signature, and the issuer keying, `issued` and
the signed record are P3's layer (response 9 item 5 keeps the publisher's
signature separate from the attestation). P2 emits the unsigned statement -
the first producer, per the plan ("rebuild is the first attestation
producer"). Adding a signature slot to the container is a container change -
escalation territory.

## 7. Storage is P3's; `--out` is the record handoff

P2 writes the attestation's canonical bytes to `--out <file>` when asked and
prints the statement CID either way. Landing attestations in a store
namespace is P3 ("an attestation store namespace beside `record_store`"), so
P2 does not pre-empt it: no attestation block lands in `blocks/` (the module
IR store) and no new store module is created.
**Trigger:** P3 - it gains the import path (`eyg attest add <file>` or a
rebuild `--record` flag) into its own namespace.