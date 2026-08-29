#!/usr/bin/env bash
# run-trial.sh — one trial for one harness + task.
# Usage: run-trial.sh <pi|opencode|dsh> <run-number>   (TASK env: ttt|cart|list)
# Creates results/<task>/<harness>/run<N>, times the headless harness run with
# a hard cap, then runs the acceptance gate. Writes trial.json + gate.json.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HARNESS="${1:?usage: run-trial.sh <pi|opencode|dsh> <run>}"
RUN="${2:?usage: run-trial.sh <pi|opencode|dsh> <run>}"
TASK="${TASK:-ttt}"
CAP="${TRIAL_TIMEOUT:-1800}"                    # seconds; hard cap per trial
RESULTS="${AGENT_EVALS_RESULTS:-$ROOT/results}" # override to /tmp to escape the observing pi session's write-time format/autofix

case "$TASK" in
ttt)
  SCAFFOLD="$ROOT/scaffold"
  PROMPT="$ROOT/prompts/task.md"
  GATE="$ROOT/drivers/gate.sh"
  ;;
cart)
  SCAFFOLD="$ROOT/tasks/cart/scaffold"
  PROMPT="$ROOT/tasks/cart/prompt.md"
  GATE="$ROOT/tasks/cart/gate.sh"
  ;;
list)
  SCAFFOLD="$ROOT/tasks/list/scaffold"
  PROMPT="$ROOT/tasks/list/prompt.md"
  GATE="$ROOT/tasks/list/gate.sh"
  ;;
continuity)
  SCAFFOLD="$ROOT/tasks/continuity/scaffold"
  PROMPT="$ROOT/tasks/continuity/prompt.md"
  GATE="$ROOT/tasks/continuity/gate.sh"
  ;;
continuity-hard)
  SCAFFOLD="$ROOT/tasks/continuity-hard/scaffold"
  PROMPT="$ROOT/tasks/continuity-hard/prompt.md"
  GATE="$ROOT/tasks/continuity-hard/gate.sh"
  ;;
*)
  echo "unknown TASK=$TASK (ttt|cart|list|continuity|continuity-hard)"
  exit 2
  ;;
esac
POOL="$ROOT/scaffold/node_modules" # shared dep pool (superset for all tasks)
TRIAL="$RESULTS/$TASK/$HARNESS/run$RUN${PI_BENCH_ARM:+-$PI_BENCH_ARM}"

echo "== trial $TASK/$HARNESS/run$RUN starting $(date -u +%FT%TZ)"
mkdir -p "$TRIAL"
rm -f "$TRIAL"/{harness.log,harness.jsonl,harness.err,gate.json,gate-browser.json,*.json}
# fresh scaffold per trial (source only; node_modules copied from the pool)
rsync -a --exclude node_modules "$SCAFFOLD/" "$TRIAL/"
if [ -d "$POOL" ]; then
  rm -rf "$TRIAL/node_modules"
  cp -R "$POOL" "$TRIAL/node_modules"
fi

if [ -f "$ROOT/.env" ]; then
  set -a
  source "$ROOT/.env"
  set +a # OPENCODE_GO_API_KEY etc.
fi

START=$(date +%s)
TRIAL_HARNESS="$HARNESS" TRIAL_RUN="$RUN" \
  "$ROOT/drivers/run-$HARNESS.sh" "$TRIAL" "$PROMPT" \
  >"$TRIAL/harness.log" 2>"$TRIAL/harness.err" &
PID=$!
TIMED_OUT=0
while kill -0 "$PID" 2>/dev/null; do
  sleep 5
  NOW=$(date +%s)
  if [ $((NOW - START)) -ge "$CAP" ]; then
    TIMED_OUT=1
    kill -9 "$PID" 2>/dev/null
    wait "$PID" 2>/dev/null
    echo "trial TIMED OUT after ${CAP}s — killed"
    break
  fi
done
wait "$PID" 2>/dev/null
EC=$?
END=$(date +%s)
ELAPSED=$((END - START))

# acceptance gate
"$GATE" "$TRIAL" >"$TRIAL/gate.log" 2>&1 || true

# copy gold node_modules back (in case agent ran npm install/removed it is fine;
# we re-copy so the NEXT trial doesn't pay reinstall) — no-op if dir exists.
mkdir -p "$POOL" 2>/dev/null || true

node - "$TRIAL" "$HARNESS" "$RUN" "$TASK" "$START" "$END" "$ELAPSED" "$EC" "$TIMED_OUT" <<'EOF'
const [trial, harness, run, task, start, end, elapsed, ec, timedOut] = process.argv.slice(2);
const fs = require("fs");
let gate = { build: null, tests: null, browser: null, pass: null };
try { gate = JSON.parse(fs.readFileSync(`${trial}/gate.json`, "utf8")); } catch {}
fs.writeFileSync(`${trial}/trial.json`, JSON.stringify({
  task, harness, run: Number(run), startedAt: Number(start), endedAt: Number(end),
  elapsedSeconds: Number(elapsed), exitCode: Number(ec), timedOut: timedOut === "1",
  note: timedOut === "1" ? "hard time cap hit; trial incomplete" : null,
  ...gate,
}, null, 2) + "\n");
EOF
echo "== trial $TASK/$HARNESS/run$RUN done: ${ELAPSED}s exit=$EC timedOut=$TIMED_OUT"
node - "$ROOT/results" <<'EOF'
const results = process.argv[2];
const fs = require("fs"), path = require("path");
for (const h of ["pi", "opencode", "dsh"]) {
  if (!fs.existsSync(`${results}/${h}`)) continue;
  const runs = fs.readdirSync(`${results}/${h}`).filter((d) => /^run\d+$/.test(d)).sort();
  console.log(`${h}: ${runs.length} trial(s)`);
}
EOF
