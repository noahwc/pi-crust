#!/usr/bin/env bash
# run-opencode.sh — headless opencode trial (opencode-crust stack).
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TRIAL="${1:?usage: run-opencode.sh <trialDir> <promptFile>}"
PROMPT="$(cat "${2:?usage: run-opencode.sh <trialDir> <promptFile>}")"
cd "$TRIAL"
# Pin reasoning high for the opencode-go/deepseek-v4-flash model (parity with
# pi --thinking high and dsh agent-default-model reasoningEffort: high).
# Applied as a config overlay (per-model options.reasoningEffort=high, a
# schema-verified option name in 1.15.7) so the trial dir stays pristine.
export OPENCODE_CONFIG="${OPENCODE_CONFIG:+$OPENCODE_CONFIG,}$ROOT/opencode-overlay.jsonc"
exec opencode run --format json --model "opencode-go/deepseek-v4-flash" \
  --agent build --dangerously-skip-permissions \
  --title "bench-$TRIAL_HARNESS-$TRIAL_RUN" \
  "$PROMPT"
