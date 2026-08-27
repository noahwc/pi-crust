#!/usr/bin/env bash
# run-pi.sh — headless pi trial (pi-crust stack, opencode-go/deepseek-v4-flash).
# Env: TRIAL_HARNESS, TRIAL_RUN, OPENCODE_GO_API_KEY (already exported by run-trial.sh).
set -uo pipefail
TRIAL="${1:?usage: run-pi.sh <trialDir> <promptFile>}"
PROMPT="$(cat "${2:?usage: run-pi.sh <trialDir> <promptFile>}")"
cd "$TRIAL"
# Headless task mode: keep the tool surface exactly the --tools allowlist below
# (tool-manager's deferred loading/search_tools are interactive conveniences
# and re-widen the set — see extensions/tool-manager.ts).
export PI_CRUST_TOOL_MANAGER=0
exec pi -p \
  --thinking high \
  --tools read,edit,write,bash,ls,glob,grep \
  --model "opencode-go/deepseek-v4-flash" \
  --session-id "bench-$TRIAL_HARNESS-$TRIAL_RUN" \
  --session-dir "$TRIAL/.pi-session" \
  --print "$PROMPT"
