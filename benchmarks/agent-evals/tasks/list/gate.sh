#!/usr/bin/env bash
# gate.sh (list) — objective acceptance gate for one trial directory.
# Usage: gate.sh <trialDir>   (writes gate.json: {build, tests, browser, specIntact, pass})
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ME="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TRIAL="${1:?usage: gate.sh <trialDir>}"
cd "$TRIAL" || {
  echo '{"pass":false,"error":"trial dir missing"}' >gate.json
  exit 1
}

GOLD_SRC="$ME/scaffold/src"

# Spec must be byte-identical to gold (agent must not edit it).
if cmp -s src/list.test.ts "$GOLD_SRC/list.test.ts" && cmp -s src/README.md "$GOLD_SRC/README.md"; then
  SPEC_INTACT=1
else
  SPEC_INTACT=0
fi
cp "$GOLD_SRC/list.test.ts" src/list.test.ts
cp "$GOLD_SRC/README.md" src/README.md

BUILD_OK=0
TEST_OK=0
BROWSER_OK=0
npm run build >build.log 2>&1 && BUILD_OK=1
npx vitest run >vitest.log 2>&1 && TEST_OK=1
node "/Users/noahclarke/code/pi-crust/benchmarks/agent-evals/gate/list-browser.mjs" "$TRIAL" >browser.log 2>&1 && BROWSER_OK=1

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
echo "gate(list): build=$BUILD_OK tests=$TEST_OK browser=$BROWSER_PASS specIntact=$SPEC_INTACT => pass=$PASS"
exit 0
