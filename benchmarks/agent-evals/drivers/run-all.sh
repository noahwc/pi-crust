#!/usr/bin/env bash
# run-all.sh — the full benchmark: RUNS trials per harness per task, then collect.
# Usage: TASKS="ttt cart list" RUNS=10 TRIAL_TIMEOUT=1800 bash run-all.sh
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export TRIAL_TIMEOUT="${TRIAL_TIMEOUT:-1800}"
export RUNS="${RUNS:-10}"
TASKS="${TASKS:-ttt cart list}"
LOG="$ROOT/run-all.log"
: >"$LOG"
for t in $TASKS; do
  export TASK="$t"
  for h in pi opencode dsh; do
    for r in $(seq 1 "$RUNS"); do
      echo "===== $t / $h / run $r =====" | tee -a "$LOG"
      "$ROOT/drivers/run-trial.sh" "$h" "$r" 2>&1 | tee -a "$LOG"
    done
  done
done
echo "===== collecting ====="
"$ROOT/drivers/collect.sh" 2>&1 | tee -a "$LOG"
echo "done. results: $ROOT/results/REPORT.md (or \$AGENT_EVALS_RESULTS/REPORT.md)"
