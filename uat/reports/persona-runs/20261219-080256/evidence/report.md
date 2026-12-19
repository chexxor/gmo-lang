# Rotation UAT report — rot_uat1_20261219080256

CLI `$CLI` = /home/chexxor/Git/eyg-pkg-mgr/packages/gleam_cli/dist/eyg-pkg-mgr; dead origin http://127.0.0.1:1 except --directory http://127.0.0.1:18940. K1 (active) `B5E883CA122FF5512693C77EBAF77E9B2F46441C1686D560B258A020FA67759E`, K2 `92A769C156AFF1CBC83FCA55FA462BFB8EDD88C69BCCD0243B2E1F9075B56B3`. Module `baguqeera246p6kwbxxtgel4rb436l7cxgvqfoxnw6bbxrfsw7pdxj7gha77q`, genesis `bafyreiaajl5qho7ggdmizpbqakithgwu26pqq2cvlhf5nouyspm32mzlx4` (seq 1). Consumer: /tmp/eyg-uat-rot-20261219-080256/work/subscriber-project/main.eyg.

Verdicts: R1 RESOLVED; R2 NOT-CONSTRUCTIBLE (step-1 refusal REFUSED-AND-NAMED); R3 RESOLVED; R4 NOT-CONSTRUCTIBLE (axis FIRST-TRY); R5 ACCEPTED.

## Rotation verdict: consumers keep working, AND refusals name the cause — for the steps the CLI can do; rotation itself is not constructible
- Consumers keep working after the rotation attempt (R3): `eyg run` → exit 0 `135000`; `eyg lock --verify` → exit 0 current; `trust list` still pins K1; K1 resolve refusal is already-pinned (named, with --force hint); fresh-HOME K2 resolve → exit 1 naming pointer key K1 vs told fingerprint K2, "nothing is pinned".
- The refusal names the cause for K2 publish: exit 1 `no signature verifies against the record's active key B5E883CA...` (R2). Dual-signing is refused differently: `a second --key; --key is given once`.
- But a rotation cannot land at all: no `--next`, no second signature, no threshold flag (R4). `cultivar show` stays `active=K1 threshold=1 next=-` even after a legitimate K1 extension to seq 2. The documented ceremony is format-level only; key_custody.md itself concedes this.

## Findings
- ACCEPTED (R5): `eyg trust rot_uat1_20261219080256 <K2 hex> --from http://127.0.0.1:18940` in fresh HOME work/sub-repin2 → exit 0, trusted K2, though no record/pointer names K2. PEM-as-argument also exit 0 (work/sub-repin3). Subsequent `cultivar resolve --fingerprint <K2> --force` → exit 1 pointer names K1, "nothing is pinned", yet `trust list` still pins K2 — trust pin survives failed resolve. `trust` pins what it is handed, silently, unbound to any record.
- UNDER-NAMED: none observed — every refusal encountered named condition/key/pointer (signatory initial ECONNREFUSED; K2 publish; dual --key; already-pinned; K2 fingerprint).
- BLOCKED: none for R1-R4/R5; R4 claim 4 (revocation) unobservable only because rotation is NOT-CONSTRUCTIBLE, recorded as such, not BLOCKED.
- No blindness breach: only guides/learn, guides/use, uat/harness/fixtures, uat/anchor/www (read-only), uat/currency, CLI binary touched.
