#!/usr/bin/env bash
# gate.sh — objective acceptance gate for one trial directory.
# Usage: gate.sh <trialDir>
# Writes gate.json in the trial dir: {build, tests, browser, specIntact, pass}
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TRIAL="${1:?usage: gate.sh <trialDir>}"
cd "$TRIAL" || {
  echo '{"pass":false,"error":"trial dir missing"}' >gate.json
  exit 1
}

GOLD_SRC="$ROOT/scaffold/src"

# The spec must be byte-identical to the golden one (agent must not edit it).
if cmp -s src/game.test.ts "$GOLD_SRC/game.test.ts"; then SPEC_INTACT=1; else SPEC_INTACT=0; fi
# Restore the canonical spec regardless, so the gate measures the agent's game
# logic, not its ability to game the test file.
cp "$GOLD_SRC/game.test.ts" src/game.test.ts

BUILD_OK=0
TEST_OK=0
BROWSER_OK=0
npm run build >build.log 2>&1 && BUILD_OK=1
npx vitest run >vitest.log 2>&1 && TEST_OK=1
# Run the browser gate from the bench root: the pi sandbox (active during
# benchmark runs) denies child-process spawns from other cwds with ENOENT.
( cd "$ROOT" && node "$ROOT/gate/gate-browser.mjs" "$TRIAL" ) >browser.log 2>&1 && BROWSER_OK=1

BROWSER_PASS="null"
if [ -f gate-browser.json ]; then
  BROWSER_PASS="$(node -e 'const j=require(process.argv[1]);console.log(j.pass)' ./gate-browser.json 2>/dev/null || echo null)"
fi

PASS=0
[ "$BUILD_OK" = 1 ] && [ "$TEST_OK" = 1 ] && [ "$BROWSER_PASS" = true ] && PASS=1

cat >gate.json <<EOF
{
  "build": ${BUILD_OK},
  "tests": ${TEST_OK},
  "browser": ${BROWSER_PASS},
  "specIntact": ${SPEC_INTACT},
  "pass": ${PASS}
}
EOF
echo "gate: build=$BUILD_OK tests=$TEST_OK browser=$BROWSER_PASS specIntact=$SPEC_INTACT => pass=$PASS"
exit 0
