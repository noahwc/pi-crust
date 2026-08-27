#!/usr/bin/env bash
# run-opencode.sh — headless opencode trial (opencode-crust stack).
set -uo pipefail
TRIAL="${1:?usage: run-opencode.sh <trialDir> <promptFile>}"
PROMPT="$(cat "${2:?usage: run-opencode.sh <trialDir> <promptFile>}")"
cd "$TRIAL"
# Reasoning high + stable cache key are now the PRODUCT default
# (opencode-crust opencode.jsonc provider block), so the bench runs the same
# config users get — no overlay needed.
exec opencode run --format json --model "opencode-go/deepseek-v4-flash" \
  --agent build --dangerously-skip-permissions \
  --title "bench-$TRIAL_HARNESS-$TRIAL_RUN" \
  "$PROMPT"
