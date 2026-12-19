# Report — wl_map_20261219063827

O1 RESOLVED (AFTER-DEAD-END), O2 RESOLVED (FIRST-TRY), O3 RESOLVED (FIRST-TRY).

## O1 proof
- Publisher HOME pub, subscriber HOME sub, dead origin EYG_ORIGIN=http://127.0.0.1:1 except record ceremony via fixture anchor http://127.0.0.1:18940.
- Module CID baguqeera246p6kwbxxtgel4rb436l7cxgvqfoxnw6bbxrfsw7pdxj7gha77q; record CID bafyreia76al3um7p2lqiincgo5pw5qidb6m2z7ovsvntueorssglkwwt6a seq 1; keyid 0EF3F36B26DA4012FE972ECAFD78D4D136C069ECDB0A6B3DF0C0469164178DA0.
- Subscriber resolve exit 0; `eyg run /tmp/eyg-uat-map-20261219-063827/work/subscriber-project/main.eyg` printed `135000` (twice); `eyg lock` wrote eyg.lock.
- Dead ends: documented signatory initial refused hub-unreachable (named cause); no-directory init probe made --directory init refuse (duplicate genesis); serving source instead of IR block made resolve refuse "directory served bytes that are not <cid>"; `eyg fetch` went to hub despite local block store (DOC-MISSING in publishing_modules.md: IR-block form/extraction unstated).

## O2
Cited in decision log: publishing_modules.md, packages.md resolve ceremony, name_resolution.md §2/§7. Both questions answered; no FAILED/BLOCKED.

## O3
builtins_reference.md: `!string_split_once` and `!int_parse` as recorded in decision log. `eyg run` split.eyg -> `rent 135000:30`; parse.eyg -> `4500`.

No FAILED or BLOCKED outcomes.
