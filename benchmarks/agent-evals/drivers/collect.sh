#!/usr/bin/env bash
# collect.sh — assemble results table from all trials into results/REPORT.md
# and results/results.csv. Run after all trials (and re-run after any
# extract-tokens.sh adjustments — extraction is offline and idempotent).
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RESULTS="${AGENT_EVALS_RESULTS:-$ROOT/results}" # override to /tmp to escape the observing pi session's write-time format/autofix
export RESULTS
node - "$RESULTS" <<'EOF'
const results = process.argv[2];
const fs = require("fs"), path = require("path");

const rows = [];
const TASKS = fs.existsSync(`${results}/ttt`) ? ["ttt", "cart", "list"] : ["ttt"];
for (const task of TASKS) {
  for (const h of ["pi", "opencode", "dsh"]) {
    const dir = `${results}/${task}/${h}`;
    if (!fs.existsSync(dir)) continue;
    for (const run of fs.readdirSync(dir).filter((d) => /^run\d+$/.test(d)).sort()) {
      const t = `${dir}/${run}`;
      let trial = {}, metrics = {}, gate = {};
      try { trial = JSON.parse(fs.readFileSync(`${t}/trial.json`, "utf8")); } catch {}
      try { metrics = JSON.parse(fs.readFileSync(`${t}/metrics.json`, "utf8")); } catch {}
      try { gate = JSON.parse(fs.readFileSync(`${t}/gate.json`, "utf8")); } catch {}
    rows.push({
      task, harness: h, run: Number(run.replace("run", "")),
      timeS: trial.elapsedSeconds ?? null,
      timedOut: !!trial.timedOut,
      pass: trial.pass ? "PASS" : (gate.pass ? "PASS" : "FAIL"),
      build: trial.build ?? gate.build ?? null,
      tests: trial.tests ?? gate.tests ?? null,
      browser: trial.browser ?? gate.browser ?? null,
      specIntact: trial.specIntact ?? null,
      in: metrics.inputTokens ?? null,
      out: metrics.outputTokens ?? null,
      cache: metrics.cacheReadTokens ?? null,
      reasoning: metrics.reasoningTokens ?? null,
      tokens: metrics.totalTokens ?? null,
      cost: metrics.cost ?? null,
      firstIn: metrics.firstInputTokens ?? null,
      steps: metrics.steps ?? null,
      calls: metrics.toolCalls?.total ?? null,
      subs: metrics.subagentSessions ?? null,
      tokenSource: metrics.source ?? null,
    });
    }
  }
}

const fmt = (v) => (v === null || v === undefined ? "-" : String(v));
const tps = (row) => (row.timeS && row.tokens ? (row.tokens / Math.max(1, row.timeS)).toFixed(1) : "-");
const med = (xs) => {
  const v = xs.filter((x) => x !== null);
  if (!v.length) return null;
  v.sort((a, b) => a - b);
  return v[Math.floor(v.length / 2)];
};

const lines = [];
lines.push("# Agent harness benchmark — tic-tac-toe + checkout + shopping-list (deepseek-v4-flash via opencode-go, reasoning pinned high)");
lines.push("");
lines.push("Billed-cost focus: input $0.14/M, output $0.28/M, cache-read $0.0028/M, cache-write $0 (pi-ai catalog rates).");
lines.push("");
lines.push("| task | harness | run | time (s) | billed $ | in | out | cacheRead | reasoning | steps | calls | cost/tok | gate |");
lines.push("|---|---|---|---|---|---|---|---|---|---|---|---|---|");
for (const r of rows) {
  lines.push(`| ${r.task} | ${r.harness} | ${r.run} | ${fmt(r.timeS)} | $${fmt(r.cost)} | ${fmt(r.in)} | ${fmt(r.out)} | ${fmt(r.cache)} | ${fmt(r.reasoning)} | ${fmt(r.steps)} | ${fmt(r.calls)} | ${r.cost !== null && r.tokens ? ((r.cost * 1e6 / r.tokens).toFixed(3)) : "-"} | ${r.build}/${r.tests}/${r.browser} (${r.pass}) |`);
}
lines.push("");
lines.push("## Per-harness summary across tasks (PASS runs only): median [min–max], n");
lines.push("");
lines.push("| harness | n | time s | billed $ | in | out | cacheRead | total billed tok | tok/s |");
lines.push("|---|---|---|---|---|---|---|---|---|");
for (const h of ["pi", "opencode", "dsh"]) {
  const hRows = rows.filter((r) => r.harness === h && r.pass === "PASS");
  if (!hRows.length) { lines.push(`| ${h} | 0 | - | - | - | - | - | - | - |`); continue; }
  const med = (f) => { const v = hRows.map(f).filter((x) => x !== null && x !== undefined); if (!v.length) return null; v.sort((a, b) => a - b); return v[Math.floor(v.length / 2)]; };
  const range = (f) => { const v = hRows.map(f).filter((x) => x !== null && x !== undefined); return v.length ? `${Math.min(...v)}–${Math.max(...v)}` : null; };
  const avgps = hRows.length ? (hRows.reduce((a, r) => a + (r.tokens ?? 0), 0) / Math.max(1, hRows.reduce((a, r) => a + (r.timeS ?? 0), 0))).toFixed(0) : null;
  lines.push(`| ${h} | ${hRows.length} | ${fmt(med((r) => r.timeS))} [${fmt(range((r) => r.timeS))}] | $${fmt(med((r) => r.cost)?.toFixed(5))} [$${fmt(range((r) => r.cost))}] | ${fmt(med((r) => r.in))} [${fmt(range((r) => r.in))}] | ${fmt(med((r) => r.out))} [${fmt(range((r) => r.out))}] | ${fmt(med((r) => r.cache))} [${fmt(range((r) => r.cache))}] | ${fmt(med((r) => r.tokens))} | ${avgps} |`);
}
lines.push("");
lines.push("## Per-task x harness medians + min–max ranges (PASS runs only)");
lines.push("");
lines.push("| task | harness | n | time s [min–max] | billed $ [min–max] | total tok [min–max] |");
lines.push("|---|---|---|---|---|---|");
for (const task of TASKS) {
  for (const h of ["pi", "opencode", "dsh"]) {
    const tr = rows.filter((r) => r.task === task && r.harness === h && r.pass === "PASS");
    if (!tr.length) continue;
    const med = (f) => { const v = tr.map(f).filter((x) => x !== null && x !== undefined); if (!v.length) return null; v.sort((a, b) => a - b); return v[Math.floor(v.length / 2)]; };
    const range = (f, d = 0) => { const v = tr.map(f).filter((x) => x !== null && x !== undefined); if (!v.length) return null; return `${(Math.min(...v)).toFixed(d)}–${(Math.max(...v)).toFixed(d)}`; };
    lines.push(`| ${task} | ${h} | ${tr.length} | ${fmt(med((r) => r.timeS))} [${range((r) => r.timeS)}] | $${fmt(med((r) => r.cost)?.toFixed(5))} [$${range((r) => r.cost, 5)}] | ${fmt(med((r) => r.tokens))} [${range((r) => r.tokens)}] |`);
  }
}
lines.push("");
lines.push("Notes: token/cost source per trial is in `metrics.json` (`source`, `price`). `reasoning` = reasoning tokens where the harness separates them (pi/opencode; dsh folds reasoning into output — see REPORT notes). `calls` = agent tool calls. `firstIn` (metrics.json) = first request's billed input (fixed overhead + task prompt proxy). Running more trials shrinks the [min–max] ambiguity — per (nqawhc.github.io/articles/harness-efficiency-not-quality), under ~10 runs/harness differences are mostly noise.");
fs.writeFileSync(path.join(results, "REPORT.md"), lines.join("\n") + "\n");

const csv = ["task,harness,run,time_s,cost_usd,pass,build,tests,browser,input_tokens,output_tokens,cache_tokens,reasoning_tokens,total_tokens,steps,tool_calls,cost_per_1k_tokens,first_input_tokens,token_source,timed_out"]
  .concat(rows.map((r) => [r.task, r.harness, r.run, r.timeS, r.cost, r.pass, r.build, r.tests, r.browser, r.in, r.out, r.cache, r.reasoning, r.tokens, r.steps, r.calls, r.cost !== null && r.tokens ? Number((r.cost * 1e3 / r.tokens).toFixed(4)) : null, r.firstIn, r.tokenSource, r.timedOut ? "yes" : "no"].join(",")));
fs.writeFileSync(path.join(results, "results.csv"), csv.join("\n") + "\n");
console.log(lines.join("\n"));
EOF
