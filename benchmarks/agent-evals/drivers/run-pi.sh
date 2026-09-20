#!/usr/bin/env bash
# run-pi.sh — headless pi trial (pi-crust stack, opencode-go/deepseek-v4-flash).
# Env: TRIAL_HARNESS, TRIAL_RUN, OPENCODE_GO_API_KEY (already exported by run-trial.sh).
#
# Bench arms (PI_BENCH_ARM, default baseline):
#   baseline  — stock pi-crust stack (threshold compaction + overflow recovery)
#   vigilant  — baseline + pi-vigilant (auto-continue after length/premature/
#               threshold-compaction stops). Extension path overridable via
#               PI_BENCH_EXT_VIGILANT.
#   continue  — baseline + pi-continue (mid-run guard + handoff compaction +
#               proof-verified resume). Extension path overridable via
#               PI_BENCH_EXT_CONTINUE.
#   prune     — baseline + pi-context-prune (summarize tool batches at turn_end,
#               prune raw outputs from future context, originals retrievable).
#               Extension path overridable via PI_BENCH_EXT_PRUNE.
#   pi-native — the same stack as baseline but run against the bench agent dir
#               (drivers/bench-agent-dir.sh): identical settings minus
#               pi-smart-compact, so pi's own summarizer owns the compaction
#               hook. Control arm for isolating the engine in `baseline` and
#               `blackhole`.
#   blackhole — pi-native + pi-blackhole as the compaction engine (deterministic
#               compile() + optional observational memory), loaded via `-e` with
#               PI_CODING_AGENT_DIR pointed at the bench agent dir so it is the
#               only `session_before_compact` handler. Per-trial config is
#               written to <trial>/.pi/pi-blackhole-config.json (memory off,
#               debug log on, window preset curve); override the JSON with
#               PI_BENCH_BLACKHOLE_CONFIG=<path>. Extension path overridable via
#               PI_BENCH_EXT_BLACKHOLE.
#
# The bench agent dir is built by drivers/setup-context-arms.sh
# (PI_BENCH_AGENT_DIR overrides the location, PI_BENCH_DROP_PACKAGES the
# dropped package list).
#
# Model/thinking overridable for other backends (e.g. llama.cpp box):
#   PI_BENCH_MODEL="llama.cpp/qwen2.5-coder:14b" PI_BENCH_THINKING=off ...
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TRIAL="${1:?usage: run-pi.sh <trialDir> <promptFile>}"
PROMPT="$(cat "${2:?usage: run-pi.sh <trialDir> <promptFile>}")"
cd "$TRIAL"

ARM="${PI_BENCH_ARM:-baseline}"
EXT_ARGS=()
case "$ARM" in
baseline) ;;
vigilant)
  EXT="${PI_BENCH_EXT_VIGILANT:-$HOME/.pi/agent/npm/node_modules/pi-vigilant/index.ts}"
  if [ ! -f "$EXT" ]; then
    echo "pi-vigilant extension not found at $EXT — run 'pi install npm:pi-vigilant' first (or set PI_BENCH_EXT_VIGILANT)" >&2
    exit 3
  fi
  EXT_ARGS=(-e "$EXT")
  ;;
continue)
  EXT="${PI_BENCH_EXT_CONTINUE:-$HOME/.pi/agent/npm/node_modules/pi-continue/extensions/continue/index.ts}"
  if [ ! -f "$EXT" ]; then
    echo "pi-continue extension not found at $EXT — run 'pi install npm:pi-continue' first (or set PI_BENCH_EXT_CONTINUE)" >&2
    exit 3
  fi
  EXT_ARGS=(-e "$EXT")
  ;;
prune)
  EXT="${PI_BENCH_EXT_PRUNE:-$HOME/.pi/agent/npm/node_modules/pi-context-prune/index.ts}"
  if [ ! -f "$EXT" ]; then
    echo "pi-context-prune extension not found at $EXT — run setup-context-arms.sh first (or set PI_BENCH_EXT_PRUNE)" >&2
    exit 3
  fi
  EXT_ARGS=(-e "$EXT")
  ;;
pi-native)
  AGENT_DIR="${PI_BENCH_AGENT_DIR:-$ROOT/.bench-agent-dir}"
  if [ ! -f "$AGENT_DIR/settings.json" ]; then
    echo "bench agent dir not built at $AGENT_DIR — run drivers/bench-agent-dir.sh (or setup-context-arms.sh) first" >&2
    exit 3
  fi
  export PI_CODING_AGENT_DIR="$AGENT_DIR"
  ;;
blackhole)
  EXT="${PI_BENCH_EXT_BLACKHOLE:-$HOME/.pi/agent/npm/node_modules/pi-blackhole/index.ts}"
  if [ ! -f "$EXT" ]; then
    echo "pi-blackhole extension not found at $EXT — run setup-context-arms.sh first (or set PI_BENCH_EXT_BLACKHOLE)" >&2
    exit 3
  fi
  AGENT_DIR="${PI_BENCH_AGENT_DIR:-$ROOT/.bench-agent-dir}"
  if [ ! -f "$AGENT_DIR/settings.json" ]; then
    echo "bench agent dir not built at $AGENT_DIR — run drivers/bench-agent-dir.sh (or setup-context-arms.sh) first" >&2
    exit 3
  fi
  export PI_CODING_AGENT_DIR="$AGENT_DIR"
  EXT_ARGS=(-e "$EXT")
  # Per-trial blackhole config (<cwd>/.pi/pi-blackhole-config.json overrides the
  # global file; see pi-blackhole docs/CONFIG.md). memory:false keeps the arm
  # deterministic and free of worker model calls; debugLog writes
  # compaction_trigger.* events to <bench agent dir>/pi-blackhole/debug.ndjson
  # for the timing column.
  mkdir -p "$PWD/.pi"
  PI_BENCH_BLACKHOLE_CONFIG="${PI_BENCH_BLACKHOLE_CONFIG:-}" \
    node - "$PWD/.pi/pi-blackhole-config.json" <<'NODE'
const fs = require("node:fs");
const dest = process.argv[2];
let config = {
  memory: false,
  compaction: "auto",
  compactionEngine: "blackhole",
  debugLog: true,
};
const override = process.env.PI_BENCH_BLACKHOLE_CONFIG;
if (override) {
  config = { ...config, ...JSON.parse(fs.readFileSync(override, "utf8")) };
}
fs.writeFileSync(dest, `${JSON.stringify(config, null, 2)}\n`);
console.log(`blackhole arm config → ${dest}: ${JSON.stringify(config)}`);
NODE
  ;;
*)
  echo "unknown PI_BENCH_ARM=$ARM (baseline|vigilant|continue|prune|pi-native|blackhole)" >&2
  exit 2
  ;;
esac

exec pi -p \
  --thinking "${PI_BENCH_THINKING:-high}" \
  --model "${PI_BENCH_MODEL:-opencode-go/deepseek-v4-flash}" \
  --session-id "bench-$TRIAL_HARNESS-$TRIAL_RUN-$ARM" \
  --session-dir "$TRIAL/.pi-session" \
  ${EXT_ARGS[@]+"${EXT_ARGS[@]}"} \
  --print "$PROMPT"
