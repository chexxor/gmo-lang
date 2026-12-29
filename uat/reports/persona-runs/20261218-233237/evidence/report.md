# Report — Trust Architect: key-rotation lifecycle UAT

Run: `rot_uat1_20261218233237` · 2026-12-18 · CLI: `languages/gmo/packages/gleam_cli/dist/eyg-pkg-mgr`
(feat/package-manager build) · fixture anchor `http://127.0.0.1:18940` · dead hub origin
`http://127.0.0.1:1` for every non-directory command.

## The contract question, answered

**After a rotation attempt, do consumers keep working, or does a refusal name the cause?**

Both, and that is the coherent story — with three findings on the margins:

1. **Consumers keep working.** After the rotation attempt (and after a legitimate
   chain extension under the same active key), the subscriber's program still prints
   `135000`, `eyg lock --verify` still says current, and the K1 pin is intact. The
   failed K2 publish left no partial state anywhere: local chain and anchor pointer
   were byte-identical after the refusal.
2. **Refusals name the cause** at every step that refused — with one generic exception
   (finding 2 below):
   - R2, publish under the NEW key K2 → exit 1: *"no signature verifies against the
     record's active key CCBA7D1B…0E3B"* — names the condition and the key.
   - R3 step 5, fresh HOME told the K2 fingerprint → exit 1: *"the pointer for
     `rot_uat1_20261218233237` names key CCBA…0E3B, not the fingerprint you were told
     (E065…66B); nothing is pinned"* — names the pointer key, the told fingerprint and
     the clean outcome. A consumer re-pinned to a new key cannot land against a stale
     pointer, and is told exactly why.
3. **But the documented rotation ceremony is not constructible through this CLI**, and
   the trust ceremony that is its consumer-side counterpart accepts too much (findings
   3–4). The honest lifecycle verdict: the refusal machinery works and names causes,
   but the rotation itself — dual-signed record, `keys.next` successor announcement,
   threshold ≥ 2 — has **no CLI surface at all**.

## Scenario verdicts

| # | Scenario | Verdict |
|---|----------|---------|
| R1 | baseline lifecycle | RESOLVED — every step behaved as the guides say |
| R2 | rotation attempt, documented way | REFUSED-AND-NAMED (step-1 attempt); the documented dual-signed ceremony itself: NOT-CONSTRUCTIBLE |
| R3 | consumers after the attempt | RESOLVED — coherent at every step; step 5 REFUSED-AND-NAMED |
| R4 | guides vs CLI trace | axis FIRST-TRY; doc verdicts below |
| R5 | re-pin probe | **ACCEPTED** — the run's loudest finding |

## Findings

### 1. (R5) ACCEPTED — `eyg trust` pins a key no record names; the locator is never checked

```
HOME=work/sub-trust EYG_ORIGIN=http://127.0.0.1:1 \
  $CLI trust rot_uat1_20261218233237 <K2 public PEM> --from http://127.0.0.1:18940
exit 0: trusted rot_uat1_20261218233237
          key: E0656189007205B94D86009AFA7A8BF26E20C014335E7FC26F1EF6C6422FE66B
          from: http://127.0.0.1:18940
```

K2 is not the record's active key (K1), not in `keys.next` (empty), and not what the
pointer names. The trust ceremony pinned it with no warning. Proof it binds the key to
nothing — the same command against a DEAD origin also pins:

```
$CLI trust rot_uat1_20261218233237 <K2 PEM> --from http://127.0.0.1:1   → exit 0, pinned
```

The `--from` locator is stored metadata, never consulted at pin time. Mitigation:
downstream, the bad pin fails safe — `cultivar resolve` in that HOME refuses (pin
stickiness: *"already pinned to key E065…; resolve will not overwrite a pin — pass
--force"*), and no record, module or evidence ever lands under K2. The danger is
operator belief: they think they pinned the rotated key; nothing reconciles pin vs
record, and the refusal they meet speaks of pin overwrite, not of the contradiction.

### 2. (R4 probe) UNDER-NAMED — the live-key refusal is generic

Pointer poisoned (my own name's path, restored after) to name K2 — a key outside the
record's active/next set — with K2's public bytes served so the resolver could reach
the check:

```
$CLI cultivar resolve rot_uat1_20261218233237 --directory http://127.0.0.1:18940 \
  --fingerprint <K2ID>        → exit 1: "the directory's bytes are not a sound record for this name"
```

The refusal fires (the live-key rule holds), but the diagnostic names no condition —
signature-vs-pointer-key, or pointer key outside active/next? — and does not surface
the `Corrupt` result `guides/use/key_custody.md` promises (*"resolves as Corrupt"*).
Every other refusal in this run named its cause; this one does not. Wart candidate.

### 3. (R2/R4) NOT-CONSTRUCTIBLE — the documented rotation has no CLI surface

`guides/use/key_custody.md`: *"sign a new record whose `keys` slot names the new active
key and pre-commits the successor in `next`, signed by the old active key and the new
key (the rotation is signed by both)"*. The CLI's publish surface carries a single
`--key <alias>`; no dual-sign flag, no `--next`, no `--threshold` anywhere in
`eyg --help`. The single-key attempt is refused (naming the active key — the run's core
positive result), and the control probe proved the refusal is key-specific: publish
signed by the ACTIVE key succeeded (seq 2, placed). A successor can never be announced;
threshold can never be set; the rotation window is library machinery, unreachable here.
Minor wart: `cultivar publish --help` parses `--help` as a record name (*"no local
record for --help"*), so per-subcommand usage does not exist.

### 4. (R4 claim 3) DOC-WRONG — threshold ≥ 2 vs a CLI that signs threshold=1

`key_custody.md`, "Rules that do not bend": *"`threshold` is at least 2 for any name the
org publishes under, so no single holder can unilaterally sign a new record."* This CLI
signed genesis with `threshold=1` (`cultivar show`: `keys: active=CCBA… threshold=1
next=-`), no flag raises it, and nothing refuses threshold < 2. The page also says "the
machinery enforces signatures, thresholds and live-key rules" — the machinery enforced
none of the threshold rule. A single holder can unilaterally extend this name's chain,
exactly what the rule exists to prevent.

### 5. Wart — case-sensitive pointer-vs-fingerprint comparison

Pointer naming the SAME keyid in lowercase, told fingerprint uppercase → exit 1:
*"the pointer … names key e065…66b, not the fingerprint you were told (E065…66B)"* —
two strings identical but for case, declared a mismatch. Safe refusal, but a directory
that re-spells a keyid in another case denies resolution, and the diagnostic reads as a
bug. (The fixture anchor serves key files in both cases; the record tier names keys in
UPPERCASE, and `resolve --fingerprint` compares case-sensitively.)

### 6. Observations (no verdict)

- The anchor serves the module's **canonical IR** at `/.well-known/eyg/modules/<cid>`;
  the CID is over the IR, not the source text. Source→CID via `$CLI cid`; procurement
  re-hashed on arrival and passed.
- The documented `signatory initial` path refuses under a dead hub, cause named
  (*"the hub at http://127.0.0.1:1 could not be reached: Network Error…"*, exit 1),
  and saves nothing — the operator recipe was used instead, as sanctioned.
- `eyg signatory show` prints a DIFFERENT fingerprint (SHA256 over the DER); the
  resolve ceremony uses the record-tier keyid (SHA-256 of raw public key bytes).
  `publishing_modules.md` warns of exactly this; confirmed observed.
- Re-resolving with a fingerprint EQUAL to the existing pin still refuses
  (*"already pinned … pass --force"*) — documented stickiness ("a later resolve moves
  it only with --force"), recorded so the harness does not read it as a failure.
- After the failed K2 attempt and the successful K1 extension, the chain carries
  seq 1–2, both `sigs: verifies`, active=K1, next=- throughout; the pointer names the
  seq-2 record and K1. No key rotation occurred at any point in this run.

## R4 doc verdicts (claims quoted in the decision log)

| Claim (key_custody.md) | Verdict |
|---|---|
| resolver accepts pointer naming active key or `keys.next`, refuses others as Corrupt | DOC-MISSING — record carries the slot; no CLI announces a successor; refusal fires but generically |
| rotation signed by both old active and new key | DOC-MISSING — no CLI surface; guide presents the ceremony without saying so |
| threshold ≥ 2 for any org-published name | DOC-WRONG — CLI signs threshold=1, no way to set it |
| revocation automatic once the record lands | DOC-MISSING — no revocation surface; precondition unreachable via CLI |
| out-of-band notification tells people where to look | no verdict — human process, honestly scoped; re-pin surface = `eyg trust` / `resolve --force` (see findings 1–2) |

Mapping axis: **FIRST-TRY** — the guides' rotation story carried the whole trace; the
only dead end was the missing per-subcommand `--help`.

## Final statement

The rotation verdict: **consumers keep working, and the refusals that fire name the
cause** — R3 steps 1–4 and R2 step 1 and R3 step 5 all behave as the documentation
says, with the consumer program printing `135000` throughout. The lifecycle's weak
points are not in the refusal path but around it: the rotation ceremony itself cannot
be expressed by this CLI (finding 3), the threshold rule the ceremony depends on is
contradicted by the CLI's default (finding 4), the live-key refusal is under-named
(finding 2), and the trust re-pin ceremony accepts a key no record names, silently and
from an unverified locator (finding 1 — ACCEPTED).
