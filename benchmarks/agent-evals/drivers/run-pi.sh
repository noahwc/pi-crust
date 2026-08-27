#!/usr/bin/env bash
# run-pi.sh — headless pi trial (pi-crust stack, opencode-go/deepseek-v4-flash).
# Env: TRIAL_HARNESS, TRIAL_RUN, OPENCODE_GO_API_KEY (already exported by run-trial.sh).
set -uo pipefail
TRIAL="${1:?usage: run-pi.sh <trialDir> <promptFile>}"
PROMPT="$(cat "${2:?usage: run-pi.sh <trialDir> <promptFile>}")"
cd "$TRIAL"
exec pi -p \
  --thinking high \
  --tools read,edit,write,bash,ls,glob,grep \
  --model "opencode-go/deepseek-v4-flash" \
  --session-id "bench-$TRIAL_HARNESS-$TRIAL_RUN" \
  --session-dir "$TRIAL/.pi-session" \
  --print "$PROMPT"
