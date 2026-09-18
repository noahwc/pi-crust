#!/usr/bin/env bash
# gate.sh (cart) — objective acceptance gate for one trial directory.
# Usage: gate.sh <trialDir>   (writes gate.json: {build, tests, browser, specIntact, pass})
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)" # .../benchmarks/agent-evals
ME="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"         # this task's dir
TRIAL="${1:?usage: gate.sh <trialDir>}"
cd "$TRIAL" || {
  echo '{"pass":false,"error":"trial dir missing"}' >gate.json
  exit 1
}

GOLD_SRC="$ME/scaffold/src"

# Spec must be byte-identical to gold (agent must not edit it).
if cmp -s src/cart.test.ts "$GOLD_SRC/cart.test.ts" && cmp -s src/README.md "$GOLD_SRC/README.md"; then
  SPEC_INTACT=1
else
  SPEC_INTACT=0
fi
# Restore canonical spec regardless, so the gate measures the agent's logic,
# not its ability to game the test file.
cp "$GOLD_SRC/cart.test.ts" src/cart.test.ts
cp "$GOLD_SRC/README.md" src/README.md

BUILD_OK=0
TEST_OK=0
npm run build >build.log 2>&1 && BUILD_OK=1
npx vitest run >vitest.log 2>&1 && TEST_OK=1

PASS=0
[ "$BUILD_OK" = 1 ] && [ "$TEST_OK" = 1 ] && PASS=1

cat >gate.json <<EOF
{
  "build": ${BUILD_OK},
  "tests": ${TEST_OK},
  "browser": null,
  "specIntact": ${SPEC_INTACT},
  "pass": ${PASS}
}
EOF
echo "gate(cart): build=$BUILD_OK tests=$TEST_OK specIntact=$SPEC_INTACT => pass=$PASS"
exit 0
