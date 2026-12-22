#!/bin/sh
# Mutation proof for the new Lean theorems: one planted fault per property
# (progress, preservation, semantics preservation). Each mutation is applied
# to a scratch copy of Theorems.lean and the copy must fail to elaborate;
# a mutation the file survives is a theorem that does not pin the rule it
# claims to pin.
#
#   sh formal/lean/check_mutations.sh
#
# Nothing tracked is modified. The unmutated file is checked first, so a
# baseline failure is reported as a baseline failure, not as three passes.

set -u

here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
export ELAN_HOME=${ELAN_HOME:-$HOME/.local/share/elan}
lean_bin=$ELAN_HOME/bin/lean
[ -x "$lean_bin" ] || { echo "FAIL $lean_bin is not an executable"; exit 1; }

fail() { echo "FAIL $1"; exit 1; }
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT INT TERM

cp "$here/Theorems.lean" "$scratch/Theorems.lean" || fail "cannot copy Theorems.lean"

if ! (cd "$scratch" && "$lean_bin" Theorems.lean > /dev/null 2>&1); then
  fail "baseline: unmutated Theorems.lean does not elaborate"
fi
echo "baseline: unmutated Theorems.lean elaborates"

# Each entry: property | theorem it must break | unique text to replace | replacement
# The replacement text must occur exactly once in Theorems.lean.
mutate() { # property theorem from to
  cp "$here/Theorems.lean" "$scratch/Theorems.lean"
  python3 - "$scratch/Theorems.lean" "$3" "$4" <<'PY' || fail "mutation setup failed for $2"
import pathlib, sys
p = pathlib.Path(sys.argv[1]); s = p.read_text()
frm, to = sys.argv[2], sys.argv[3]
assert s.count(frm) == 1, f"mutation text occurs {s.count(frm)} times, expected 1: {frm[:60]}"
p.write_text(s.replace(frm, to))
PY
  if (cd "$scratch" && "$lean_bin" Theorems.lean > "$scratch/out" 2>&1); then
    echo "MUTANT SURVIVED [$1] $2: the file elaborates with the mutation applied"
    exit 1
  fi
  echo "caught [$1] $2"
}

# Progress: a lambda must infer with outcome none; report a missing
# variable instead and doInfer_lambda_outcome_none / doInfer_progress fail.
mutate progress doInfer_lambda_outcome_none \
  '{ ty := Ty.arrow p.1 e.1 b.ty, store := b.store, eff := eff, outcome := none }' \
  '{ ty := Ty.arrow p.1 e.1 b.ty, store := b.store, eff := eff, outcome := some (Reason.missingVariableName x) }'

# Preservation: a lambda infers to an arrow whose result is the body's type.
# Return the parameter type as the result and doInfer_lambda_arrow fails.
mutate preservation doInfer_lambda_arrow \
  '{ ty := Ty.arrow p.1 e.1 b.ty, store := b.store, eff := eff, outcome := none }' \
  '{ ty := Ty.arrow p.1 e.1 p.1, store := b.store, eff := eff, outcome := none }'

# Semantics preservation (trace): `let` appends the value's trace before the
# body's. Swap the order and evalF_let_trace fails, so the trace equality
# semantics_preservation_published relies on is pinned, not vacuous.
mutate semantics-preservation evalF_let_trace \
  'match evalF k body ((x, v) :: env) with
      | some (w, t2) => some (w, t1 ++ t2)' \
  'match evalF k body ((x, v) :: env) with
      | some (w, t2) => some (w, t2 ++ t1)'

echo "OK mutations: 3 mutants caught (progress, preservation, semantics preservation), baseline clean"
