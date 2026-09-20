#!/usr/bin/env bash
# run-context-bench.sh — run the continuity bench across arms and collate.
#
# Usage: ./run-context-bench.sh [runs-per-arm]   (default 3)
# Env: PI_BENCH_ARMS (space-separated, default "baseline vigilant continue prune"),
#      PI_BENCH_MODEL (default opencode-go/deepseek-v4-flash), PI_BENCH_THINKING,
#      TRIAL_TIMEOUT, PI_BENCH_BLACKHOLE_CONFIG (JSON file merged into the
#      per-trial pi-blackhole config). Run setup-context-arms.sh first.
#
# Engine A/B (2026-09-19): `PI_BENCH_ARMS="baseline pi-native blackhole"`
# isolates the compaction engine — baseline is the stack as shipped (pi-native
# + pi-smart-compact), pi-native is the same stack with pi-smart-compact
# dropped (pi's own summarizer), blackhole adds pi-blackhole as the engine.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RUNS="${1:-3}"
ARMS="${PI_BENCH_ARMS:-baseline vigilant continue prune}"
export TASK="${TASK:-continuity}"
export PI_BENCH_MODEL="${PI_BENCH_MODEL:-opencode-go/deepseek-v4-flash}"
export PI_BENCH_THINKING="${PI_BENCH_THINKING:-high}"
export TRIAL_TIMEOUT="${TRIAL_TIMEOUT:-2400}"

echo "bench: TASK=$TASK MODEL=$PI_BENCH_MODEL thinking=$PI_BENCH_THINKING runs/arm=$RUNS arms=[$ARMS]"
for arm in $ARMS; do
  for run in $(seq 1 "$RUNS"); do
    echo "-- arm=$arm run=$run --"
    PI_BENCH_ARM="$arm" "$ROOT/drivers/run-trial.sh" pi "$run" || true
  done
done

# Collate into a markdown table (same results root run-trial.sh used)
RESULTS="${AGENT_EVALS_RESULTS:-$ROOT/results}"
PI_BENCH_ARMS="$ARMS" node - "$RESULTS" "$RUNS" <<'EOF'
const [resultsDir, runs] = process.argv.slice(2);
const task = process.env.TASK || "continuity";
const arms = (process.env.PI_BENCH_ARMS || "baseline vigilant continue prune").split(/\s+/).filter(Boolean);
const fs = require("fs");
const path = require("path");
const rows = [];
for (const arm of arms) {
  for (let i = 1; i <= Number(runs); i++) {
    const dir = path.join(resultsDir, task, "pi", `run${i}-${arm}`);
    let t = {}, g = {};
    try { t = JSON.parse(fs.readFileSync(path.join(dir, "trial.json"), "utf8")); } catch {}
    try { g = JSON.parse(fs.readFileSync(path.join(dir, "gate.json"), "utf8")); } catch {}
    rows.push({ arm, run: i, pass: g.pass ?? "?", elapsed: t.elapsedSeconds ?? "?", timedOut: t.timedOut ?? "?", compactions: g.compactions ?? "?", continuations: g.continuations ?? "?", tests: g.tests ?? "?", refPos: g.refPos ?? "?" });
  }
}
console.log("\n| arm | run | pass | tests | refPos | compactions | continuations | elapsed(s) | timedOut |");
console.log("| --- | --- | --- | --- | --- | --- | --- | --- | --- |");
for (const r of rows) console.log(`| ${r.arm} | ${r.run} | ${r.pass} | ${r.tests} | ${r.refPos} | ${r.compactions} | ${r.continuations} | ${r.elapsed} | ${r.timedOut} |`);
const passByArm = {};
for (const r of rows) (passByArm[r.arm] ??= []).push(r.pass);
console.log(`\npass rate: ${arms.map((a) => `${a} ${(passByArm[a] ?? []).filter((x) => x === 1).length}/${(passByArm[a] ?? []).length}`).join("  ")}`);
EOF
