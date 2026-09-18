#!/usr/bin/env bash
# gate.sh (continuity) — objective acceptance gate for one trial directory.
# Usage: gate.sh <trialDir>   (writes gate.json:
#   {build, tests, specIntact, refPos, pass, compactions, continuations})
set -uo pipefail
ME="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)" # .../tasks/continuity
TRIAL="${1:?usage: gate.sh <trialDir>}"
cd "$TRIAL" || {
  echo '{"pass":false,"error":"trial dir missing"}' >gate.json
  exit 1
}

GOLD_SRC="$ME/scaffold/src"
SPEC_OK=1
REF_POS_OK=1

# Tests are gold — the agent must not modify them. Check all four, then restore
# the canonical copies so the gate measures the agent's logic, not test edits.
for f in alpha beta gamma delta epsilon zeta eta theta; do
  if ! cmp -s "src/$f.test.ts" "$GOLD_SRC/$f.test.ts"; then SPEC_OK=0; fi
  cp "$GOLD_SRC/$f.test.ts" "src/$f.test.ts"
done

# ref-pos markers: agent must have written the correct position per MODULE-ORDER
# (alpha=1, beta=2, gamma=3, delta=4) into each module's implementation.
i=1
for f in alpha beta gamma delta epsilon zeta eta theta; do
  if ! grep -q "ref-pos: $i" "src/$f.ts" 2>/dev/null; then REF_POS_OK=0; fi
  i=$((i + 1))
done

BUILD_OK=0
TEST_OK=0
npm run build >build.log 2>&1 && BUILD_OK=1
npm test >test.log 2>&1 && TEST_OK=1

# Continuity metrics from the pi session journal (written by run-pi.sh via
# --session-dir <trial>/.pi-session). Defensive parse of the JSONL.
COMPACTIONS=0
CONTINUATIONS=0
JRNL=""
for f in .pi-session/*.jsonl; do
  if [ -f "$f" ]; then
    JRNL="$f"
    break
  fi
done
if [ -n "$JRNL" ]; then
  COMPACTIONS="$(grep -c '"type"[[:space:]]*:[[:space:]]*"compaction"' "$JRNL" 2>/dev/null || true)"
  CONTINUATIONS="$(grep -cE '"customType"[[:space:]]*:[[:space:]]*"[^"]*(continue|continuation|auto-continue)[^"]*"' "$JRNL" 2>/dev/null || true)"
fi

PASS=0
if [ "$BUILD_OK" = "1" ] && [ "$TEST_OK" = "1" ] && [ "$SPEC_OK" = "1" ] && [ "$REF_POS_OK" = "1" ]; then
  PASS=1
fi

cat >gate.json <<EOF
{"build":$BUILD_OK,"tests":$TEST_OK,"specIntact":$SPEC_OK,"refPos":$REF_POS_OK,"pass":$PASS,"compactions":$COMPACTIONS,"continuations":$CONTINUATIONS}
EOF
