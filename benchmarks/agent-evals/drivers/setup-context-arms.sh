#!/usr/bin/env bash
# setup-context-arms.sh — provision the context-continuation bench on a machine
# with a live backend (llama.cpp kat-coder box, or opencode-go).
#
# Installs pi-vigilant + pi-continue into ~/.pi/agent/npm WITHOUT registering
# them in settings.json ("--no-save"): they only load via the `-e` flag the
# trial arms pass, so the baseline arm stays clean and your daily sessions are
# untouched until the trial data decides. Idempotent.
#
# Env:
#   PI_BENCH_MODEL  default "opencode-go/deepseek-v4-flash" (bench rule: always flash;)
#                                  override to llama.cpp/kat-coder for local-box trials)
#   PI_CRUST_LLAMA_CONTEXT_WINDOW  declare kat-coder's n_ctx when the server
#                                  meta lacks it (writes llama.cpp modelOverrides
#                                  for the ids in PI_CRUST_LLAMA_MODEL_IDS or the
#                                  loaded model)
set -uo pipefail

echo "== 1/3 plugin install (no-save → not registered, bench-only) =="
mkdir -p "$HOME/.pi/agent/npm"
if [ ! -f "$HOME/.pi/agent/npm/node_modules/pi-vigilant/index.ts" ]; then
  (cd "$HOME/.pi/agent/npm" && npm install --no-save --no-audit --no-fund pi-vigilant@0.1.3 pi-continue@0.9.3 pi-context-prune@1.3.0)
fi
ls "$HOME/.pi/agent/npm/node_modules/pi-vigilant/index.ts" \
  "$HOME/.pi/agent/npm/node_modules/pi-continue/extensions/continue/index.ts" \
  "$HOME/.pi/agent/npm/node_modules/pi-context-prune/index.ts" || {
  echo "plugin install failed — check npm/network" >&2
  exit 1
}

echo "== 2/3 backend + window check =="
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

echo "== 3/3 optional window override =="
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
echo "done. Next: ./run-context-bench.sh"
