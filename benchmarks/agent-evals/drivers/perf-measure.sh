#!/usr/bin/env bash
# perf-measure.sh <task> <harness> [n] — run n fresh trials and print medians.
# Primary metric: median wall time; secondary: median billed cost (metrics.json).
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TASK="${1:-ttt}"
HARNESS="${2:-pi}"
N="${3:-5}"
R="${AGENT_EVALS_RESULTS:-/tmp/pi-perf}"
LABEL="${PERF_LABEL:-x}"
[ "${R}" = "/tmp/pi-perf" ] && R="/tmp/pi-perf-$LABEL"
rm -rf "$R"
mkdir -p "$R"
for i in $(seq 1 "$N"); do
  TASK="$TASK" AGENT_EVALS_RESULTS="$R" "$ROOT/drivers/run-trial.sh" "$HARNESS" "$i" >/dev/null 2>&1
  TASK="$TASK" AGENT_EVALS_RESULTS="$R" "$ROOT/drivers/extract-tokens.sh" "$HARNESS" "$R/$TASK/$HARNESS/run$i" >/dev/null 2>&1
done
node - "$R" "$TASK" "$HARNESS" "$N" <<'EOF'
const [r, task, h, n] = process.argv.slice(2);
const fs = require("fs");
const rows = [];
for (let i = 1; i <= n; i++) {
  try {
    const t = JSON.parse(fs.readFileSync(`${r}/${task}/${h}/run${i}/trial.json`, "utf8"));
    const m = JSON.parse(fs.readFileSync(`${r}/${task}/${h}/run${i}/metrics.json`, "utf8"));
    const ph = ((m.startupMs||0)+(m.llmMs||0)+(m.toolMs||0)+(m.otherMs||0))/1e3;
    rows.push({ pass: t.pass, time: t.elapsedSeconds, cost: m.cost, firstIn: m.firstInputTokens, steps: m.steps, calls: m.toolCalls?.total, startup: m.startupMs, llm: m.llmMs, tool: m.toolMs, gap: t.elapsedSeconds - ph, in: m.inputTokens, out: m.outputTokens, reasoning: m.reasoningTokens });
  } catch {}
}
const med = (xs) => { const v = xs.filter((x) => x !== null && x !== undefined); if (!v.length) return null; v.sort((a, b) => a - b); return v[Math.floor(v.length / 2)]; };
const fmt = (x) => (x === null || x === undefined ? "-" : (typeof x === "number" ? (Number.isInteger(x) ? x : x.toFixed(4)) : x));
console.log(`${task}/${h} n=${rows.length} PASS=${rows.filter((r) => r.pass).length} ` +
  `medTime=${med(rows.map((r) => r.time))}s medCost=$${fmt(med(rows.map((r) => r.cost)))} ` +
  `medFirstIn=${med(rows.map((r) => r.firstIn))} medSteps=${med(rows.map((r) => r.steps))} medCalls=${med(rows.map((r) => r.calls))} ` +
  `medStartup=${fmt(med(rows.map((r) => r.startup)) / 1e3)}s medLLM=${fmt(med(rows.map((r) => r.llm)) / 1e3)}s medTool=${fmt(med(rows.map((r) => r.tool)) / 1e3)}s medGap=${fmt(med(rows.map((r) => r.gap)))}s firstInRng=${Math.min(...rows.map((r)=>r.firstIn))}-${Math.max(...rows.map((r)=>r.firstIn))} ` +
  ` medIn=${med(rows.map((r) => r.in))} medOut=${med(rows.map((r) => r.out))} medReasoning=${med(rows.map((r) => r.reasoning))}`);
EOF
