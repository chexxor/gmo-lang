---
name: Key custody
description: The human process around the signing keys of the record tier - who holds them, what happens on departure, compromise at 3am, and rotation.
languages: EYG, GMO
group: Tooling
order: 315
---

# Key custody

**Why this page exists.** A signed record is the security unit of the
namespace: whoever holds a record's signing key can mint resolution evidence
under that name - a packet, EYG's word for the named, published
unit - and directories, resolvers and the upgrade path all believe it.
The machinery enforces signatures, thresholds and live-key rules; it cannot
answer *who holds the key*, *what happens when a holder leaves*, or *what
to do at 3am when a key is compromised*. Those are human-process answers,
and this page states them. It is the precondition for the publisher
ceremony's team rung (P1): the ceremony must not launch without a stated
answer for teams.

The hub tier's key material is a different, older story - see
[Managing signatories](/guides/managing-signatories). This page is about the
keys the record tier signs with.

## What the machinery already enforces

So the process below is not asked to do work the code does not do:

- A record's `keys` slot is `{active, threshold, next}`. At least
  `threshold` signatures must verify, and at least one must come from the
  key the record names as active (`loam/ns_record.gleam`,
  `verify_envelope`).
- A directory pointer names a keyid. A resolver accepts a pointer naming the
  record's active key or its announced successor (`keys.next`) - the
  rotation window - and refuses any other key as Corrupt
  (`loam/anchor.gleam`, `pointer_names_a_live_key`).
- A record is signed over its canonical bytes; tampering with any field,
  known or unknown, refuses the record (the received-bytes rule,
  `spec/ns_format.md`, "Extension rule").
- Private keys live in the signatory store and never leave it (P1's
  contract (d): the ceremony signs with the store, it never exports a key).

What this CLI can express today is narrower than the machinery. `eyg packet
publish` signs the genesis record and nothing else it can build: `seq: 1`,
one `--key`, `threshold: 1`, no successor (`keys.next: none`)
(`languages/gmo/packages/gleam_cli/src/eyg/cli/record.gleam`). No flag raises the threshold,
announces a successor, or carries a second signature, and there is no
revocation surface. The ceremonies below - threshold rotation, the successor
window, the dual-signed rotation, the revocation it triggers - are the record
format's (`spec/ns_format.md`, chain rule 5 and "The signing state") and the resolver's
(`loam/anchor.gleam`, `pointer_names_a_live_key`), and they are enforced on
records that carry them (`loam/ns_record.gleam`'s `verify_envelope` checks the
threshold and the active-key signer), but they are not constructible from this
CLI today. Where a step below needs a surface the CLI does not have, the step
says so; the gap is recorded as a product finding in
`notes/docs-gap-register.md` (ROT-D1..ROT-D4).

What none of that answers: who is a legitimate holder, and what the
organisation does when that answer changes.

## Who holds the org key

The org key is the key the organisation's records name as active. Holding
it means: being able to sign a new record for the org's names, and being a
threshold signer for rotations.

| role | who | what they hold |
| --- | --- | --- |
| primary holder | _(operator fills in)_ | the org key's private key, in the signatory store of a machine the org controls |
| backup holder | _(operator fills in)_ | a recovery key registered in `keys.next` before any rotation, held identically |
| ceremony approver | _(operator fills in)_ | confirms out of band that a signing request is legitimate before it is signed |

Rules that do not bend:

1. The private key never leaves the signatory store. Not in a file copy,
   not in a message, not in a backup archive. A second holder gets the same
   ceremony run on their own machine, not a copy of the key.
2. `threshold` is at least 2 for any name the org publishes under, so no
   single holder can unilaterally sign a new record - and so a single
   departed holder cannot freeze the name. This rule is policy the org
   upholds, not a property this CLI enforces: `eyg packet publish` writes
   the genesis record with `threshold: 1`, no flag raises it, and nothing
   refuses a record below the org's threshold. Until the CLI can carry a
   threshold, rule 2 binds the people, not the machine.
3. The approval step (role 3) happens out of band - a channel the holder
   and approver share that is NOT the channel being attacked.

## Departure revocation

When a holder leaves (job change, loss of trust, unknown), the org rotates
them out. A departed holder is not trusted to keep signing, and not trusted
to keep quiet:

1. The remaining holders run the rotation ceremony: sign a new record whose
   `keys` slot names the new active key and pre-commits the successor in
   `next`, signed by the old active key and the new key (the rotation is
   signed by both - `spec/ns_format.md`). The record format supports this
   ceremony; this CLI cannot yet express it - `publish` takes one `--key` and
   writes no successor - so until that lands, step 1 is done off-CLI or not
   at all (product finding, register ROT-D3).
2. Place the new record at every directory that serves the name (git push /
   DNS TXT placement - the ceremony prints what it cannot write).
3. Notify out of band (the rotation-notification rule below), because a
   client that has not re-resolved still holds the old record and still
   believes the old key.
4. The departed holder's client pins now refuse: after the new record
   lands, a pointer naming the departed key is outside the active/next set
   and resolves as Corrupt. Revocation is automatic once the record lands;
   the human work is steps 1-3. Note the trigger, though: the resolver rule
   is shipped (`loam/anchor.gleam`), but a rotation record cannot land
   through this CLI today - there is no successor surface to announce - so
   until it can, this step is a consequence of records the format supports,
   not of anything the CLI writes (register ROT-D2, ROT-D4).

If the departure is hostile (the holder will not cooperate), threshold 2
means the remaining holder alone cannot sign - the backup holder and the
approver must both act, and if they cannot, the name is frozen: directories
keep serving the last record, resolvers keep believing it until it is
superseded, and the org's out-of-band channel says so. Freezing is safe by
design: a frozen name serves stale evidence, never false evidence.

Retiring a packet for good is **deaccession** - the museum word for taking
an object out of the collection. The system's shipped practice today is the
freeze: a frozen name serves stale evidence, never false evidence, and the
directory serves nothing new under it. A permanent deaccession - the name
leaves the directory for good - is the gap the term names; until a
deaccession record exists, freezing is the practice deaccession describes.

## The 3am runbook

A key is compromised when an unauthorised person can sign as the org. The
runbook, in order:

1. **Stop publishing.** No new records from any org key until the review
   below is done. This does not protect anything by itself - it stops the
   damage from being compounded.
2. **Rotate from the backup.** The backup holder runs the rotation
   ceremony (above) with the recovery key: new record, new active key,
   signed old-and-new. If the compromised key IS the old active key, the
   rotation must be signed with the compromised key and the new key - and
   that is a race: the attacker holds the same old key and could sign
   their own record first. Sign immediately, and treat step 3 as the real
   defence - if the rotation cannot be completed before the attacker acts,
   the name is frozen, not rotated. If the rotation completes and the
   threshold is met, the new record supersedes everything the attacker
   signed before it.
3. **Freeze if you cannot rotate.** If no un-compromised threshold can
   sign, the name is frozen (above) and the out-of-band channel carries the
   freeze notice. Clients with the last-seen witness keep resolving the
   frozen record offline; they will not learn of the compromise until the
   name is unfrozen - which is why step 4 exists.
4. **Notify out of band.** Every consumer the org knows about - internal
   teams first - is told on a channel the attacker does not control: the
   name is compromised/frozen/rotated, when, and what to re-pin.
5. **Review, then unfreeze.** Who got in, what they signed (the chain is
   the audit log - every record is append-only and signed), what they
   changed. Only then does a new ceremony produce a new active key and the
   freeze lifts.

What the runbook does NOT do: it does not attempt to retract signed
records. Records are append-only; a compromised signature cannot be
un-signed, only superseded and announced. That is the design: evidence
that can be secretly retracted is not evidence.

## Out-of-band rotation notification

Rotation is signed, but signature does not travel: a client that cached the
old record keeps believing the old key until it re-resolves. So every
rotation carries a notification beside it:

- **Where:** the org's out-of-band channel (operator fills in: mailing
  list, chat, whatever the teams actually watch). Not the hub, not the
  directory - those are what is being rotated around.
- **What it says:** the name, the old keyid, the new keyid, the record CID
  of the new record, the date. The pointer and record bytes are public
  evidence; the notification's job is to tell people where to look.
- **When:** before or at the same time as the record lands, never after -
  a client re-resolving mid-rotation must be able to tell the new record
  from an attack.

The rotation window (`keys.next`) makes this survivable rather than
critical: during the window, a pointer naming either the old active key or
the announced successor resolves. The notification closes the window;
without it, the window is a hole where a stale client meets a fresh key.

## What this page leaves to the operator

The role table is deliberately unfilled: the delegate does not know who the
org's holders are, and a page that invents names is worse than one that
asks for them. The operator fills the table, confirms the threshold-2 rule,
and names the out-of-band channel. The page is a precondition, not a
formality: P1's team rung does not launch until it is.