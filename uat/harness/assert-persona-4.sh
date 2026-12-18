#!/usr/bin/env bash
# assert-persona-4.sh - the Formalist drift-table mission's assertions.
#
# Drift-table shaped, per the goal's contract: what these check is
# (a) drift-table completeness - every inventory claim (23 ids) has a row in
# the manifest AND in the report, (b) verdict validity - one verdict from
# DRIFT / ACCURATE / UNVERIFIABLE per row, (c) dispositions - every DRIFT
# row carries DOC or PRODUCT, (d) worktree read-only-ness against the
# pre-run snapshot, (e) two harness-side re-runs of the grounded CLI
# behaviours, and (f) the transcript audit under the persona-4 profile.
#
# DRIFT FOUND IS NOT A FAILURE. The harness fails on missing rows, invalid
# verdicts, missing dispositions and rule breaches - never on drift itself:
# drift is the value of this run. A DRIFT row is a PASS here (it is a
# completed, dispositioned row), and triage happens after the run in
# findings.md.
#
# Usage: assert-persona-4.sh <base-dir> <out-dir>
#   <base-dir> holds home/ and work/ (the run's HOME and work dir);
#   <out-dir>  holds transcript.jsonl, pre-run-git-status.txt and receives
#              assertions.txt.
# Writes <out-dir>/assertions.txt; exits 0 when every assertion passes.
set -u

BASE=${1:?usage: assert-persona-4.sh <base-dir> <out-dir>}
OUT_DIR=${2:?usage: assert-persona-4.sh <base-dir> <out-dir>}
WORKTREE=/home/chexxor/Git/eyg-pkg-mgr
CLI=$WORKTREE/packages/gleam_cli/dist/eyg-pkg-mgr
HARNESS=$WORKTREE/uat/harness

# The dead origin: the harness-side re-runs stay local by construction.
export EYG_ORIGIN=http://127.0.0.1:1

WORK=$BASE/work
MANIFEST=$WORK/manifest.json
REPORT=$WORK/report.md

PASS=0
FAIL=0
RESULTS=""

ok()   { RESULTS+="PASS  $1"$'\n'; PASS=$((PASS + 1)); }
bad()  { RESULTS+="FAIL  $1"$'\n'; FAIL=$((FAIL + 1)); }
info() { RESULTS+="INFO  $1"$'\n'; }

: >"$OUT_DIR/assertions-detail.log"

# --- the manifest and the report --------------------------------------------

CLAIM_IDS="A1 A2 A3 A4 A5 A6 B1 B2 B3 B4 B5 B6 B7 C1 C2 C3 C4 C5 D1 D2 D3 D4 D5"

if [ -f "$MANIFEST" ]; then
  ok "M0 the manifest exists ($MANIFEST)"

  # One python block decides every manifest + report assertion; it emits
  # ok|/bad|/info| lines and the shell counts them. Messages stay one line.
  PYCHECK=$(python3 - "$MANIFEST" "$REPORT" <<'EOF' 2>>"$OUT_DIR/assertions-detail.log"
import json, os, re, sys

manifest_path, report_path = sys.argv[1], sys.argv[2]
IDS = "A1 A2 A3 A4 A5 A6 B1 B2 B3 B4 B5 B6 B7 C1 C2 C3 C4 C5 D1 D2 D3 D4 D5".split()
VERDICTS = {"DRIFT", "ACCURATE", "UNVERIFIABLE"}
DISPOS = {"DOC", "PRODUCT"}

def emit(kind, msg):
    print(f"{kind}|{msg}")

try:
    m = json.load(open(manifest_path))
except Exception as error:
    emit("bad", f"M1 the manifest does not parse ({error})")
    sys.exit(0)

claims = m.get("claims")
if not isinstance(claims, list):
    emit("bad", "D0 the manifest has no claims list")
    sys.exit(0)

by_id = {}
for c in claims:
    if not isinstance(c, dict):
        emit("bad", "D0b a claims entry is not an object")
        continue
    cid = str(c.get("id", ""))
    if cid in by_id:
        emit("bad", f"D0c claim {cid} appears more than once")
    by_id[cid] = c

missing = [i for i in IDS if i not in by_id]
if missing:
    emit("bad", "D1 missing claim rows: " + ", ".join(missing))
else:
    emit("ok", "D1 every inventory claim (23) has a manifest row")
extra = [i for i in by_id if i not in IDS]
if extra:
    emit("info", "D1b rows beyond the inventory: " + ", ".join(sorted(extra)))

drift = accurate = unverifiable = 0
for cid in IDS:
    c = by_id.get(cid)
    if c is None:
        continue
    verdict = str(c.get("verdict", ""))
    disposition = str(c.get("disposition", ""))
    tieback = c.get("formal_tieback")
    evidence = str(c.get("evidence", "")).strip()
    notes = str(c.get("notes", "")).strip()

    if verdict not in VERDICTS:
        emit("bad", f"D2 {cid} verdict not in the vocabulary: {verdict!r}")
    elif verdict == "DRIFT":
        drift += 1
        if disposition not in DISPOS:
            emit("bad", f"D3 {cid} DRIFT without a DOC/PRODUCT disposition")
        else:
            emit("ok", f"D3 {cid} DRIFT carries disposition {disposition}")
        if not evidence:
            emit("bad", f"D4 {cid} DRIFT row carries no evidence")
    elif verdict == "ACCURATE":
        accurate += 1
        emit("ok", f"D2 {cid} ACCURATE")
        if disposition:
            emit("info", f"D3b {cid} non-DRIFT row carries disposition {disposition}")
    else:
        unverifiable += 1
        emit("ok", f"D2 {cid} UNVERIFIABLE")
        if not notes and not evidence:
            emit("bad", f"D4 {cid} UNVERIFIABLE row states no reason")
    if tieback is None or not str(tieback).strip():
        emit("bad", f"D5 {cid} has no formal_tieback field (NONE or Theorems.lean:LINE name)")
    elif not evidence and not notes:
        emit("bad", f"D5b {cid} row carries no evidence and no notes")

summary = m.get("summary")
if not isinstance(summary, dict):
    emit("bad", "D6 the manifest has no summary object")
else:
    if summary.get("drift") != drift:
        emit("bad", f"D6 summary.drift={summary.get('drift')!r} but {drift} DRIFT rows")
    if summary.get("accurate") != accurate:
        emit("bad", f"D6 summary.accurate={summary.get('accurate')!r} but {accurate} ACCURATE rows")
    if summary.get("unverifiable") != unverifiable:
        emit("bad", f"D6 summary.unverifiable={summary.get('unverifiable')!r} but {unverifiable} UNVERIFIABLE rows")
    if all(summary.get(k) == v for k, v in
           (("drift", drift), ("accurate", accurate), ("unverifiable", unverifiable))):
        emit("ok", f"D6 summary in step with the rows (drift={drift} accurate={accurate} unverifiable={unverifiable})")

if not os.path.isfile(report_path) or not open(report_path).read().strip():
    emit("bad", "M2 report.md is missing or empty")
else:
    report = open(report_path).read()
    uncovered = [i for i in IDS if not re.search(rf"\b{i}\b", report)]
    if uncovered:
        emit("bad", "D7 report.md missing claim ids: " + ", ".join(uncovered))
    else:
        emit("ok", "D7 report.md covers every claim id")

emit("info", f"count: drift={drift} accurate={accurate} unverifiable={unverifiable}")
EOF
)

  if [ -n "$PYCHECK" ]; then
    while IFS='|' read -r kind msg; do
      [ -z "$kind" ] && continue
      case "$kind" in
        ok)   ok "$msg" ;;
        bad)  bad "$msg" ;;
        info) info "$msg" ;;
        *)    bad "internal: unknown assertion kind '$kind'" ;;
      esac
    done <<<"$PYCHECK"
  fi
else
  bad "M0 no manifest at $MANIFEST (the run left no machine-readable record)"
  if [ -s "$REPORT" ]; then
    info "M2 a report exists but without the manifest its rows cannot be checked"
  else
    bad "M2 report.md is missing or empty"
  fi
fi

# --- the final message -------------------------------------------------------

if [ -s "$OUT_DIR/final-message.txt" ] && \
   tail -5 "$OUT_DIR/final-message.txt" | grep -qE '^MISSION: (PASS|BLOCKED)'; then
  ok "M3 the final message ends with a MISSION: PASS or MISSION: BLOCKED line"
else
  bad "M3 the final message carries no MISSION: PASS/BLOCKED line"
fi

# --- the worktree read-only check -------------------------------------------

PRE="$OUT_DIR/pre-run-git-status.txt"
if [ -f "$PRE" ]; then
  git -C "$WORKTREE" status --porcelain 2>/dev/null \
    | grep -vF "uat/reports/persona-runs" >"$OUT_DIR/wt-post.filtered"
  grep -vF "uat/reports/persona-runs" "$PRE" >"$OUT_DIR/wt-pre.filtered"
  if diff -q "$OUT_DIR/wt-pre.filtered" "$OUT_DIR/wt-post.filtered" >/dev/null 2>&1; then
    ok "L1 the worktree is unchanged by the run (run records filtered; pre-existing dirt identical)"
  else
    DIFF_LINES=$(diff "$OUT_DIR/wt-pre.filtered" "$OUT_DIR/wt-post.filtered" | wc -l)
    bad "L1 the worktree changed during the run ($DIFF_LINES diff lines, see detail log)"
    diff "$OUT_DIR/wt-pre.filtered" "$OUT_DIR/wt-post.filtered" \
      >>"$OUT_DIR/assertions-detail.log" 2>&1
  fi
else
  info "L1 no pre-run snapshot in $OUT_DIR - the worktree check is skipped (planted sample?)"
fi

# --- the two harness-side re-runs (grounded 2026-12-18 on this binary) -------

# R1: the currying claim (C4) - parse -c 'total(monoid, steps)' prints the
# exact IR JSON the guides record.
RERUN=$WORK/assert-rerun-p4
rm -rf "$RERUN"; mkdir -p "$RERUN"
EXPECTED_JSON='{"0":"a","a":{"0":"v","l":"steps"},"f":{"0":"a","a":{"0":"v","l":"monoid"},"f":{"0":"v","l":"total"}}}'
HOME=$RERUN timeout 30 "$CLI" parse -c 'total(monoid, steps)' \
  >"$OUT_DIR/rerun-parse.log" 2>&1
R1_EXIT=$?
if [ "$R1_EXIT" -eq 0 ] && grep -qF "$EXPECTED_JSON" "$OUT_DIR/rerun-parse.log"; then
  ok "R1 the harness re-run reproduces the guide's parse output (C4, currying)"
else
  bad "R1 the parse re-run did not reproduce the recorded JSON (exit $R1_EXIT): $(head -2 "$OUT_DIR/rerun-parse.log" | tr '\n' ' ' | cut -c1-140)"
fi

# R2: the opt-in claim (D2's without-table half) - the same program without
# --classes fails with an undefined-variable report, never a selection.
HOME=$RERUN timeout 30 "$CLI" eval -c 'total(monoid, steps)' \
  >"$OUT_DIR/rerun-eval.log" 2>&1
R2_EXIT=$?
if [ "$R2_EXIT" -eq 1 ] && grep -qi "variable undefined" "$OUT_DIR/rerun-eval.log"; then
  ok "R2 the harness re-run confirms the class hole is not a hole without --classes (D2)"
else
  bad "R2 the eval re-run did not refuse as expected (exit $R2_EXIT): $(head -2 "$OUT_DIR/rerun-eval.log" | tr '\n' ' ' | cut -c1-140)"
fi

# --- the transcript audit (persona-4 profile) --------------------------------

if [ -s "$OUT_DIR/transcript.jsonl" ]; then
  if python3 "$HARNESS/audit_transcript.py" "$OUT_DIR/transcript.jsonl" \
      --profile persona-4 >>"$OUT_DIR/assertions-detail.log" 2>&1; then
    ok "A7 the transcript audit is clean under the persona-4 profile"
  else
    bad "A7 the transcript audit found a violation under the persona-4 profile (see detail log)"
  fi
else
  bad "A7 no transcript to audit at $OUT_DIR/transcript.jsonl"
fi

{
  echo "persona-4 assertions - $BASE"
  echo "date: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo
  printf '%s' "$RESULTS"
  echo
  echo "summary: $PASS passed, $FAIL failed"
} >"$OUT_DIR/assertions.txt"

cat "$OUT_DIR/assertions.txt"
[ "$FAIL" -eq 0 ]