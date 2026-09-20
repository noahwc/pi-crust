#!/usr/bin/env bash
# setup-context-arms.sh — provision the context-continuation bench on a machine
# with a live backend (llama.cpp kat-coder box, or opencode-go).
#
# Installs pi-vigilant + pi-continue + pi-context-prune + pi-blackhole into
# ~/.pi/agent/npm WITHOUT registering them in settings.json ("--no-save"): they
# only load via the `-e` flag the trial arms pass, so the baseline arm stays
# clean and your daily sessions are untouched until the trial data decides.
# Idempotent.
#
# Also builds the bench agent dir (drivers/bench-agent-dir.sh): a symlink farm
# of ~/.pi/agent whose settings.json drops pi-smart-compact, so the `pi-native`
# and `blackhole` arms can run a compaction engine without racing the
# registered one (pi keeps the LAST `session_before_compact` handler).
#
# Env:
#   PI_BENCH_MODEL  default "opencode-go/deepseek-v4-flash" (bench rule: always flash;)
#                                  override to llama.cpp/kat-coder for local-box trials)
#   PI_BENCH_AGENT_DIR     bench agent dir (default <agent-evals>/.bench-agent-dir)
#   PI_BENCH_DROP_PACKAGES packages filtered out of the bench settings.json
#                          (default pi-smart-compact)
#   PI_BENCH_CONTEXT_WINDOW declare the real window for PI_BENCH_MODEL
#                          (provider/id) — without it neither engine's trigger
#                          fires before the backend rejects the request
#   PI_BENCH_MAX_TOKENS    optional output cap for that override
#   PI_CRUST_LLAMA_CONTEXT_WINDOW  declare kat-coder's n_ctx when the server
#                                  meta lacks it (writes llama.cpp modelOverrides
#                                  for the ids in PI_CRUST_LLAMA_MODEL_IDS or the
#                                  loaded model)
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# pi-blackhole 0.5.6 requires @earendil-works/pi-* >=0.85.1; the stack is verified
# against pi 0.86.0 (see install.sh's min_pi_version). Bump together with pi.
PI_BLACKHOLE_PIN="${PI_BLACKHOLE_PIN:-pi-blackhole@0.5.6}"
# Bench-local npm cache: the user-level cache can be root-owned (EPERM on write),
# and nothing here should touch the daily npm state.
export npm_config_cache="${npm_config_cache:-$ROOT/.bench-npm-cache}"

echo "== 1/4 plugin install (no-save → not registered, bench-only) =="
mkdir -p "$HOME/.pi/agent/npm"
# ONE npm invocation for all four: a second `npm install --no-save` reconciles the
# tree against package.json and prunes the extras the first one added.
if [ ! -f "$HOME/.pi/agent/npm/node_modules/pi-vigilant/index.ts" ] ||
  [ ! -f "$HOME/.pi/agent/npm/node_modules/pi-continue/extensions/continue/index.ts" ] ||
  [ ! -f "$HOME/.pi/agent/npm/node_modules/pi-context-prune/index.ts" ] ||
  [ ! -f "$HOME/.pi/agent/npm/node_modules/pi-blackhole/index.ts" ]; then
  (cd "$HOME/.pi/agent/npm" && npm install --no-save --no-audit --no-fund \
    pi-vigilant@0.1.3 pi-continue@0.9.3 pi-context-prune@1.3.0 "$PI_BLACKHOLE_PIN" \
    >>"$ROOT/.bench-npm-install.log" 2>&1)
fi
ls "$HOME/.pi/agent/npm/node_modules/pi-vigilant/index.ts" \
  "$HOME/.pi/agent/npm/node_modules/pi-continue/extensions/continue/index.ts" \
  "$HOME/.pi/agent/npm/node_modules/pi-context-prune/index.ts" \
  "$HOME/.pi/agent/npm/node_modules/pi-blackhole/index.ts" || {
  echo "plugin install failed — check npm/network (log: $ROOT/.bench-npm-install.log)" >&2
  exit 1
}

echo "== 2/4 bench agent dir (baseline stack minus the dropped packages) =="
PI_BENCH_AGENT_DIR="${PI_BENCH_AGENT_DIR:-$ROOT/.bench-agent-dir}" \
  "$ROOT/drivers/bench-agent-dir.sh" || exit 1

echo "== 3/4 backend + window check =="
BASE="${LLAMA_BASE_URL:-http://127.0.0.1:8010}"
echo "probe $BASE ..."
curl -fsS --max-time 5 "$BASE/v1/models" | head -c 500 || echo "(curl to $BASE failed — is the server up?)"
echo
PI_BENCH_MODEL="${PI_BENCH_MODEL:-opencode-go/deepseek-v4-flash}"
echo "target model: $PI_BENCH_MODEL (ensure it's listed above / in 'pi /model')"
echo "WINDOW WARNING: the bench only forces mid-turn compaction when pi's declared"
echo "contextWindow for $PI_BENCH_MODEL is near the real n_ctx. If the server meta"
echo "lacks n_ctx, pi falls back to 128000 and the trial never compacts — declare"
echo "PI_CRUST_LLAMA_CONTEXT_WINDOW=32768 and set PI_CRUST_LLAMA_MODEL_IDS=kat-coder."

echo "== 4/4 window overrides (declare the REAL window the backend enforces) =="
# Both engines size themselves from the DECLARED window: pi's native trigger is
# `contextWindow - reserveTokens`, blackhole's is `floor(contextWindow × ratio)`.
# If the declaration is inflated (opencode-go registry entries declare up to 1M
# while the gateway enforces ~32-64K; llama.cpp falls back to 128000 when the
# server omits n_ctx) NEITHER trigger fires before the server rejects the
# request and the trial never compacts. Declare it for the cohort:
#   PI_BENCH_CONTEXT_WINDOW=32768        (any provider; uses PI_BENCH_MODEL)
#   PI_CRUST_LLAMA_CONTEXT_WINDOW=32768  (llama.cpp; PI_CRUST_LLAMA_MODEL_IDS)
if [ -n "${PI_BENCH_CONTEXT_WINDOW:-}" ]; then
  PI_BENCH_MODEL="${PI_BENCH_MODEL:-opencode-go/deepseek-v4-flash}" node -e '
    const fs = require("fs"), path = process.env.HOME + "/.pi/agent/models.json";
    let c = {}; try { c = JSON.parse(fs.readFileSync(path, "utf8")); } catch {}
    const model = process.env.PI_BENCH_MODEL || "";
    const slash = model.indexOf("/");
    if (slash < 0) throw new Error(`PI_BENCH_MODEL must be provider/id, got ${model}`);
    const provider = model.slice(0, slash), id = model.slice(slash + 1);
    c.providers ??= {};
    c.providers[provider] ??= {};
    c.providers[provider].modelOverrides ??= {};
    const o = c.providers[provider].modelOverrides[id] ??= {};
    o.contextWindow = Number(process.env.PI_BENCH_CONTEXT_WINDOW);
    if (process.env.PI_BENCH_MAX_TOKENS) o.maxTokens = Number(process.env.PI_BENCH_MAX_TOKENS);
    fs.writeFileSync(path, JSON.stringify(c, null, 2) + "\n");
    console.log(`    ${provider}/${id}: contextWindow=${o.contextWindow}${o.maxTokens ? ` maxTokens=${o.maxTokens}` : ""}`);
  '
fi
if [ -n "${PI_CRUST_LLAMA_CONTEXT_WINDOW:-}" ]; then
  node -e '
    const fs = require("fs"), path = process.env.HOME + "/.pi/agent/models.json";
    let c = {}; try { c = JSON.parse(fs.readFileSync(path, "utf8")); } catch {}
    c.providers ??= {};
    c.providers["llama.cpp"] ??= {};
    c.providers["llama.cpp"].modelOverrides ??= {};
    const w = Number(process.env.PI_CRUST_LLAMA_CONTEXT_WINDOW);
    const m = Number(process.env.PI_CRUST_LLAMA_MAX_TOKENS || "12288");
    for (const id of (process.env.PI_CRUST_LLAMA_MODEL_IDS || "kat-coder").split(",")) {
      const o = c.providers["llama.cpp"].modelOverrides[id.trim()] ??= {};
      o.contextWindow ??= w;
      o.maxTokens ??= Math.min(m, w);
    }
    fs.writeFileSync(path, JSON.stringify(c, null, 2) + "\n");
  '
  echo "wrote llama.cpp modelOverrides (contextWindow=$PI_CRUST_LLAMA_CONTEXT_WINDOW, maxTokens capped)"
fi
# The bench agent dir symlinks models.json, so a rebuild is only needed when the
# file changed after the last build.
PI_BENCH_AGENT_DIR="${PI_BENCH_AGENT_DIR:-$ROOT/.bench-agent-dir}" \
  "$ROOT/drivers/bench-agent-dir.sh" >/dev/null || exit 1
echo "done. Next: ./run-context-bench.sh"
