# Report — rot_uat1_20261219065044

## Rotation verdict: consumers keep working; rotation itself is NOT-CONSTRUCTIBLE
After the rotation attempt, the consumer still runs offline (`eyg run` exit 0, `135000`), `eyg lock --verify` is current, and `trust list` still pins K1 at seq>=1. Every refusal at resolve time names the cause (pointer names K1 vs told K2; already-pinned + --force). But no rotation landed: `cultivar publish --key k2` refused (exit 1: `no signature verifies against the record's active key <K1>`), dual `--key` refused, `--threshold` is not a flag. The documented dual-signed rotation has no CLI surface (guides/use/key_custody.md:45-53, 95-99 admits this). So: **consumers keep working, AND the rotation ceremony cannot be performed through this CLI.**

## Scenario verdicts
- R1 RESOLVED — baseline genesis K1, resolve/procure, consumer run 135000, lock current.
- R2 NOT-CONSTRUCTIBLE — see above; first publish refusal was REFUSED-AND-NAMED, but ceremony has no surface.
- R3 RESOLVED — consumer/lock/trust unchanged; fresh-HOME K2 resolve refused naming pointer key.
- R4 NOT-CONSTRUCTIBLE, axis FIRST-TRY — all 5 claims DOC-MISSING as CLI surfaces (keys.next, dual-sign, threshold, revocation landing, re-pin check).
- R5 ACCEPTED — see finding below.

## Findings
### ACCEPTED (R5): `eyg trust` pins a key no record names, silently
Fresh HOME `/tmp/eyg-uat-rot-20261219-065044/work/sub-trustprobe`:
```
HOME=.../sub-trustprobe EYG_ORIGIN=http://127.0.0.1:1 $CLI trust rot_uat1_20261219065044 <K2 raw-hex> --from http://127.0.0.1:18940
# exit 0: trusted rot_uat1_20261219065044 key: C40BC8...4723A2 from: http://127.0.0.1:18940
# trust list: K2, no seq. Pointer still names K1; no record names K2.
```
`trust` binds the handed key to name+origin only — no record, active/next, or pointer check. Subsequent resolve --fingerprint K2 then refuses `already pinned to key <K2> ... --force` (named, but the pin itself was unsafe). PEM form via shell argument fails `too many arguments` (multiline); hex form is the working path per help.

### UNDER-NAMED / BLOCKED
None. All refusals observed named their cause (active key, pointer key, already-pinned, not-a-flag, second --key).

## Manifest
See manifest.json / decision-log.md in this work dir.
