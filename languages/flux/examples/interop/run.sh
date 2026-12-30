#!/bin/sh
# Cross-language interop proof: flux -> packet -> EYG consumer.
#
# 1. `fluxc emit` compiles road_graph.flux to a dag-JSON packet.
# 2. The packet's CID is computed (CIDv1, dag-json codec 0x0129,
#    sha2-256 multihash, base32 multibase) and the packet is seeded
#    into a throwaway block store at $XDG_DATA_HOME/eyg/blocks/<cid>,
#    the same place `eyg` looks for content references (loam/store).
# 3. An EYG program imports the packet with `#<cid>`, type-checks
#    with `eyg check` and runs with `eyg run`; output must list the
#    >=60 roads and never the slow Bergen -> Stavanger link.
# 4. A SEQ program imports the same packet by CID and runs under
#    the JavaScript build of seq_compiler, which resolves the
#    reference from the same block store (recompute-on-read, as
#    `eyg`); output must list the same roads.
set -eu
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
export XDG_DATA_HOME="$WORK/xdg"

(cd packages/flux_compiler && gleam run -m flux_compiler/main -- emit \
  "$ROOT/examples/interop/road_graph.flux" "$WORK/road_graph.packet")

CID=$(python3 - "$WORK/road_graph.packet" <<'PY'
import hashlib, base64, sys
data = open(sys.argv[1], 'rb').read()
raw = b'\x01' + bytes([0xa9, 0x02, 0x12, 0x20]) + hashlib.sha256(data).digest()
print('b' + base64.b32encode(raw).decode().lower().rstrip('='))
PY
)
mkdir -p "$XDG_DATA_HOME/eyg/blocks"
cp "$WORK/road_graph.packet" "$XDG_DATA_HOME/eyg/blocks/$CID"
sed "s/__CID__/$CID/" examples/interop/consumer.eyg > "$WORK/consumer.eyg"

eyg check "$WORK/consumer.eyg"
OUT=$(eyg run "$WORK/consumer.eyg")
echo "$OUT"
for want in "Oslo -> Bergen" "Stavanger -> Kristiansand"; do
  case "$OUT" in *"$want"*) ;; *) echo "missing expected path: $want"; exit 1;; esac
done
case "$OUT" in *"Bergen -> Stavanger"*) echo "slow link leaked into output: $OUT"; exit 1;; esac

(cd ../seq/packages/seq_compiler && gleam build --target javascript >/dev/null)
sed "s/__CID__/$CID/" examples/interop/consumer.seq > "$WORK/consumer.seq"
node ../seq/packages/seq_compiler/bin/seq.mjs check "$WORK/consumer.seq"
SEQ_OUT=$(node ../seq/packages/seq_compiler/bin/seq.mjs run "$WORK/consumer.seq")
echo "$SEQ_OUT"
for want in '_0: "Oslo", _1: "Bergen"' '_0: "Stavanger", _1: "Kristiansand"'; do
  case "$SEQ_OUT" in *"$want"*) ;; *) echo "missing expected path in SEQ output: $want"; exit 1;; esac
done
case "$SEQ_OUT" in *'_0: "Bergen", _1: "Stavanger"'*) echo "slow link leaked into SEQ output: $SEQ_OUT"; exit 1;; esac
echo "interop ok: $CID"
