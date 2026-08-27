#!/usr/bin/env bash
# extract-tokens.sh — per-harness billed-token extraction for one trial.
# Usage: extract-tokens.sh <pi|opencode|dsh> <trialDir>
# Writes <trialDir>/metrics.json:
#   inputTokens, outputTokens, cacheReadTokens, totalTokens (billed buckets),
#   reasoningTokens (where the harness separates it — pi: message.usage.reasoning;
#   opencode: session rows tokens_reasoning; dsh: 0, reasoning folds into output),
#   firstInputTokens (first request's billed input = fixed overhead + task prompt
#   proxy, comparable across harnesses since the task prompt is identical),
#   steps (agent steps/messages), toolCalls {total, byType},
#   subagentSessions (opencode children via parent_id; pi/dsh 0 unless detected),
#   cost (USD, deepseek-v4-flash @ opencode.ai/zen/go: input 0.14/M, output 0.28/M,
#   cacheRead 0.0028/M, cacheWrite 0 — from the pi-ai catalog prices),
#   source (how the numbers were obtained), note.
#
# Shapes (verified on real runs 2026-08-26/27):
#   pi:      <trial>/.pi-session/*.jsonl — per-assistant-message usage at
#            message.usage = {input, output, cacheRead, cacheWrite, reasoning,
#            totalTokens, cost}. Steps = message events with role; calls counted
#            from toolResult|* events.
#   opencode: usage is authoritative in the shared sqlite DB
#            (~/.local/share/opencode/opencode.db) session row(s):
#            harness.log's events carry the sessionID; sum that session AND its
#            children (parent_id) — captures subagent runs and the final
#            text-only step that has no step_finish event. Fallback: sum
#            step_finish.part.tokens. Steps = step_finish count; calls from
#            tool_use events.
#   dsh:     ~/.dsh/sessions/<encoded-cwd>/<session-id>/session.jsonl.zstd —
#            usage at data.chunk.usage = {inputTokens, outputTokens,
#            cacheReadTokens}. Steps = step/end count; calls from tool/call.
set -uo pipefail
HARNESS="${1:?usage: extract-tokens.sh <pi|opencode|dsh> <trialDir>}"
TRIAL="${2:?usage: extract-tokens.sh <pi|opencode|dsh> <trialDir>}"
node - "$HARNESS" "$TRIAL" <<'EOF'
const [harness, trial] = process.argv.slice(2);
const fs = require("fs"), path = require("path"), os = require("os"), cp = require("child_process");

// deepseek-v4-flash billing (USD per 1M tokens) from the pi-ai catalog.
const PRICE = { input: 0.14, output: 0.28, cacheRead: 0.0028, cacheWrite: 0 };

function sumByTail(obj, tails, skipKeys = new Set()) {
  let n = 0;
  const walk = (o) => {
    if (!o || typeof o !== "object") return;
    for (const [k, v] of Object.entries(o)) {
      if (skipKeys.has(k)) continue;
      if (typeof v === "number" && Number.isFinite(v)) {
        const kk = k.toLowerCase();
        if (tails.some((t) => kk === t || kk.endsWith(t))) n += v;
      } else walk(v);
    }
  };
  walk(obj);
  return Math.round(n);
}

let inputTokens = 0, outputTokens = 0, cacheReadTokens = 0, reasoningTokens = 0;
let steps = 0, firstInputTokens = null;
let startupMs = 0, llmMs = 0, toolMs = 0, otherMs = 0;
const toolCalls = { total: 0, byType: {} };
let subagentSessions = 0, source = `${harness}:none`, note = null;

try {
  if (harness === "pi") {
    const dir = path.join(trial, ".pi-session");
    const files = fs.readdirSync(dir).filter((f) => /\.jsonl?$/.test(f));
    if (!files.length) throw new Error("no .pi-session json(l) files");
    let msgs = 0, firstSeen = false, thinkingBlocks = 0;
    let sessionTs = null, prevTs = null;
    const evts = [];
    for (const f of files) {
      for (const line of fs.readFileSync(path.join(dir, f), "utf8").split("\n")) {
        if (!line.trim()) continue;
        let e; try { e = JSON.parse(line); } catch { continue; }
        if (e.type === "session") sessionTs = Date.parse(e.timestamp);
        else if (e.type === "message") evts.push(e);
      }
    }
    for (const e of evts) {
      const ts = Date.parse(e.timestamp);
      if (!Number.isFinite(ts)) continue;
      const m = e.message || {};
      if (sessionTs && m.role !== "toolResult" && startupMs === 0 && m.role === "assistant") {
        startupMs = ts - sessionTs;
      }
      if (prevTs !== null && Number.isFinite(prevTs)) {
        const gap = Math.max(0, ts - prevTs);
        if (m.role === "assistant") llmMs += gap;
        else if (m.role === "toolResult") toolMs += gap;
      }
      prevTs = ts;
      if (m.role === "assistant" || m.role === "user") steps++;
      if (m.role === "toolResult" && m.toolName) {
        toolCalls.total++;
        toolCalls.byType[m.toolName] = (toolCalls.byType[m.toolName] || 0) + 1;
      }
      if (m.role === "assistant" && Array.isArray(m.content)) {
        for (const p of m.content) if (p && p.type === "thinking" && typeof p.thinking === "string") {
          thinkingBlocks++;
          reasoningTokens += Math.round(String(p.thinking).length / 4); // char→token approx, evidence only
        }
      }
      const u = m.usage;
      if (!u) continue;
      msgs++;
      if (!firstSeen) { firstInputTokens = Math.round(u.input ?? 0); firstSeen = true; }
      inputTokens += Math.round(u.input ?? 0);
      outputTokens += Math.round(u.output ?? 0);
      cacheReadTokens += Math.round(u.cacheRead ?? 0);
      if (u.reasoning) reasoningTokens += Math.round(u.reasoning ?? 0);
    }
    if (msgs) source = `pi:session-jsonl (${msgs} assistant msgs, ${files.length} file(s))`;
    else throw new Error("no message.usage found");
    if (sessionTs && prevTs) otherMs = Math.max(0, prevTs - sessionTs - startupMs - llmMs - toolMs);
    if (thinkingBlocks) note = `pi reasoning evidence: ${thinkingBlocks} thinking block(s)`;
  } else if (harness === "opencode") {
    // Authoritative usage = sqlite session row (+ children) for the run's session id.
    const raw = fs.readFileSync(path.join(trial, "harness.log"), "utf8");
    const sessId = (raw.match(/"sessionID":"([^"]+)"/) || [])[1];
    const db = path.join(os.homedir(), ".local", "share", "opencode", "opencode.db");
    let viaDb = false;
    if (sessId && fs.existsSync(db)) {
      try {
        const rows = cp.execFileSync("sqlite3", [
          db,
          "SELECT id, tokens_input, tokens_output, tokens_reasoning, tokens_cache_read FROM session WHERE id=? OR parent_id=?;",
          sessId, sessId,
        ], { encoding: "utf8" }).trim();
        for (const line of rows.split("\n")) {
          if (!line.trim()) continue;
          const [id, ti, to_, tr, tcr] = line.split("|");
          inputTokens += Number(ti) || 0;
          outputTokens += Number(to_) || 0;
          reasoningTokens += Number(tr) || 0;
          cacheReadTokens += Number(tcr) || 0;
          if (id !== sessId) subagentSessions++;
        }
        // firstInput: first step_finish input (full first request) as fallback; a DB
        // session row has no per-step numbers, so use step_finish if available.
        let minIn = Infinity, t0 = null, t1 = null, toolWidthMs = 0;
        for (const line of raw.split("\n")) {
          if (!line.trim()) continue;
          let ev; try { ev = JSON.parse(line); } catch { continue; }
          const ts = ev.timestamp;
          if (Number.isFinite(ts)) { if (t0 === null) t0 = ts; t1 = ts; }
          if (ev.type === "tool_use" && ev.part) {
            const st = ev.part.state && ev.part.state.time;
            if (st && Number.isFinite(st.start) && Number.isFinite(st.end)) toolWidthMs += Math.max(0, st.end - st.start);
            if (ev.part.tool) {
              toolCalls.total++;
              toolCalls.byType[ev.part.tool] = (toolCalls.byType[ev.part.tool] || 0) + 1;
            }
          }
          if (ev.type === "step_finish") {
            steps++;
            if (ev.part?.tokens && typeof ev.part.tokens.input === "number") {
              const v = ev.part.tokens.input + (ev.part.tokens.cache?.read ?? 0);
              minIn = Math.min(minIn, v);
            }
          }
        }
        firstInputTokens = Number.isFinite(minIn) ? Math.round(minIn) : null;
        if (t0 !== null && t1 !== null) { toolMs = Math.round(toolWidthMs); otherMs = Math.round(Math.max(0, t1 - t0 - toolWidthMs)); }
        viaDb = true;
      } catch {
        /* fall through to streaming sums */
      }
    }
    if (!viaDb) {
      let blocks = 0, minIn = Infinity;
      for (const line of raw.split("\n")) {
        if (!line.trim()) continue;
        let ev; try { ev = JSON.parse(line); } catch { continue; }
        if (ev.type === "tool_use" && ev.part?.tool) {
          toolCalls.total++; toolCalls.byType[ev.part.tool] = (toolCalls.byType[ev.part.tool] || 0) + 1;
        }
        if (ev.type === "step_finish") {
          blocks++; steps++;
          const tk = ev.part?.tokens;
          if (tk && typeof tk.input === "number") {
            inputTokens += tk.input; outputTokens += tk.output;
            cacheReadTokens += tk.cache?.read ?? 0; reasoningTokens += tk.reasoning ?? 0;
            minIn = Math.min(minIn, tk.input + (tk.cache?.read ?? 0));
          }
        }
      }
      firstInputTokens = Number.isFinite(minIn) ? Math.round(minIn) : null;
      if (!blocks) throw new Error("no usage object in harness.log");
    }
    source = viaDb
      ? `opencode:sqlite sessions (${sessId}${subagentSessions ? ` + ${subagentSessions} child(s)` : ""})`
      : "opencode:run-jsonl (step_finish sums)";
  } else if (harness === "dsh") {
    const sessions = path.join(os.homedir(), ".dsh", "sessions");
    const encode = (p) => `--${p.slice(1).replaceAll("/", "-")}--`;
    const cwdDirs = [encode(path.resolve(trial)), encode(fs.realpathSync(trial))]
      .filter((v, i, a) => a.indexOf(v) === i);
    const guess = cwdDirs.map((d) => path.join(sessions, d)).find((p) => fs.existsSync(p));
    let foundDirs = [];
    if (guess) foundDirs = [guess];
    else {
      const marker = `-results-${harness}-run`;
      const walk = (d) => {
        if (!fs.existsSync(d)) return;
        for (const e of fs.readdirSync(d, { withFileTypes: true })) {
          const p = path.join(d, e.name);
          if (e.isDirectory()) {
            if (e.name.includes(marker)) foundDirs.push(p);
            else if (p === sessions || e.name.startsWith("--")) walk(p);
          }
        }
      };
      walk(sessions);
    }
    if (!foundDirs.length) throw new Error(`no dsh session dir for ${path.resolve(trial)}`);
    let events = 0, firstSeen = false, reasoningChunks = 0, t0 = null, t1 = null;
    for (const cwdDir of foundDirs) {
      for (const sid of fs.readdirSync(cwdDir)) {
        const z = path.join(cwdDir, sid, "session.jsonl.zstd");
        if (!fs.existsSync(z)) continue;
        const tmp = path.join(os.tmpdir(), `dsh-${path.basename(cwdDir)}-${sid}.jsonl`);
        cp.execFileSync("zstd", ["-d", "-q", "-f", z, "-o", tmp], { stdio: "ignore" });
        for (const line of fs.readFileSync(tmp, "utf8").split("\n")) {
          if (!line.trim()) continue;
          let e; try { e = JSON.parse(line); } catch { continue; }
          if (e.type === "step/end") steps++;
          const tsOf = e.time;
          if (Number.isFinite(tsOf)) { if (t0 === null) t0 = tsOf; t1 = tsOf; }
          if (e.type === "tool/call") { toolCalls.total++; }
          if (e.type === "reasoning-chunks") reasoningChunks++;
          const u = e && e.data && e.data.chunk && e.data.chunk.usage;
          if (u && typeof u.inputTokens === "number" && typeof u.outputTokens === "number") {
            events++;
            if (!firstSeen) { firstInputTokens = u.inputTokens; firstSeen = true; }
            inputTokens += u.inputTokens;
            outputTokens += u.outputTokens;
            cacheReadTokens += (u.cacheReadTokens ?? 0);
            reasoningTokens += (u.reasoningTokens ?? 0);
          }
        }
        try { fs.unlinkSync(tmp); } catch {}
      }
    }
    if (events) source = `dsh:session-jsonl.zstd (${events} usage event(s), ${foundDirs.length} dir(s))`;
    else throw new Error("no usage object found in decoded dsh sessions");
    if (reasoningChunks) note = `dsh reasoning evidence: ${reasoningChunks} reasoning-chunk event(s)`;
    if (t0 !== null && t1 !== null) { otherMs = Math.round(t1 - t0); }
  }
} catch (e) {
  note = e.message;
  console.error(`extract-tokens (${harness}): ${e.message}`);
}

const totalTokens = inputTokens + outputTokens + cacheReadTokens;
const cost =
  (inputTokens * PRICE.input + outputTokens * PRICE.output + cacheReadTokens * PRICE.cacheRead) / 1e6;
const metrics = {
  harness, inputTokens, outputTokens, cacheReadTokens, reasoningTokens, totalTokens,
  firstInputTokens, steps, toolCalls, subagentSessions,
  startupMs: startupMs || null, llmMs: llmMs || null, toolMs: toolMs || null, otherMs: otherMs || null,
  cost: Number(cost.toFixed(6)), price: PRICE, source, note,
};
fs.writeFileSync(path.join(trial, "metrics.json"), JSON.stringify(metrics, null, 2) + "\n");
const tc = Object.entries(toolCalls.byType).sort((a, b) => b[1] - a[1]).map(([k, v]) => `${k}:${v}`).join(" ");
console.log(
  `${harness}: in=${inputTokens} out=${outputTokens} cache=${cacheReadTokens} tot=${totalTokens} ` +
  `cost=$${metrics.cost.toFixed(4)} steps=${steps} calls=${toolCalls.total}${tc ? " [" + tc + "]" : ""} firstIn=${firstInputTokens} subs=${subagentSessions} (${source})${note ? " [note: " + note + "]" : ""}`
);
EOF
