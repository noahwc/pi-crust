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
#
# Model/thinking overridable for other backends (e.g. llama.cpp box):
#   PI_BENCH_MODEL="llama.cpp/qwen2.5-coder:14b" PI_BENCH_THINKING=off ...
set -uo pipefail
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
*)
  echo "unknown PI_BENCH_ARM=$ARM (baseline|vigilant|continue|prune)" >&2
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
