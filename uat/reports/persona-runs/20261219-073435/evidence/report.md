# Report — wl_map_20261219073435 (mapping run)

All three outcomes RESOLVED. O1 axis AFTER-DEAD-END, O2/O3 FIRST-TRY.
No FAILED/BLOCKED outcomes. Consumer: `/tmp/eyg-uat-map-20261219-073435/work/subscriber-project/main.eyg`
(prints `135000`); O3 programs `split.eyg` (`rent 135000:30`), `parse.eyg` (`4500`).

Keyids/CIDs: keyid `3B54A5757208B5185EFBDB387FEAD4F3DE721785562D657EDFD25C5D6B254890`,
module CID `baguqeera246p6kwbxxtgel4rb436l7cxgvqfoxnw6bbxrfsw7pdxj7gha77q`,
record CID `bafyreigssfckp4dweq2yplvqc5kesaijwxcrp2527yeyluq5j3ct34am3m`.

Findings (not outcome failures): (1) `eyg show`'s first line carries a trailing newline;
serving it byte-for-byte makes `cultivar resolve` refuse "the directory served bytes that
are not <cid>" — guide does not say to strip it. (2) `cultivar init --directory` refuses
after any prior no-directory init ("already exists locally"); manual POST/PUT placement
worked. (3) `eyg check` on the shipped fixture fails "code incomplete" (todo) though
bundle/run succeed. (4) `eyg run --offline` is not a flag (check/compile only).
