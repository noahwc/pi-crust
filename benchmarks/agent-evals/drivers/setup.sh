#!/usr/bin/env bash
# setup.sh — post-restart setup: latest versions, crust installs, harness
# provider config, gold installs, token env. Run with the sandbox DISABLED
# (sandbox.json already has enabled:false for this task; restored after).
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PI_AUTH="$HOME/.pi/agent/auth.json"

echo "== [1/8] versions: pi update + dsh + opencode"

pi update 2>&1 | tail -3 || echo "pi update failed (continuing)"
npm install -g @deepseek-ai/dsh@latest 2>&1 | tail -2
brew upgrade opencode 2>&1 | tail -2 || true

echo "installed: pi $(pi --version 2>/dev/null | head -1) | dsh $(npm ls -g @deepseek-ai/dsh 2>/dev/null | grep -o '@deepseek-ai/dsh@[^ ]*') | opencode $(opencode --version 2>/dev/null | head -1)"

echo "== [2/8] latest crust repos (git pull)"
for r in pi-crust opencode-crust; do
  git -C "$HOME/code/$r" pull --ff-only 2>&1 | tail -2 || echo "git pull $r failed (continuing)"
done
# dsh-crust has no remote (local-only repo) — HEAD is the latest by definition.
git -C "$HOME/code/dsh-crust" log --oneline -1

echo "== [3/8] re-apply crust installs"
"$HOME/code/pi-crust/install.sh" 2>&1 | tail -3 || echo "pi-crust install.sh failed"
"$HOME/code/opencode-crust/install.sh" 2>&1 | tail -3 || echo "opencode-crust install.sh failed"

echo "== [4/8] dsh profile + dsh-crust bundle"
dsh --profile headless --dump-default-config >/dev/null 2>&1 || echo "(profile materialize — may warn on first run)"
dsh plugin --profile headless add "$HOME/code/dsh-crust" 2>&1 | tail -2 || echo "dsh plugin add failed (may already be added)"
# Home-layer user patch: opencode-go route via dsh-llm-pi-ai + default model.
DSH_PATCH="$HOME/.dsh/cordis.patch.yml"
if [ ! -f "$DSH_PATCH" ] || ! grep -q "dsh-llm-pi-ai" "$DSH_PATCH" 2>/dev/null; then
  cat >>"$DSH_PATCH" <<'YAML'

# ---- agent-evals bench: opencode-go route + default model (added by setup.sh) ----
- id: llm-pi-ai
  name: '@deepseek-ai/dsh-llm-pi-ai'
  config:
    providers:
      opencode-go:
        apiKeyEnv: OPENCODE_GO_API_KEY
- id: agent-default-model
  config:
    provider: opencode-go
    model: deepseek-v4-flash
YAML
  echo "appended opencode-go provider to $DSH_PATCH"
fi
export DSH_TELEMETRY_DISABLED=1
dsh --profile headless --dump-config 2>&1 | grep -E "pi-ai|opencode-go|deepseek-v4-flash|dsh-crust" | head -10 || true

echo "== [5/8] opencode cleanup: stale server + token"
# kill any opencode server holding the db (stale daemon from earlier session)
for pid in $(lsof -t ~/.local/share/opencode/opencode.db 2>/dev/null); do
  echo "killing stale opencode pid $pid"
  kill "$pid" 2>/dev/null || true
done
sleep 1
# point opencode's opencode-go key at the pi token (keep a backup)
AUTH="$HOME/.local/share/opencode/auth.json"
if [ -f "$AUTH" ]; then cp "$AUTH" "$AUTH.bak-bench" 2>/dev/null || true; fi
node - "$AUTH" "$PI_AUTH" <<'EOF'
const fs = require("fs");
const [auth, piAuth] = process.argv.slice(2);
try {
  const a = JSON.parse(fs.readFileSync(auth, "utf8"));
  const p = JSON.parse(fs.readFileSync(piAuth, "utf8"));
  if (p["opencode-go"]?.key) { a["opencode-go"] = { type: "api", key: p["opencode-go"].key }; fs.writeFileSync(auth, JSON.stringify(a, null, 2)); console.log("opencode opencode-go key <- pi token"); }
  else console.log("no pi opencode-go key found; leaving opencode auth as-is");
} catch (e) { console.log("auth update skipped:", e.message); }
EOF

echo "== [6/8] token env file (never committed)"
if [ ! -f "$ROOT/.env" ]; then
  node - "$ROOT/.env" "$PI_AUTH" <<'EOF'
const fs = require("fs");
const [envPath, piAuth] = process.argv.slice(2);
try {
  const p = JSON.parse(fs.readFileSync(piAuth, "utf8"));
  const key = p["opencode-go"]?.key;
  if (!key) throw new Error("no opencode-go key in pi auth");
  fs.writeFileSync(envPath, `OPENCODE_GO_API_KEY=${key}\nDSH_TELEMETRY_DISABLED=1\n`);
  console.log("wrote " + envPath);
} catch (e) { console.log("env write skipped:", e.message); }
EOF
fi

echo "== [7/8] gold installs: scaffold node_modules + gate playwright-core"
(cd "$ROOT/scaffold" && npm install 2>&1 | tail -2)
mkdir -p "$ROOT/gate/node_modules"
(cd "$ROOT/gate" && npm install --no-save playwright-core 2>&1 | tail -2)

echo "== [8/8] smoke: one trial per harness to lock invocation + token parsing"
export TRIAL_TIMEOUT="${TRIAL_TIMEOUT:-1800}"
for h in pi opencode dsh; do
  echo "--- smoke $h"
  "$ROOT/drivers/run-trial.sh" "$h" 0 2>&1 | tail -4
  "$ROOT/drivers/extract-tokens.sh" "$h" "$ROOT/results/$h/run0" 2>&1 | tail -3 || true
done

echo
echo "setup done. Review smoke results, fix extract-tokens.sh if needed, then run:"
echo "  for h in pi opencode dsh; do for r in 1 2 3 4 5; do drivers/run-trial.sh \$h \$r; done; done"
echo "  drivers/collect.sh"
echo "(run-all.sh does the same loop + collect)"
