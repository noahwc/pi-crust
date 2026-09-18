#!/usr/bin/env bash
# run-dsh.sh — headless dsh trial (dsh-crust bundle + opencode-go route).
set -uo pipefail
TRIAL="${1:?usage: run-dsh.sh <trialDir> <promptFile>}"
PROMPT="$(cat "${2:?usage: run-dsh.sh <trialDir> <promptFile>}")"
cd "$TRIAL"
# Benchmark parity: pi runs unsandboxed, opencode runs with
# --dangerously-skip-permissions; dsh's default workspace-write policy asks
# for approval, which a one-shot headless run cannot answer.
export DSH_PERMISSION_MODE=danger-full-access
exec dsh --profile headless "$PROMPT"