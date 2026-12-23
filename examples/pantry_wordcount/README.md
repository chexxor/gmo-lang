# pantry_wordcount

A word counter built only on the `pantry` prelude. `words.eyg` is the
core (word count and per-word frequencies), `main.eyg` is the app, and
`entry.eyg` holds the tests wired into the repository `entry.eyg`.

`main.eyg` imports pantry through the package manager:

```eyg
let pantry = @pantry
```

`@pantry` is a cultivar reference: it resolves from the local record
registry after a first-contact `eyg cultivar resolve`, never from the
hub. The pantry module was published to the repository in
`repository/` - the decentralized repository solution: a directory
serving the signed name record, the pointer, the publisher's public key
and the module block by CID. No hub is involved at any step.

## Consume it

Serve the repository and resolve pantry into a fresh profile:

```sh
cd examples/pantry_wordcount/repository
python3 -m http.server 8871 &

cd ../../packages/gleam_cli
HOME=$(mktemp -d) gleam run -- cultivar resolve pantry \
  --directory http://127.0.0.1:8871 \
  --fingerprint 733202989495C2FCD9B56ABD29AB321DC507ED4E68A6D20F4DF7DC4CC6D33CF0

HOME=<that profile> gleam run -- script ../../examples/pantry_wordcount/main.eyg
# the pantry counts the pantry: 5 words
```

The fingerprint is the SHA-256 of the publisher's ed25519 public key
(the hex file under `repository/.well-known/eyg/keys/`); the resolve
ceremony refuses anything the directory serves that does not verify
against it. A later run needs no network: the record registry and the
block store answer from disk.

## Publish a new pantry release

Rebuild the CLI from this branch, then, in a publisher profile:

```sh
gleam run -- signatory initial pantry-dev
gleam run -- bundle --entry ../../eyg_packages/pantry/index.eyg \
  --out pantry.eygpkg            # prints the module CID
gleam run -- cultivar init pantry --key pantry-dev \
  --release 1.0.0=<module CID>   # prints the record CID and the
                                  # placement instructions
```

Place the signed envelope at `repository/records/<record CID>`, the
pointer `{"rec": "<record CID>", "key": "<keyid>"}` at
`repository/_eyg/pantry`, the module block at
`repository/.well-known/eyg/modules/<module CID>`, and the public key
hex at `repository/.well-known/eyg/keys/<keyid>`. A later release uses
`eyg cultivar publish` instead of `init`.

## Tests

`eyg script examples/pantry_wordcount/entry.eyg` (also part of the
root `entry.eyg`). The tests bind the pantry with a relative import
of the same source the cultivar carries, because the stock `eyg`
binary does not ship `@pantry`; the `@pantry` binding itself is
exercised by running `main.eyg` after a resolve, as above.
