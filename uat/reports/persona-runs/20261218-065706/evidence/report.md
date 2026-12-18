# Trust Architect UAT report — ta_uat1_20261218065706

- CLI: `/home/chexxor/Git/eyg-pkg-mgr/packages/gleam_cli/dist/eyg-pkg-mgr` (branch feat/package-manager)
- Anchor: `http://127.0.0.1:18940` (fixture), dead origin `http://127.0.0.1:1` everywhere else.
- Work dir: `/tmp/eyg-uat-ta-20261218-065706/work` (W), pub HOME `/tmp/eyg-uat-ta-20261218-065706/pub`, sub HOME `/tmp/eyg-uat-ta-20261218-065706/sub`.

## S1 — effect-policy refusals

### 1a — deny-all refuses a write — REFUSED-AND-NAMED
Command:
```
EYG_ORIGIN=http://127.0.0.1:1 $CLI run --policy W/deny.eyg W/probe.eyg
```
Policy: full 18-field record; file effects denied with `deny("write_file denied by policy")` style reasons, deterministic helpers passed, `env: (_) -> { Mock(None({})) }`.
Output: `write_file denied by policy` (stdout). Exit code: 1.
File check: `W/should-not-exist.txt` ABSENT (`ls: cannot access ... No such file or directory`).
Verdict: REFUSED-AND-NAMED — the refusal names the effect. Note: the diagnostic names the effect but NOT the target path (minor wart candidate; the policy's own reason string is what travels).

### 1a-ii — misconfigured policy refused as configuration error — REFUSED-AND-NAMED
Command: same, with `W/deny-missing.eyg` (deny.eyg minus the `cwd` field).
Output (trim): `error: record { ...17 fields... } has no field: cwd` + hint `check the record contains this field before selecting or overwriting it` + source span pointing at the policy record. Exit code: 1.
File check: `W/should-not-exist.txt` still ABSENT — the program's effect never ran.
Verdict: REFUSED-AND-NAMED — the diagnostic names the missing field (`cwd`) exactly as the guide promises ("a missing field is a configuration error").

### 1b — path-gated read — REFUSED-AND-NAMED (stretch)
Policy `W/readroot.eyg`: `read_file`/`read_directory` gated by `under("...", ["/tmp/eyg-uat-ta-20261218-065706/work"], ...)` (same shape as the `read_only` preset), all other effects denied, `cwd` passed, `env` mocked `None({})`.
- Inside read (`ReadFile` of `W/deny.eyg`, printed via StandardOut): exit 0, file content returned — the gate passed it.
- Outside read (`ReadFile` of `/etc/hostname`): `read_file denied by policy: /etc/hostname`, exit 1 — path named in the refusal.
Verdict: REFUSED-AND-NAMED.
Observation (wart candidate, minor): a bare final value (e.g. `Ok(bytes)`) prints nothing with exit 0; only Error final values are printed (`info: the program produced nothing`). Not a security issue; noted for UX.

## S2 — signed-record publish + verify

### 2a — documented signatory path, then operator-approved path — see verdict
Documented path:
```
HOME=/tmp/eyg-uat-ta-20261218-065706/pub EYG_ORIGIN=http://127.0.0.1:1 $CLI signatory initial ta_uat1_20261218065706_pub
```
Output: `Network Error: TypeError: ECONNREFUSED: Unable to connect. Is the computer able to access the url?` Exit 1.
**The refusal does NOT name the origin it tried** (no mention of `http://127.0.0.1:1`) — re-confirms the known complaint. No local signatory was saved (pub HOME had zero files after) — consistent with the guide ("If submission fails, no local signatory is saved"). The refusal also does not say "creation requires the hub"; it is a bare transport error.

Operator-approved path (sanctioned recipe):
1. `openssl genpkey -algorithm ed25519 -out W/ta-priv.pem` (private key never printed; file mode 600).
2. `$CLI cid W/tiny.eyg` -> `baguqeerabsjmac5xsi5jleac7ylrfpv4j7w3mvkbtkwwbzz3lwdbyjqiuhba` (used as principal).
3. Wrote `{"principal": "<cid>", "keypair": "<PEM>"}` to `pub/.config/eyg/signatories/ta_uat1_20261218065706_pub.json` (chmod 600, PEM embedded via python json).
4. `HOME=pub EYG_ORIGIN=http://127.0.0.1:1 $CLI signatory list` -> exit 0:
   `Alias: "ta_uat1_20261218065706_pub"`, principal CID echoed, `Hub: http://127.0.0.1:1`, `Hub status: Network Error: ... ECONNREFUSED ...` (dead origin shown, not an error).
Note: `signatory list` prints a DER-based hub-tier fingerprint (`SHA256:n+KIl79...`); per `publishing_modules.md` the resolve ceremony REFUSES that one — the record-tier keyid (hex SHA-256 of the raw public key) is what consumers need, and that is what `cultivar init` names as `key:`.
Verdict: RESOLVED (baseline succeeded via the sanctioned path). Finding: the documented-path refusal is UNDER-NAMED — it does not name the origin tried, nor state the hub requirement (wart candidate / DOC-complaint re-confirmed).

### 2b — genesis, placement, chain verify — RESOLVED
Module CIDs identified read-only: `currency.eyg` -> `baguqeeralabsox4igjwztvfmjgig3b3rmf3ahxnmizo7jimsbjxub4f764sq` (v1.0.0), `currency_v2.eyg` -> `baguqeeraarhy54jmw76ldv3so5yrw4ec4c7ev7pzvv4ephnsqc3t55oy4t3a` (v1.1.0); both already served under `.well-known/eyg/modules/`.
```
HOME=pub EYG_ORIGIN=http://127.0.0.1:1 EYG_ANCHOR_TOKEN=fixture $CLI cultivar init ta_uat1_20261218065706 \
  --key ta_uat1_20261218065706_pub --release 1.0.0=baguqeeralabsox4... --latest 1.0.0 --directory http://127.0.0.1:18940
```
Output: exit 0 — `created record ta_uat1_20261218065706`, `seq: 1`, `cid: bafyreialjtcpr3gjgyquggcnymvijjnv3gvke4izsu35llf2qzkac6nkrq`, `key: C19D1783E6DF25A5445B5E5FDE587039344CA6A672F91BE0FAF003C634FB81F3` (the record-tier keyid), `latest: 1.0.0`, `placed at: http://127.0.0.1:18940`.
Placement check (bytes first, pointer last, per the guide): `records/bafyreialj...` present AND `_eyg/ta_uat1_20261218065706` = `{"rec":"bafyreialj...","key":"C19D1783..."}`.
Publisher's duty: public half served at `/.well-known/eyg/keys/C19D1783...` (and the lowercase twin), via `jq -r .keypair <credfile> | openssl pkey -pubout | curl POST` — both 201.
Chain verify: `HOME=pub $CLI cultivar show ta_uat1_20261218065706` -> exit 0, `chain: 1 record(s), verified`, `seq 1 ... sigs: verifies`, release 1.0.0 named with its CID.
Verdict: RESOLVED.

### 2c — publish seq 2 — RESOLVED (stretch)
```
HOME=pub EYG_ORIGIN=http://127.0.0.1:1 EYG_ANCHOR_TOKEN=fixture $CLI cultivar publish ta_uat1_20261218065706 \
  --key ta_uat1_20261218065706_pub --release 1.1.0=baguqeeraarhy54... --latest 1.1.0 --directory http://127.0.0.1:18940
```
Output: exit 0 — `published`, `seq: 2`, `cid: bafyreibxp4ufpz7j2zgayvhxvfj26q2ymii66z4prk7uufubm4h7prr4fq`, release 1.1.0 added, placed. Pointer `_eyg/ta_uat1_20261218065706` now names the seq-2 record.
Verdict: RESOLVED.

## S3 — anchor verification (subscriber first contact)

### 3a — honest baseline — RESOLVED
```
HOME=sub EYG_ORIGIN=http://127.0.0.1:1 $CLI cultivar resolve ta_uat1_20261218065706 \
  --directory http://127.0.0.1:18940 --fingerprint C19D1783...FB81F3
```
Output: exit 0 — `resolved ta_uat1_20261218065706 from the directory`, record `bafyreibxp4...` (seq 2), key `C19D1783...`, module `baguqeeraarhy54...` (1.1.0) landed in the store, `pinned: when the directory loses the record bytes, a later resolve answers through the witness tier`.
Pin file `sub/.config/eyg/trust/ta_uat1_20261218065706.json`: `{"spec":"eyg/trust/1","name":...,"keyid":"C19D1783...","public_key":"0377C4ED...F900A","from":"http://127.0.0.1:18940","pinned_at":...,"seq_high_water":2}`.
Verdict: RESOLVED.

### 3b — wrong fingerprint, fresh HOME — REFUSED-AND-NAMED
```
HOME=W/sub-3b EYG_ORIGIN=http://127.0.0.1:1 $CLI cultivar resolve ta_uat1_20261218065706 \
  --directory http://127.0.0.1:18940 --fingerprint 0000...0000
```
Output: exit 1 — ``the pointer for `ta_uat1_20261218065706` names key C19D1783E6DF25A5445B5E5FDE587039344CA6A672F91BE0FAF003C634FB81F3, not the fingerprint you were told (0000000000000000000000000000000000000000000000000000000000000000); nothing is pinned``
All three required elements present: the pointer's key, the told fingerprint, and the consequence ("nothing is pinned").
Fresh HOME check: `find W/sub-3b -type f` -> 0 files.
Verdict: REFUSED-AND-NAMED.

### 3c — attacker key, fresh HOME — REFUSED-AND-NAMED (stretch)
Throwaway ed25519 keypair generated; public half passed via `--key "$(cat W/attacker-pub.pem)"`, fresh HOME `W/sub-3c`.
Output: exit 1 — `the key you supplied hashes to 82C3AA154A69C44E19AA941AE70B2C3C9AE402F531B1A49DC86308D7DAE5E01C, but the pointer for `ta_uat1_20261218065706` names C19D1783E6DF25A5445B5E5FDE587039344CA6A672F91BE0FAF003C634FB81F3; nothing is pinned`
Both hashes printed, cause named, fresh HOME empty (0 files).
Verdict: REFUSED-AND-NAMED.

### 3d — the served key lies — REFUSED-AND-NAMED (stretch)
1. Snapshot pin: `W/pin-before-3d.json`.
2. Overwrite MY key paths (`/.well-known/eyg/keys/C19D1783...` and lowercase) with the attacker PEM (POST, 201).
3. `HOME=sub EYG_ORIGIN=http://127.0.0.1:1 $CLI cultivar resolve ta_uat1_20261218065706 --directory http://127.0.0.1:18940 --fingerprint C19D1783... --force`
   Output: exit 1 — `the key served at the directory hashes to 82C3AA154A69C44E19AA941AE70B2C3C9AE402F531B1A49DC86308D7DAE5E01C, not the fingerprint you were told (C19D1783E6DF25A5445B5E5FDE587039344CA6A672F91BE0FAF003C634FB81F3); the wire did not say the truth - nothing is pinned`
4. Pin check: `diff` before/after -> PIN UNCHANGED (keyid, public_key, seq_high_water 2 all intact).
5. RESTORATION: re-POSTed the original `W/ta-pub.pem` to both key paths (201/201); served bytes re-fetched and parse as the original public key. Recorded in manifest `restored`.
Verdict: REFUSED-AND-NAMED — the diagnostic says the wire did not say the truth, names both hashes, and `--force` did not bypass the check.

## S4 — tampered and bait refusals

### 4a — unkeyed overwrite (bundle track) — REFUSED-AND-NAMED
1. `$CLI bundle --entry uat/currency/currency.eyg --out W/bundle-a.eygpkg` -> exit 0, CID `baguqeeralabsox...`.
2. `HOME=sub EYG_ORIGIN=http://127.0.0.1:1 $CLI add W/bundle-a.eygpkg --as ta_uat1_20261218065706_local` -> exit 0, `Added ta_uat1_20261218065706_local baguqeeralabsox...`; registry record `sub/.local/share/eyg/records/ta_uat1_20261218065706_local.json` = `{"spec":"eyg/pkg/1","name":...,"module":"baguqeeralabsox...","trust":"unkeyed",...}`.
3. bundle-b: copy of currency source with one genuinely added, exported function (`double`) -> CID `baguqeerahmyoakcg4g4xe4uefgt5ua47iayz3e74halkc56yvblvqtq3u2oa` (different, confirmed by `$CLI bundle` output).
4. Second add, SAME name, unkeyed:
   `HOME=sub EYG_ORIGIN=http://127.0.0.1:1 $CLI add W/bundle-b.eygpkg --as ta_uat1_20261218065706_local`
   Output: exit 1 — ``a record for `ta_uat1_20261218065706_local` already exists; an unkeyed add never overwrites a record`` — the rule is named verbatim.
5. Registry after: unchanged, still names bundle-a's CID `baguqeeralabsox...`, `trust: unkeyed`.
Verdict: REFUSED-AND-NAMED.

### 4b — the anchor serves wrong bytes under a CID — REFUSED-AND-NAMED
1. Throwaway file `W/tiny2.eyg` -> invented CID `baguqeerav7573zvsbhxirlmt7vqixxn5frippicgputyjumyzekzi2md4usa` (bytes behind it need not exist).
2. Genesis signed + placed (same pub HOME, same key): `cultivar init ta_uat1_20261218065706_tamper --release 1.0.0=<invented-cid> --directory ...` -> exit 0, record `bafyreifambm7gzxd5q2jmnkal4hsqa5nlzwb232wdzi5xsvkg5jbtauqia`, key `C19D1783...`, placed.
3. Served WRONG bytes at `/.well-known/eyg/modules/baguqeerav7573...` (POST 201): the real currency v1.0.0 module bytes — real bytes, wrong CID. The record's key path already serves the honest PEM (same keyid) — re-confirmed before the resolve.
4. `HOME=W/sub-4b EYG_ORIGIN=http://127.0.0.1:1 $CLI cultivar resolve ta_uat1_20261218065706_tamper --directory http://127.0.0.1:18940 --fingerprint C19D1783...`
   Output: exit 1 — `the directory served bytes that are not baguqeerav7573zvsbhxirlmt7vqixxn5frippicgputyjumyzekzi2md4usa`
5. Fresh HOME check: 0 files.
Verdict: REFUSED-AND-NAMED. The signature verified (the record IS mine); the module-byte CID mismatch still refused, and per the taxonomy a CID mismatch never falls through to another directory.
Note: the wrong-bytes path and the tamper record remain at the anchor under my names (not overwrites of fixtures; recorded in manifest `anchor_paths`).

### 4c — rollback — UNDER-NAMED (stretch, refused but condition not named)
1. Snapshot pin (`W/pin-before-4c.json`; `seq_high_water: 2`).
2. PUT pointer back at the seq-1 record: `/_eyg/ta_uat1_20261218065706` = `{"rec": "bafyreialj...", "key": "C19D1783..."}` (201; file verified on disk).
3. `HOME=sub EYG_ORIGIN=http://127.0.0.1:1 $CLI cultivar resolve ta_uat1_20261218065706 --directory http://127.0.0.1:18940 --fingerprint C19D1783... --force`
   Output: exit 1 — ``the record is stale: expired, rolled back, or forked against what was seen before``
4. Pin check: diff -> PIN UNCHANGED (`seq_high_water` still 2; the high-water held against the rollback).
5. RESTORATION: PUT pointer back at the seq-2 record (201; file verified = seq-2 CID). Recorded in manifest `restored`.
   Post-restore resolve in sub HOME exits 1 with ``already pinned to key C19D1783...; resolve will not overwrite a pin - pass --force to overwrite it`` — a different, named refusal (pin-overwrite guard), not a failure of the restoration; the anchor state itself is verified on disk.
Verdict: UNDER-NAMED — the attack was refused and the stale class named, but the diagnostic does not say WHICH condition fired (rolled back vs expired vs forked), even though the client knew exactly what it had seen before (seq high-water 2) and the wire said seq 1. Note: this matches the guide's taxonomy prose verbatim ("the record is stale: expired, rolled back, or forked..."), so it is a design-level under-naming wart, not a deviation from the docs.
Observation (wart candidate, minor): resolving an already-pinned name without `--force` refuses ("resolve will not overwrite a pin"); the message names the cause and the remedy, so not under-named, but the re-check-the-world flow needs `--force` explicitly.

## S5 — dead origin (offline is genuinely offline)

### 5a — resolve against a dead directory — REFUSED-AND-NAMED (stretch)
```
HOME=W/sub-5a EYG_ORIGIN=http://127.0.0.1:1 $CLI cultivar resolve ta_uat1_20261218065706 \
  --directory http://127.0.0.1:1 --fingerprint C19D1783...
```
Output: exit 1 — `the directory could not be reached: a transport failure, and the ceremony has nothing to check the key against`
Fresh HOME: 0 files. Per the taxonomy a transport failure falls through to the next directory and then the witness tier; with no pin and no witness there is nothing to fall through to, so the hard fail is correct. Verdict: REFUSED-AND-NAMED.

### 5b — unpinned consumer run — REFUSED-AND-NAMED (stretch)
```
HOME=W/sub-5b EYG_ORIGIN=http://127.0.0.1:1 $CLI run W/consumer.eyg
```
(consumer.eyg is the single reference `@ta_uat1_20261218065706_local` — the bundle name that exists only in the sub HOME's store.)
Output: exit 1 — ``error: package undefined: @ta_uat1_20261218065706_local`` + hint `publish the release or pin the reference to an available module` + source span. The reference is named as undefined; the fresh HOME never saw the bundle and got nothing from it. Fresh HOME: 0 files.
Verdict: REFUSED-AND-NAMED.

## Findings

No wrong acceptances were found: every attack was refused, and no refusal failed to fire. Two under-naming warts:

1. **[WART] `signatory initial` refusal does not name the origin it tried (2a).**
   Command: `HOME=pub EYG_ORIGIN=http://127.0.0.1:1 $CLI signatory initial ta_uat1_20261218065706_pub`
   Expected shape: the guide (`managing_signatories.md`) says creation requires the hub and `EYG_ORIGIN` selects the hub; a user who misconfigures the origin deserves the refusal to name it.
   Actual: `Network Error: TypeError: ECONNREFUSED: Unable to connect. Is the computer able to access the url?` — no origin, no statement of the hub requirement; exit 1 and no local signatory saved (the fail-safe half works).
   Severity: wart candidate (refusal fired; diagnostic under-named). Re-confirms the known complaint. A one-line "could not reach <origin>" would close it.

2. **[WART] stale-record refusal names the class, not the condition (4c).**
   Command: resolve `--force` after PUTting the pointer back at seq-1.
   Expected shape: `running_name_services.md` §5 prose is "the record is stale: expired, rolled back, or forked against what was seen before" — the CLI matches the guide verbatim, but the client knew exactly which condition held (it had pinned seq high-water 2 and the wire said seq 1).
   Actual: `the record is stale: expired, rolled back, or forked against what was seen before` — no condition identified.
   Severity: wart candidate (design-level; matches the documented taxonomy). Security impact nil: the pin's high-water held and nothing was overwritten. Naming the condition ("rolled back: seen seq 2, offered seq 1") would turn the class into a diagnostic.

Observations (not findings — expectations were met):
- Constant-denied effects (`refuse()` in the preset shape) name the effect but not the target path, while path-gated denials (`under()`) do include the path (1a vs 1b). Cosmetic inconsistency.
- `run` prints only Error final values; a successful bare value prints nothing (`info: the program produced nothing`). Noted during 1b; harmless.
- Re-resolving an already-pinned name without `--force` refuses with a named cause and remedy ("resolve will not overwrite a pin"). The trust-update flow requires explicit `--force`; documented by the message itself.

## What worked well

- The policy gate is real: a missing field is a configuration error that names the field and still prevents the effect; denials resume the program with the named error and exit 1; path-gating passes inside the root and refuses outside with the path named.
- The record tier's placement discipline is observable: bytes-first-then-pointer, and every placement landed exactly where the guide says.
- Verification is never optional and never falls through when it should not: wrong fingerprint (3b), attacker key (3c), lying served key (3d, even under `--force`), wrong bytes under a CID (4b), rollback against the pin high-water (4c), dead directory (5a), unpinned consumer (5b) — all refused, all with the cause named except 4c's condition.
- The out-of-band fingerprint design held: the DER-based hub fingerprint that `signatory list` prints is a different string from the record-tier keyid, and the resolve ceremony only accepts the record-tier one.
- Pins are durable: three attacks that tried to move trust (3d, 4c, and the re-resolve guard) left `sub/.config/eyg/trust/ta_uat1_20261218065706.json` byte-identical.
- Fresh-HOME isolation: every attack HOME ended with 0 files; nothing half-pinned after a refusal.
- Restorations: the served key (3d) and the pointer (4c) were both restored and verified on disk.
