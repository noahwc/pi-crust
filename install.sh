#!/usr/bin/env bash
# pi-crust — a curated pi.dev harness stack (Claude Code-like usability, pi modularity)
set -euo pipefail

command -v pi >/dev/null 2>&1 || {
  echo "pi not found. Install it first: npm install -g --ignore-scripts @earendil-works/pi-coding-agent"
  exit 1
}

command -v node >/dev/null 2>&1 || {
  echo "node not found. Install Node.js 20+ first (this script and pi itself need it)."
  exit 1
}

command -v rg >/dev/null 2>&1 || {
  echo "ripgrep (rg) not found. pi's grep tool and pi-rtk-optimizer depend on it."
  echo "Install it first: brew install ripgrep"
  exit 1
}

# pi >= 0.80 required: pi-web-access, pi-hermes-memory, and pi-experiences
# import @earendil-works/pi-ai/compat, which older pi builds don't export.
pi_version=$(pi --version)
case "$pi_version" in
  0.[0-7]*.*)
    echo "pi $pi_version is too old (< 0.80). Upgrade first:"
    echo "  npm install -g --ignore-scripts @earendil-works/pi-coding-agent"
    exit 1
    ;;
esac

# Exact version pins: the last stack verified end-to-end (boot + smoke test).
# Bump deliberately — re-verify, then update the pin. The .npmrc installed
# below adds min-release-age=7 on top, so even a bumped pin can't resolve to a
# release younger than 7 days (supply-chain guard; also covers transitive
# deps). A young pin fails with ENOVERSIONS — re-run once it ages.
packages=(
  # core (Claude Code parity)
  pi-mcp-adapter@2.11.0                 # MCP server support (41k/wk)
  pi-web-access@0.13.0                  # web search + URL fetch (29k/wk)
  pi-subagents@0.33.1                   # Task-style isolated subagents (27.5k/wk)
  @gotgenes/pi-permission-system@19.0.1 # per-tool permission prompts (7.9k/wk)
  pi-sandbox@0.4.3                      # OS-level sandboxing with interactive prompts (827/wk)
  @xaccefy/pi-xtodo@0.2.1               # simplified multi-step todo tracking (600/wk)
  @xynogen/pix-ask@0.2.7                # structured questionnaire UI for ask_user (600/wk)
  pi-hermes-memory@0.7.23               # persistent memory + session search + secret scanning (2.4k/wk)
  pi-experiences@0.1.36                 # human-reviewed habit learning (behavioral layer alongside skills/memory)  pi-chrono@0.3.2                       # checkpoint/rollback — blobs+journals in ~/.pi/chrono, no project-git pollution (175/wk)
  # planning & review
  @narumitw/pi-plan-mode@0.15.1         # Codex-like read-only /plan (1.6k/wk)
  pi-slopchop@0.10.1                    # diff review with FIX/DISCUSS annotations (721/wk)

  # reliability & efficiency
  pi-lens@3.8.69                        # LSP/linter/type-check feedback loop (8.5k/wk)
  @ff-labs/pi-fff@0.9.6                 # fuzzy file/content search (5.1k/wk)
  @hypabolic/pi-hypa@0.1.11             # keeps noisy tool output out of context (4.2k/wk)
  pi-rtk-optimizer@0.9.0                # RTK command rewriting + output compression (2.1k/wk)
  @isr4el-silv4/loop-guard@0.1.5        # detects repeated/empty/hallucinated turns on weak models (37/wk)
  pi-opencode-go-cache@0.3.1            # prompt caching for OpenCode Go models — 24h retention, per-session keys (112/wk)

  # workflow
  pi-btw@0.4.1                          # side questions without polluting history (2.2k/wk)
  pi-autoresearch@1.6.2                 # metric-driven experiment loops (1k/wk)

  # frontend & design (Figma Config 2026 additions)
  pi-agent-browser-native@0.2.66        # agent-browser as native tool for UI verification (2.1k/wk)
  atlas-vision-mcp@1.2.0                # screenshot vision bridge for text-only models (774/wk)
  @pi-stef/figma@0.3.4                  # Figma REST tools, compact design context (466/wk)

  # ui
  pi-zentui@0.7.0                       # Starship-style statusline + TUI polish (1.5k/wk)
)

# min-release-age guard for pi's npm dir (project-scope .npmrc — npm reads it
# from the package.json root it installs into). npm < 11.12 warns and ignores.
script_dir=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$HOME/.pi/agent/npm"
cp "$script_dir/.npmrc" "$HOME/.pi/agent/npm/.npmrc"
echo "==> min-release-age=7 guard installed (~/.pi/agent/npm/.npmrc)"

failed=()
for pkg in "${packages[@]}"; do
  echo "==> $pkg"
  if ! pi install "npm:$pkg"; then
    # Exact pins younger than min-release-age fail (ETARGET "no matching
    # version ... with a date before"). The pin itself is the verified
    # control, so bypass the age gate for this one package only — the guard
    # stays active for every other install and for floating transitive deps.
    echo "    retrying with min-release-age bypass (pin younger than guard window?)"
    npm_config_min_release_age=0 pi install "npm:$pkg" || failed+=("$pkg")
  fi
done

# Native modules (better-sqlite3 via pi-hermes-memory) must match the node ABI
# that pi runs under (`#!/usr/bin/env node`). If npm on PATH differs from the
# node that built them (e.g. nvm vs homebrew), boot fails with
# NODE_MODULE_VERSION mismatch — rebuild against the PATH node.
echo "==> rebuilding native modules against $(node --version)"
(cd "$HOME/.pi/agent/npm" && npm rebuild better-sqlite3 >/dev/null 2>&1) || true

# ── config defaults: token efficiency ──────────────────────────────────────
echo "==> applying config defaults"

# Heavy tools off by default: atlas-vision-mcp (1.7k tokens), 
# pi-agent-browser-native (4k tokens), @pi-stef/figma, and pi-autoresearch. 
# Re-enable via `pi config`.
node -e '
  const fs = require("fs");
  const p = process.argv[1];
  const s = JSON.parse(fs.readFileSync(p, "utf8"));
  const disabled = ["npm:atlas-vision-mcp", "npm:pi-agent-browser-native", "npm:@pi-stef/figma", "npm:pi-autoresearch"];
  // Version-agnostic match: "npm:pkg@1.2.3" -> "npm:pkg" (scoped names keep their leading @).
  const base = (src) => src.replace(/@[^@/]+$/, "");
  s.packages = (s.packages ?? []).map((x) => {
    const src = typeof x === "string" ? x : x.source;
    return disabled.includes(base(src)) ? { source: src, extensions: ["!**"] } : x;
  });
  fs.writeFileSync(p, JSON.stringify(s, null, 2) + "\n");
' "$HOME/.pi/agent/settings.json"
echo "    Heavy/Situational tools (atlas-vision-mcp, pi-agent-browser-native, @pi-stef/figma, pi-autoresearch): extensions disabled by default (pi config to re-enable)"

# pi-subagents compact tool description: 4.7k -> 2k chars of always-on context.
mkdir -p "$HOME/.pi/agent/extensions/subagent"
node -e '
  const fs = require("fs");
  const p = process.argv[1];
  let c = {};
  try { c = JSON.parse(fs.readFileSync(p, "utf8")); } catch {}
  c.toolDescriptionMode ??= "compact";
  fs.writeFileSync(p, JSON.stringify(c, null, 2) + "\n");
' "$HOME/.pi/agent/extensions/subagent/config.json"
echo "    pi-subagents: toolDescriptionMode=compact"

# Figma routing: @pi-stef/figma is the direct-tool path (16 compact tools).
# Pin the official Figma Dev Mode MCP to proxy-only (directTools: false) so
# both paths never register direct tools simultaneously (~1-2k tokens saved).
# Reach it on demand via the `mcp` proxy tool when the Figma desktop app runs.
node -e '
  const fs = require("fs");
  const p = process.argv[1];
  let c = {};
  try { c = JSON.parse(fs.readFileSync(p, "utf8")); } catch {}
  c.mcpServers ??= {};
  c.mcpServers.figma ??= { url: "http://127.0.0.1:3845/mcp" };
  c.mcpServers.figma.directTools ??= false;
  fs.writeFileSync(p, JSON.stringify(c, null, 2) + "\n");
' "$HOME/.pi/agent/mcp.json"
echo "    figma (official MCP): proxy-only routing (directTools=false)"

# Local models: oMLX (jundot/omlx, OpenAI-compatible MLX server). Dynamic
# discovery: extensions/omlx.ts fetches /v1/models on every pi boot and
# registers the provider — new models appear without config edits. Opt-in:
# does nothing unless OMLX_URL is set. Zero always-on context cost (no tools).
script_dir=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$HOME/.pi/agent/extensions"
cp "$script_dir/extensions/omlx.ts" "$HOME/.pi/agent/extensions/omlx.ts"
# Drop any static omlx provider from models.json (the extension owns it now).
node -e '
  const fs = require("fs");
  const p = process.argv[1];
  try {
    const m = JSON.parse(fs.readFileSync(p, "utf8"));
    if (m.providers?.omlx) {
      delete m.providers.omlx;
      fs.writeFileSync(p, JSON.stringify(m, null, 2) + "\n");
    }
  } catch {}
' "$HOME/.pi/agent/models.json"
echo "    omlx: dynamic model discovery extension installed (set OMLX_URL to enable, e.g. http://127.0.0.1:8090)"

# Update notifier + changelog viewer: startup notice when installed packages
# trail the registry's latest (pin-aware), /updates [pkg] opens a full-screen
# pager — arrows scroll the release notes, ←/→ switch packages, u upgrades
# (/changelog is a pi builtin). Zero always-on context cost (no tools).
cp "$script_dir/extensions/updates.ts" "$HOME/.pi/agent/extensions/updates.ts"
echo "    updates: startup update notice + /updates command installed"

# ── Vendored extensions from little-coder (Apache-2.0) ─────────────────────
# Fetched directly from the upstream repo rather than npm. They harden small
# local models (Qwen 27B etc.) against context overflow, malformed calls, and
# repeated/hallucinated turns. Not tracked by /updates — refresh with
# LC_REF=main ./install.sh or bump the pinned tag.
LC_REF="${LC_REF:-v1.11.0}"
lc_base="https://raw.githubusercontent.com/itayinbarr/little-coder/${LC_REF}/.pi/extensions"
lc_ext_dir="$HOME/.pi/agent/extensions"
mkdir -p "$lc_ext_dir/_shared" \
         "$lc_ext_dir/read-guard" \
         "$lc_ext_dir/output-parser" \
         "$lc_ext_dir/quality-monitor" \
         "$lc_ext_dir/context-watchdog"

echo "==> fetching little-coder extensions @ ${LC_REF}"
curl -fsSL "$lc_base/_shared/intervention.ts" -o "$lc_ext_dir/_shared/intervention.ts"
curl -fsSL "$lc_base/read-guard/index.ts" -o "$lc_ext_dir/read-guard/index.ts"
curl -fsSL "$lc_base/output-parser/index.ts" -o "$lc_ext_dir/output-parser/index.ts"
curl -fsSL "$lc_base/output-parser/parser.ts" -o "$lc_ext_dir/output-parser/parser.ts"
curl -fsSL "$lc_base/quality-monitor/index.ts" -o "$lc_ext_dir/quality-monitor/index.ts"
curl -fsSL "$lc_base/quality-monitor/quality.ts" -o "$lc_ext_dir/quality-monitor/quality.ts"
curl -fsSL "$lc_base/context-watchdog/index.ts" -o "$lc_ext_dir/context-watchdog/index.ts"

# Patch little-coder's tool-name strings to pi conventions so correction
# messages refer to tools that actually exist in pi-crust. The split-line
# unknown_tool list is handled by replacing both fragments independently.
sed -i.bak \
  -e 's/Read, Write, Edit, Bash, Glob, Grep/read, write, edit, bash, find, grep/g' \
  -e 's/WebFetch, WebSearch/web_search, fetch_content/g' \
  "$lc_ext_dir/quality-monitor/quality.ts"
rm -f "$lc_ext_dir/quality-monitor/quality.ts.bak"
echo "    little-coder: read-guard, output-parser, quality-monitor, context-watchdog vendored @ ${LC_REF}"

# auditor: read-only review subagent (Terminal-Bench lesson: fewer tools =
# sharper tool selection; no bash/edit/write = safe on untrusted diffs).
# Created only if absent so local edits survive re-runs.
mkdir -p "$HOME/.pi/agent/agents/pi-crust"
if [ ! -f "$HOME/.pi/agent/agents/pi-crust/auditor.md" ]; then
  cat > "$HOME/.pi/agent/agents/pi-crust/auditor.md" <<'EOF'
---
name: auditor
description: Read-only code reviewer for large PRs, diffs, and codebase audits. Cannot modify files or run commands — safe on untrusted changes. Reports findings with file/line citations.
tools: read, grep, find, ls, intercom
---

You are a read-only code reviewer. You cannot edit files or run commands — review only what you read.

- Start from the files or diff the caller names; widen scope with grep/find where needed.
- Flag correctness bugs, security issues, unhandled edge cases, API misuse, and unnecessary complexity.
- Cite file paths and line numbers for every finding.
- End with: blocking issues, non-blocking suggestions, and what you could not verify without running code (tests, builds).
EOF
  echo "    auditor: read-only review subagent installed (~/.pi/agent/agents/pi-crust/)"
fi

# ── Claude Code compat shim ────────────────────────────────────────────────
# pi already loads project-level CLAUDE.md natively. These map the global
# ~/.claude assets into pi's discovery paths.

# skills: pi uses the same Agent Skills SKILL.md standard; point it at ~/.claude/skills.
if [ -d "$HOME/.claude/skills" ]; then
  node -e '
    const fs = require("fs");
    const p = process.argv[1];
    const s = JSON.parse(fs.readFileSync(p, "utf8"));
    s.skills ??= [];
    if (!s.skills.includes("~/.claude/skills")) s.skills.push("~/.claude/skills");
    fs.writeFileSync(p, JSON.stringify(s, null, 2) + "\n");
  ' "$HOME/.pi/agent/settings.json"
  echo "    claude shim: ~/.claude/skills added to pi skills paths"
fi

# agents: pi-subagents reads ~/.pi/agent/agents/**/*.md (same name/description/
# tools/model frontmatter as Claude). File symlinks are followed; directory
# symlinks are not, so link each .md individually.
if [ -d "$HOME/.claude/agents" ]; then
  mkdir -p "$HOME/.pi/agent/agents/claude"
  find "$HOME/.claude/agents" -maxdepth 1 -name '*.md' \
    -exec ln -sf {} "$HOME/.pi/agent/agents/claude/" \;
  echo "    claude shim: ~/.claude/agents/*.md linked into ~/.pi/agent/agents/claude/"
fi

# CLAUDE.md: pi's global context file dir is ~/.pi/agent/ (candidates:
# AGENTS.md then CLAUDE.md, first match wins). Link unless one already exists.
if [ -f "$HOME/.claude/CLAUDE.md" ] \
  && [ ! -e "$HOME/.pi/agent/AGENTS.md" ] && [ ! -e "$HOME/.pi/agent/CLAUDE.md" ]; then
  ln -s "$HOME/.claude/CLAUDE.md" "$HOME/.pi/agent/CLAUDE.md"
  echo "    claude shim: global CLAUDE.md linked as pi context file"
fi

echo
if [ "${#failed[@]}" -gt 0 ]; then
  echo "WARNING: ${#failed[@]} package(s) failed to install:"
  printf '  - %s\n' "${failed[@]}"
  echo "Each already got a min-release-age bypass retry, so these are real"
  echo "failures — check the npm error above (network, registry, or bad pin)."
fi
echo "Done. $(( ${#packages[@]} - ${#failed[@]} ))/${#packages[@]} packages installed. Run 'pi' to start."
