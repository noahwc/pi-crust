#!/usr/bin/env bash
# llama-perf-ab.sh — A/B the llama.cpp gateway tuning on the box.
# Compares {reserveTokens, llama maxTokens} variants on TASK=continuity,
# baseline arm only, PI_BENCH_MODEL=llama.cpp/kat-coder, thinking off.
# settings.json + models.json are backed up and restored per trial.
#
# Usage: ./drivers/llama-perf-ab.sh [n]        (default 2 runs per variant)
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRT="$HOME/.pi/agent/settings.json"
MDS="$HOME/.pi/agent/models.json"
RUNS="${1:-2}"

export PI_BENCH_MODEL="${PI_BENCH_MODEL:-llama.cpp/kat-coder}"
export PI_BENCH_THINKING="${PI_BENCH_THINKING:-off}"
export PI_BENCH_ARM="baseline"
export TRIAL_TIMEOUT="${TRIAL_TIMEOUT:-3000}"
export TASK="${TASK:-continuity}"

bak() { cp "$SRT" "$SRT.bak.pl" && cp "$MDS" "$MDS.bak.pl"; }
restore_() {
  [ -f "$SRT.bak.pl" ] && mv "$SRT.bak.pl" "$SRT"
  [ -f "$MDS.bak.pl" ] && mv "$MDS.bak.pl" "$MDS"
}

apply() { # apply <reserve> <maxTokens>
  node -e '
    const fs = require("fs");
    const reserve = Number(process.argv[1]);
    const p = process.env.HOME + "/.pi/agent/settings.json";
    let c = JSON.parse(fs.readFileSync(p, "utf8"));
    c.compaction ??= {};
    c.compaction.reserveTokens = reserve;
    fs.writeFileSync(p, JSON.stringify(c, null, 2) + "\n");
    const q = process.env.HOME + "/.pi/agent/models.json";
    let m = JSON.parse(fs.readFileSync(q, "utf8"));
    m.providers["llama.cpp"].modelOverrides["kat-coder"].maxTokens = Number(process.argv[2]);
    m.providers["llama.cpp"].modelOverrides["bartowski/Kwaipilot_KAT-Coder-V2.5-Dev-GGUF:IQ4_XS"].maxTokens = Number(process.argv[2]);
    fs.writeFileSync(q, JSON.stringify(m, null, 2) + "\n");
  ' "$@"
}

run_variant() { # <label> <reserve> <maxTokens> <runBase>
  local label="$1" reserve="$2" maxT="$3" base="$4"
  for i in $(seq 1 "$RUNS"); do
    local run=$((base + i))
    bak
    apply "$reserve" "$maxT"
    echo "-- variant $label run $run (reserve=$reserve maxTokens=$maxT) --"
    "$ROOT/drivers/run-trial.sh" pi "$run" || true
    restore_
  done
}

# box URL: pi's credential remaps to the LAN host — resolve it the same way
BOX_URL="$(node -e '
  const d = require(process.env.HOME + "/.pi/agent/auth.json")["llama.cpp"];
  console.log((d?.env?.LLAMA_BASE_URL || process.env.LLAMA_BASE_URL || "http://127.0.0.1:8010"));
')"
# sanity: box must be idle and kat-coder reachable
curl -fsS --max-time 5 "$BOX_URL/health" >/dev/null 2>&1 ||
  {
    echo "llama.cpp box unreachable ($BOX_URL)" >&2
    exit 2
  }

trap restore_ EXIT
run_variant current 10000 12288 0
run_variant lean 6000 8192 100

node - "$ROOT/results" "$RUNS" <<'EOF'
const [resultsDir, runs] = process.argv.slice(2);
const task = process.env.TASK || "continuity";
const fs = require("fs"), path = require("path");
const n = Number(runs);
const rows = [];
for (const label of ["current", "lean"]) {
  const base = label === "current" ? 0 : 100;
  for (let i = 1; i <= n; i++) {
    const run = base + i;
    const dir = path.join(resultsDir, task, "pi", `run${run}-baseline`);
    let t = {}, g = {};
    try { t = JSON.parse(fs.readFileSync(path.join(dir, "trial.json"), "utf8")); } catch {}
    try { g = JSON.parse(fs.readFileSync(path.join(dir, "gate.json"), "utf8")); } catch {}
    rows.push({ label, run, pass: g.pass ?? "?", elapsed: t.elapsedSeconds ?? "?", compactions: g.compactions ?? "?" });
  }
}
console.log("\n| variant | run | pass | compactions | elapsed(s) |");
console.log("| --- | --- | --- | --- | --- |");
for (const r of rows) console.log(`| ${r.label} | ${r.run} | ${r.pass} | ${r.compactions} | ${r.elapsed} |`);
const by = {};
for (const r of rows) (by[r.label] ??= []).push(r.pass);
console.log(`\npass: ${Object.entries(by).map(([l, v]) => `${l} ${v.filter(x => x === 1).length}/${v.length}`).join("  ")}`);
console.log("lean runs use numbers 101+ so current/lean dirs don't collide");
EOF'
const [resultsDir, runs] = process.argv.slice(2);
const task = process.env.TASK || "continuity";
const fs = require("fs"), path = require("path");
const rows = [];
for (const [label, base] of [["current", 1], ["lean", 1000]]) {
  for (let i = 1; i <= Number(runs); i++) {
    const dir = path.join(resultsDir, task, "pi", `run${run}-baseline`);
    let t = {}, g = {};
    try { t = JSON.parse(fs.readFileSync(path.join(dir, "trial.json"), "utf8")); } catch {}
    try { g = JSON.parse(fs.readFileSync(path.join(dir, "gate.json"), "utf8")); } catch {}
    rows.push({ label, run: i, pass: g.pass ?? "?", elapsed: t.elapsedSeconds ?? "?", compactions: g.compactions ?? "?" });
  }
}
console.log("\n| variant | run | pass | compactions | elapsed(s) |");
console.log("| --- | --- | --- | --- | --- |");
for (const r of rows) console.log(`| ${r.label} | ${r.run} | ${r.pass} | ${r.compactions} | ${r.elapsed} |`);
const by = {};
for (const r of rows) (by[r.label] ??= []).push(r.pass);
console.log(`\npass: ${Object.entries(by).map(([l, v]) => `${l} ${v.filter(x => x === 1).length}/${v.length}`).join("  ")}`);
console.log("note: lean runs use run numbers 102.. so current/lean dirs don't collide");
EOF
