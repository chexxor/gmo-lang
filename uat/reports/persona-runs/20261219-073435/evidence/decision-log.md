# Decision log — wl_map_20261219073435

## O1 — publish, and a stranger installs it
**Verdict: RESOLVED. Axis: AFTER-DEAD-END.** First page: `guides/use/publishing_modules.md`
(help showed both `eyg publish` and `eyg cultivar init`; the guide's "The short version"
warns `eyg publish` is a legacy hub tier and a stranger needs the signed name record
from `eyg cultivar`).

Path: documented `signatory initial` tried once under dead origin — exit 1,
"the hub at http://127.0.0.1:1 could not be reached: Network Error: ECONNREFUSED" (cause
named). Used operator recipe (ed25519 key, principal CID
`baguqeeradgbxb3kyut2p2esfnbrbdurmj5nmatuxzf7ckbbjdixvcswvdrva`, credential file
`.../pub/.config/eyg/signatories/wl_map_20261219073435_pub.json`, alias `wl_map_20261219073435_pub`).
`eyg check` on the fixture failed "code incomplete" (todo, currency.eyg:13) — guide had
warned `check` is stricter than evaluation; proceeded with `cid`/`bundle`/`add`.
Module CID `baguqeera246p6kwbxxtgel4rb436l7cxgvqfoxnw6bbxrfsw7pdxj7gha77q`.
`cultivar init --key wl_map_20261219073435_pub --release 1=<cid>` (no `--directory` first)
gave record CID `bafyreigssfckp4dweq2yplvqc5kesaijwxcrp2527yeyluq5j3ct34am3m`,
keyid `3B54A5757208B5185EFBDB387FEAD4F3DE721785562D657EDFD25C5D6B254890`.

Dead ends: (1) `cultivar init --directory http://127.0.0.1:18940` then refused
"a record for wl_map_20261219073435 already exists locally; `eyg cultivar publish` extends
it". Recovered by following the no-directory output's manual placement: POST envelope to
`/records/<rec>` (201), PUT pointer to `/_eyg/wl_map_20261219073435` (201). (2) Served
module block via `head -n1` of `eyg show` (4625 bytes incl. newline): `cultivar resolve`
in fresh subscriber HOME refused "the directory served bytes that are not <cid>".
Re-posted 4624 bytes without trailing newline (201); resolve then succeeded, printing
record/key/module and "landed in the store". Also served PEM pubkey (via
`jq -r .keypair <cred> | openssl pkey -pubout`) at `/.well-known/eyg/keys/<keyid>`.
(3) `eyg cultivar procure` before resolve refused "package undefined" — resolve is first contact.

Subscriber: `subscriber-project/main.eyg` — `let {dollars_to_cents} = @wl_map_20261219073435`
then `perform StandardOut(!string_append(!int_to_string(dollars_to_cents(1350)), "\n"))`.
Under subscriber HOME, dead origin: `eyg run` printed `135000` (exit 0). `eyg lock`
wrote `subscriber-project/eyg.lock` pinning the module CID ("record":"local").
`eyg run --offline` is not a valid form (usage error); dead-origin run is the offline proof.

Doc verdicts: publishing_modules.md DOC-MISSING — "`eyg show <cid> prints exactly those
bytes as its first line`" does not say to strip the line's trailing newline before serving,
though resolve hashes byte-exactly. DOC-WRONG (implication) — init table implies
`init --directory` is the direct path; a prior no-directory init makes it refuse, and
manual placement equivalence is only in the no-directory output text.

## O2 — the trust answer
**Verdict: RESOLVED. Axis: FIRST-TRY** (first page publishing_modules.md gave the record/key
ceremony; the pin answer is in the companion tier page name_resolution.md §7, reached via
its own "Trust" heading — no wrong path taken).

Q1 — which key signed it / bytes are the published bytes: `guides/use/publishing_modules.md`
"The record tier" — the record is a "signed, hash-chained document that says *this name's
releases are these CIDs, and this token is the latest*"; keys are ids only: "The record
carries a key id - the hex SHA-256 of the ed25519 public key - never key material".
`guides/use/packages.md` "cultivar resolve" — ceremony order: fetch pointer, fetch key
from `/.well-known/eyg/keys/<keyid>` and check it hashes to the told fingerprint, verify
record signatures against the chosen key, "Fetch the latest release's module by CID and
check the served bytes against their hash". `guides/use/consuming_shared_modules.md`
"What you can verify today" — "the bytes are the program the address names | the CID is
sha2-256 of the DAG-CBOR encoding of the IR".

Q2 — what stops someone else publishing the same name with different bytes:
`guides/use/name_resolution.md` §7 "Trust: the pin is the only key" — "Trust-on-first-use
is refused outright... A name with no pin does not resolve"; "Key mismatch names the
mismatch and never falls through. A record signed by a different key refuses"; sequence
high-water refuses rollback; fork (two validly signed records, same seq) is persisted
and use refused. `publishing_modules.md` — "Directories are hints, never authorities...
a wrong or hostile directory cannot make a stranger believe a record it did not sign"
and "Releases are append-only. A token the old record carried may never change CID".
Caveat recorded: publishing_modules.md itself does not state Q2's answer; doc verdict
NOT-FOUND there (found in name_resolution.md/packages.md).

## O3 — the reference lookup
**Verdict: RESOLVED. Axis: FIRST-TRY.** First page: `guides/use/builtins_reference.md`
(Strings and Integers tables).

S1 split at first occurrence: `!string_split_once` `(String, String) -> Ok({pre: String, post: String}) | Error({})` —
"Splits on first occurrence; `Error({})` if the separator is absent." (Distinct from
`!string_split` `(String, String) -> {head: String, tail: List(String)}`.) Program
`split.eyg` matches on the Ok record, prints `pre`, space, `post`: output `rent 135000:30`.
S2 parse integer: `!int_parse` `(String) -> Ok(Integer) | Error({})` — "Returns `Error({})`
on bad input." Program `parse.eyg` matches Ok and prints `!int_to_string(value)`:
output `4500`. Both run with `eyg run` under subscriber HOME + dead origin, exit 0.
No doc verdicts: signatures and failure modes as used matched behaviour exactly.
