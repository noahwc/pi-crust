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
  echo "ripgrep (rg) not found. pi's grep tool and pi-sandbox depend on it."
  echo "Install it first: brew install ripgrep"
  exit 1
}

# pi >= 0.80.8 required: pi-llama-cpp uses readStoredCredential, and several
# extensions import @earendil-works/pi-ai/compat; older pi builds lack one or
# both exports.
pi_version=$(pi --version)
min_pi_version="0.80.8"
if ! node -e '
const parse = (version) =>
  version.split(".", 3).map((part) => Number.parseInt(part, 10) || 0);
const current = parse(process.argv[1]);
const minimum = parse(process.argv[2]);
for (let i = 0; i < 3; i++) {
  if (current[i] === minimum[i]) continue;
  process.exit(current[i] > minimum[i] ? 0 : 1);
}
' "$pi_version" "$min_pi_version"; then
  echo "pi $pi_version is too old (< $min_pi_version). Upgrade first:"
  echo "  npm install -g --ignore-scripts @earendil-works/pi-coding-agent"
  exit 1
fi

# pi-tui must match the pi binary so extensions (zentui et al.) render with the
# same TUI build pi core bundles. Prefer the exact patch — identical to pi
# core's copy — and fall back to the newest patch on the same minor when pi
# shipped a version pi-tui skipped (e.g. pi 0.80.4 with no pi-tui 0.80.4).
pi_tui_pin="@earendil-works/pi-tui@${pi_version}"
if ! npm view "$pi_tui_pin" version >/dev/null 2>&1; then
  pi_minor="${pi_version%.*}"          # 0.80.3 -> 0.80
  pi_tui_pin="@earendil-works/pi-tui@~${pi_minor}.0"
  echo "==> pi-tui ${pi_version} not published; pinning ~${pi_minor}.0 (same minor as pi)"
fi
pi_tui_version="$(npm view "$pi_tui_pin" version | tail -n 1)"
pi_tui_pin="@earendil-works/pi-tui@$pi_tui_version"

# Exact version pins: the last stack verified end-to-end (boot + smoke test).
# Bump deliberately — re-verify, then update the pin. Pins plus the repo .npmrc
# min-release-age guard (applied to every `pi install` below) are the
# supply-chain controls.
packages=(
  # peer lib — must lead the install list so zentui@0.11+ (which peers
  # @earendil-works/pi-tui >=0.80) finds a matching pi-tui in the agent
  # npm dir. Without this, `pi install` resolves pi-tui from the existing
  # package-lock.json, which still pins whatever pi-tui a prior zentui
  # version pulled in (e.g. 0.74.2 from zentui 0.7.0) — silently breaking
  # rendering on pi 0.80+. Pinned to the installed pi binary via $pi_tui_pin
  # (resolved above) so the extension-loaded pi-tui always matches pi core's
  # own bundled renderer — a drifting hardcoded pin mixes two pi-tui builds in
  # one TUI process, the root of the "TUI feels broken" bugs.
  "$pi_tui_pin"

  # core (Claude Code parity)
  pi-mcp-adapter@2.11.0                 # MCP server support (41k/wk)
  pi-web-access@0.13.0                  # web search + URL fetch (29k/wk)
  @tintinweb/pi-subagents@0.14.2         # Task-style isolated subagents (27.5k/wk)
  pi-sandbox@0.6.0                       # OS-level sandboxing with interactive prompts (827/wk)
  @xaccefy/pi-xtodo@0.5.4               # simplified multi-step todo tracking (600/wk)
  pi-questions@0.3.4                # structured questionnaire UI for ask_user (600/wk)
  pi-memory@0.4.0                       # persistent memory
  pi-experiences@0.1.49                 # human-reviewed habit learning (behavioral layer alongside skills/memory)
  pi-stop@1.3.0                         # stop-loss tool for long-running/expensive tasks (432/wk)
  pi-render-cache@1.0.4                 # Stop pinning the CPU when streaming (90/wk)
  pi-loop-police@1.13.0                 # Stop model loops (1729/wk)

  # planning & review
  @narumitw/pi-plan-mode@0.24.0         # Codex-like read-only /plan (1.6k/wk)
  @narumitw/pi-goal@0.24.0              # /goal mode with goal_complete/goal_blocked tools (1.2k/wk)
  pi-slopchop@0.10.1                    # diff review with FIX/DISCUSS annotations (721/wk)

  # reliability & efficiency
  pi-lens@3.8.71                        # LSP/linter/type-check feedback loop (8.5k/wk)
  @ff-labs/pi-fff@0.10.1                # fuzzy file/content search (5.1k/wk)
  pi-llama-cpp@0.9.1                    # dynamic llama.cpp model discovery and switching (3.2k/wk)
  pi-opencode-go-cache@0.3.1            # prompt caching for OpenCode Go models — 24h retention, per-session keys (112/wk)
  pi-token-burden@0.6.5                 # token usage monitoring (460/mo)

  # workflow
  pi-btw@0.4.1                          # side questions without polluting history (2.2k/wk)
  pi-autoresearch@1.6.2                 # metric-driven experiment loops (1k/wk)
  pi-package-updater@0.1.1              # startup update notifier + /updates changelog pager

  # frontend & design (Figma Config 2026 additions)
  pi-agent-browser-native@0.2.71        # agent-browser as native tool for UI verification (2.1k/wk)
  atlas-vision-mcp@1.2.0                # screenshot vision bridge for text-only models (774/wk)
  @pi-stef/figma@0.3.4                  # Figma REST tools, compact design context (466/wk)

  # ui
  pi-zentui@0.12.0                      # Starship-style statusline + TUI polish (1.5k/wk)
)

script_dir=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$HOME/.pi/agent/npm"
# Supply-chain guard: make every `pi install` below honor THIS repo's .npmrc
# (min-release-age) instead of the user's global ~/.npmrc. pi runs npm from its
# own agent dir, so pointing npm_config_userconfig at the repo file is what makes
# the folder's setting win — cwd-independent, no global copy. npm translates
# min-release-age into a `before` cutoff, so only versions older than the window
# resolve (exact pins and transitive deps alike). Needs npm >= 11.12.
# Also drop any stale copy an earlier install left in the agent npm dir, which as
# a project-level config there would shadow this file.
rm -f "$HOME/.pi/agent/npm/.npmrc"

failed=()
for pkg in "${packages[@]}"; do
  echo "==> $pkg"
  npm_config_userconfig="$script_dir/.npmrc" pi install "npm:$pkg" || failed+=("$pkg")
done

# ── Pi runtime alignment ─────────────────────────────────────────────────────
# Some extensions still depend on older Pi releases or the pre-rename
# @mariozechner scope. Force all extension imports onto the active Pi runtime.
agent_npm_dir="$HOME/.pi/agent/npm"
PI_RUNTIME_VERSION="$pi_version" PI_TUI_VERSION="$pi_tui_version" \
  node - "$agent_npm_dir/package.json" "${packages[@]}" <<'NODE'
const fs = require("node:fs");

const packageJsonPath = process.argv[2];
const version = process.env.PI_RUNTIME_VERSION;
const tuiVersion = process.env.PI_TUI_VERSION;
const packageJson = JSON.parse(fs.readFileSync(packageJsonPath, "utf8"));

packageJson.dependencies ??= {};
packageJson.overrides ??= {};

for (const spec of process.argv.slice(3)) {
  const separator = spec.lastIndexOf("@");
  packageJson.dependencies[spec.slice(0, separator)] = spec.slice(separator + 1);
}

for (const name of [
  "@earendil-works/pi-agent-core",
  "@earendil-works/pi-ai",
  "@earendil-works/pi-coding-agent",
]) {
  packageJson.dependencies[name] = version;
  packageJson.overrides[name] = `$${name}`;
}
packageJson.dependencies["@earendil-works/pi-tui"] = tuiVersion;
packageJson.overrides["@earendil-works/pi-tui"] = "$@earendil-works/pi-tui";

packageJson.dependencies["@mariozechner/pi-ai"] =
  `npm:@earendil-works/pi-ai@${version}`;
packageJson.dependencies["@mariozechner/pi-coding-agent"] =
  `npm:@earendil-works/pi-coding-agent@${version}`;
packageJson.dependencies["@mariozechner/pi-tui"] =
  `npm:@earendil-works/pi-tui@${tuiVersion}`;

// Force patched releases that remain within their dependents' accepted ranges.
packageJson.overrides["fast-uri"] = "3.1.4";
packageJson.overrides["protobufjs"] = "7.6.5";

fs.writeFileSync(packageJsonPath, `${JSON.stringify(packageJson, null, 2)}\n`);
NODE

(
  cd "$agent_npm_dir"
  npm_config_userconfig="$script_dir/.npmrc" npm install
)

# Duplicate TUI/runtime packages create class and renderer identity mismatches.
# Removing nested copies makes Node resolve every import from the aligned root.
for scope in "@earendil-works" "@mariozechner"; do
  for package in pi-agent-core pi-ai pi-coding-agent pi-tui; do
    while IFS= read -r dup; do
      [ -n "$dup" ] || continue
      rm -rf "$dup"
      echo "==> Pi runtime: removed nested copy (${dup#"$agent_npm_dir/node_modules/"})"
    done < <(
      find "$agent_npm_dir/node_modules" -mindepth 3 -type d \
        -path "*/node_modules/$scope/$package" -prune -print 2>/dev/null
    )
  done
done

# Native modules (better-sqlite3 via pi-hermes-memory) must be rebuilt against
# the same Node ABI that pi actually runs under. pi may be installed under multiple
# nvm versions; we want the one that owns the most-recently-installed pi package.
# Strategy: find a node ≥24 (NMV 137) since that's what better-sqlite3 requires.
pi_node=""
for candidate in \
  "$HOME/.nvm/versions/node/v24.18.0/bin/node" \
  "$HOME/.nvm/versions/node/v24.0.0/bin/node" \
  "$(command -v node)"; do
  if [ -x "$candidate" ]; then
    nmv="$("$candidate" -e 'process.stdout.write(String(process.versions.modules))' 2>/dev/null)"
    if [ "${nmv:-0}" -ge 137 ] 2>/dev/null; then
      pi_node="$candidate"
      break
    fi
  fi
done
if [ -z "$pi_node" ]; then
  echo "WARNING: Could not find Node with NMV≥137 (Node 24+). Using PATH node — sqlite3 caching may fail."
  pi_node="node"
fi
echo "==> rebuilding native modules against $("$pi_node" --version) (NMV $("$pi_node" -e 'process.stdout.write(String(process.versions.modules))'))"
(cd "$HOME/.pi/agent/npm" && "$pi_node" "$(dirname "$pi_node")/npm" rebuild better-sqlite3 2>/dev/null \
  || "$pi_node" "$(command -v npm)" rebuild better-sqlite3) \
  || echo "WARNING: Failed to rebuild better-sqlite3. Caching may fail."

# ── LSP servers (pi-lens) ──────────────────────────────────────────────────
# pi-lens uses LSP servers (TypeScript/JSON/YAML) at runtime. Install under
# the same node as pi so the LSPs are discoverable via NVM_BIN without PATH
# gymnastics. Exact pins keep stale global helpers from silently lingering.
pi_npm="$(dirname "$pi_node")/npm"
[ ! -x "$pi_npm" ] && pi_npm="$(command -v npm)"
pi_prefix="$(cd "$(dirname "$pi_node")/.." && pwd)"

echo "==> synchronizing global binary dependencies for extensions (via $(basename "$pi_node"))"

_global_install() {
  local name="$1"
  local check="$2"
  local spec="$3"
  local package="${spec%@*}"
  local expected_version="${spec##*@}"
  local package_json="$pi_prefix/lib/node_modules/$package/package.json"
  local installed_version=""

  if [ -f "$package_json" ]; then
    installed_version="$("$pi_node" -p 'require(process.argv[1]).version' "$package_json")"
  fi

  if [ "$installed_version" = "$expected_version" ] && [ -x "$pi_prefix/bin/$check" ]; then
    echo "    $name: $expected_version already installed"
  else
    echo "    $name: installing $expected_version..."
    npm_config_prefix="$pi_prefix" \
      npm_config_userconfig="$script_dir/.npmrc" \
      "$pi_node" "$pi_npm" install -g "$spec" --silent
  fi
}

_global_install "typescript-language-server" "typescript-language-server" \
  "typescript-language-server@5.3.0"
_global_install "typescript" "tsc" \
  "typescript@7.0.2"
_global_install "vscode-json-language-server" "vscode-json-language-server" \
  "vscode-langservers-extracted@4.10.0"
_global_install "yaml-language-server" "yaml-language-server" \
  "yaml-language-server@1.24.0"
_global_install "qmd (pi-memory backend)" "qmd" \
  "@tobilu/qmd@2.5.3"

# ── config defaults: token efficiency ──────────────────────────────────────
echo "==> applying config defaults"

# (Deferred tool loading replaces hard-disabling heavy tools. The tool-manager
# extension below manages initial tool context footprint dynamically.)

# pi-sandbox: pi is sandboxed by default via macOS sandbox-exec, which uses
# allowRead as an OS-level hard allowlist — paths outside it get EACCES with
# no prompt (subprocesses can't prompt). git reads `~/.gitconfig` on every
# invocation, and reading pi's own docs needs `~/.nvm`. The default sandbox.json
# shipped by pi-sandbox sets `denyRead: ["/Users"]` with a narrow allowRead,
# which blocks both and silently aborts bash commands at the 120s timeout —
# leaving the session stuck on "Working..." with no visible error. Write a
# widened sandbox config that covers the paths the agent legitimately needs.
# Merge with any existing config so user grants survive re-runs.
node -e '
  const fs = require("fs");
  const p = process.argv[1];
  let c = {};
  try { c = JSON.parse(fs.readFileSync(p, "utf8")); } catch {}
  c.enabled ??= true;
  c.filesystem ??= {};
  // Baseline allowRead — the paths that routinely block agent bash/git work.
  // Keep any existing entries; append the missing defaults.
  c.filesystem.allowRead ??= [];
  const defaults = [
    ".", "~/.nvm", "~/.gitconfig", "~/.pi", "~/.config", "~/.local",
    "~/Library", "~/projects", "~/code",
    "/Applications/Google Chrome.app",
    "/System/Volumes/Data/Applications/Google Chrome.app",
  ];
  for (const d of defaults) {
    if (!c.filesystem.allowRead.includes(d)) c.filesystem.allowRead.push(d);
  }
  // Empty denyRead: the default "/Users" block is what makes git abort.
  // pi-sandbox prompt-on-unknown-path behaviour already covers the safety case.
  if (!c.filesystem.denyRead || c.filesystem.denyRead.length === 0) {
    c.filesystem.denyRead = [];
  } else {
    // Drop the broad "/Users" entry that blocks everything by default.
    c.filesystem.denyRead = c.filesystem.denyRead.filter(e => e !== "/Users");
  }
  c.filesystem.allowWrite ??= [".", "/tmp", "~/.pi"];
  c.filesystem.denyWrite ??= [".env", ".env.*", "*.pem", "*.key"];
  fs.writeFileSync(p, JSON.stringify(c, null, 2) + "\n");
' "$HOME/.pi/agent/sandbox.json"
echo "    pi-sandbox: widened allowRead (nvm, gitconfig, pi, home dirs) — git unblocked"

# ── Stale file cleanup ──────────────────────────────────────────────────────
# Remove extensions/configs from packages pi-crust no longer ships. Idempotent
# so re-running install.sh after a stack change leaves no orphaned loaders
# (pi loads every .ts in ~/.pi/agent/extensions/ at boot, so leftovers keep
# running even after the npm package is uninstalled).
cleanup_paths=(
  "$HOME/.pi/agent/extensions/rtk.ts"                       # vendored rtk hook (pre-0.9 stack)
  "$HOME/.pi/agent/extensions/pi-rtk-optimizer"              # rtk-optimizer runtime config dir
  "$HOME/.pi/agent/npm/node_modules/pi-rtk-optimizer"        # rtk-optimizer package
  "$HOME/.pi/agent/npm/node_modules/@xynogen/pix-ask"      # pi-hypa package
  "$HOME/.pi/agent/npm/node_modules/@hypabolic/pi-hypa"      # pi-hypa package
  "$HOME/.pi/agent/npm/node_modules/@gotgenes/pi-permission-system" # permission-system package
  "$HOME/.pi/agent/npm/node_modules/@isr4el-silv4/loop-guard" # loop-guard package
  "$HOME/.pi/agent/npm/node_modules/pi-shazam"               # pi-shazam package (replaced by pi-lens)
  "$HOME/.pi/agent/npm/node_modules/pi-hermes-memory"        # pi-hermes-memory package (replaced by pi-memory)
  "$HOME/.pi/agent/npm/node_modules/pi-chrono"               # pi-chrono package
)
for path in "${cleanup_paths[@]}"; do
  if [ -e "$path" ]; then
    rm -rf "$path"
    echo "    cleanup: removed stale $(basename "$path")"
  fi
done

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

# llama.cpp: pi-llama-cpp discovers models dynamically from the configured
# server on every pi boot. Keep an existing user/project override; otherwise
# use pi-crust's expected local port instead of the package's 8080 default.
llama_server_url=$(node -e '
  const fs = require("fs");
  const p = process.argv[1];
  let s = {};
  try { s = JSON.parse(fs.readFileSync(p, "utf8")); } catch {}
  s.llamaServerUrl ??= "http://127.0.0.1:8010";
  fs.writeFileSync(p, JSON.stringify(s, null, 2) + "\n");
  process.stdout.write(String(s.llamaServerUrl));
' "$HOME/.pi/agent/settings.json")
echo "    llama.cpp: dynamic discovery configured at $llama_server_url"

# Local models: oMLX (jundot/omlx, OpenAI-compatible MLX server). Dynamic
# discovery: extensions/omlx.ts fetches /v1/models on every pi boot and
# registers the provider — new models appear without config edits. Opt-in:
# does nothing unless OMLX_URL is set. Zero always-on context cost (no tools).
mkdir -p "$HOME/.pi/agent/extensions"
cp "$script_dir/extensions/omlx.ts" "$HOME/.pi/agent/extensions/omlx.ts"
cp "$script_dir/extensions/tool-manager.ts" "$HOME/.pi/agent/extensions/tool-manager.ts"
echo "    tool-manager: deferred tool loading installed (manages active tools on session start)"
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
echo "    omlx: dynamic model discovery extension installed"

# The extension is a silent no-op when OMLX_URL is unset — the #1 reason "no
# omlx models show up". So if the user already exported OMLX_URL, or an omlx
# server answers on the default endpoint, persist the export to their shell
# profile (idempotent) so discovery just works on the next boot. Otherwise
# print the tip. The export stays a no-op whenever the server is down.
omlx_url="${OMLX_URL:-http://127.0.0.1:8090}"
case "$(basename "${SHELL:-zsh}")" in
  zsh)  omlx_profile="$HOME/.zshenv" ;;       # read by every zsh context, like pi's other env vars
  bash) omlx_profile="$HOME/.bash_profile" ;;
  *)    omlx_profile="$HOME/.profile" ;;
esac

omlx_reachable=0
if command -v curl >/dev/null 2>&1 \
   && curl -fsS --max-time 2 "$omlx_url/v1/models" >/dev/null 2>&1; then
  omlx_reachable=1
fi

if [ -n "${OMLX_URL:-}" ] || [ "$omlx_reachable" = "1" ]; then
  if grep -qsE '^[[:space:]]*export[[:space:]]+OMLX_URL=' "$omlx_profile"; then
    echo "    omlx: OMLX_URL already exported in $omlx_profile — left as-is"
  else
    {
      printf '\n# oMLX local model discovery (pi-crust). Silent no-op when the server is down.\n'
      printf 'export OMLX_URL=%s\n' "$omlx_url"
    } >> "$omlx_profile"
    echo "    omlx: exported OMLX_URL=$omlx_url in $omlx_profile ($([ "$omlx_reachable" = 1 ] && echo 'server detected' || echo 'from env'))"
    echo "          open a new shell or 'source $omlx_profile' to pick it up"
  fi
else
  echo "    omlx: no server on $omlx_url — add 'export OMLX_URL=<url>' to $omlx_profile to enable"
fi

# ── Vendored extensions from little-coder (Apache-2.0) ───────────────────────
# Fetched directly from the upstream repo rather than npm. They harden small
# local models (Qwen 27B etc.) against context overflow, malformed calls, and
# repeated/hallucinated turns. Not tracked by /updates — refresh with
# LC_REF=main ./install.sh or bump the pinned tag.
#
# OFF by default: these interceptors inject "harness intervention" messages and
# the context-watchdog can wedge a live session on mid-run compaction (upstream
# oh-my-pi#4786) — behaviour that only pays off when driving small local models.
# Enable with PI_CRUST_LOCAL_HARDENING=1 ./install.sh. When disabled we also
# remove any previously-vendored copies, since pi auto-loads every extensions/
# subdir at boot and a stale interceptor would keep firing and can break the TUI.
lc_ext_dir="$HOME/.pi/agent/extensions"
lc_dirs=(_shared read-guard output-parser quality-monitor context-watchdog)
if [ "${PI_CRUST_LOCAL_HARDENING:-0}" = "1" ]; then
LC_REF="${LC_REF:-v1.11.0}"
lc_base="https://raw.githubusercontent.com/itayinbarr/little-coder/${LC_REF}/.pi/extensions"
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
else
  lc_removed=0
  for d in "${lc_dirs[@]}"; do
    if [ -e "$lc_ext_dir/$d" ]; then rm -rf "$lc_ext_dir/$d"; lc_removed=1; fi
  done
  if [ "$lc_removed" = "1" ]; then
    echo "    little-coder: removed vendored interceptors (set PI_CRUST_LOCAL_HARDENING=1 to re-enable)"
  else
    echo "    little-coder: skipped (set PI_CRUST_LOCAL_HARDENING=1 to enable for small local models)"
  fi
fi

# auditor: read-only review subagent (Terminal-Bench lesson: fewer tools =
# sharper tool selection; no bash/edit/write = safe on untrusted diffs).
# Created only if absent so local edits survive re-runs.
mkdir -p "$HOME/.pi/agent/agents/pi-crust"
if [ ! -f "$HOME/.pi/agent/agents/pi-crust/auditor.md" ]; then
  cat > "$HOME/.pi/agent/agents/pi-crust/auditor.md" <<'EOF'
---
name: auditor
description: Read-only code reviewer for large PRs, diffs, and codebase audits. Cannot modify files or run commands — safe on untrusted changes. Reports findings with file/line citations.
tools: read, grep, find, ls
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
    let s = {};
    try { s = JSON.parse(fs.readFileSync(p, "utf8")); } catch {}
    s.skills ??= [];
    if (!s.skills.includes("~/.claude/skills")) s.skills.push("~/.claude/skills");
    fs.writeFileSync(p, JSON.stringify(s, null, 2) + "\n");
  ' "$HOME/.pi/agent/settings.json"
  echo "    claude shim: ~/.claude/skills added to pi skills paths"
fi

# agents: @tintinweb/pi-subagents reads ~/.pi/agent/agents/**/*.md with the same
# name/description/tools/model frontmatter as Claude. Note: this extension rejects
# symlinks at every layer for security, so we copy rather than symlink agent files.
# Re-running install.sh refreshes the copies.
if [ -d "$HOME/.claude/agents" ]; then
  mkdir -p "$HOME/.pi/agent/agents/claude"
  find "$HOME/.claude/agents" -maxdepth 1 -name '*.md' \
    -exec cp -f {} "$HOME/.pi/agent/agents/claude/" \;
  echo "    claude shim: ~/.claude/agents/*.md copied into ~/.pi/agent/agents/claude/"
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
  echo "Check the npm error above (network, registry, or bad pin)."
fi
echo "Done. $(( ${#packages[@]} - ${#failed[@]} ))/${#packages[@]} packages installed."
echo ""
echo "Tip: add 'export PI_CACHE_RETENTION=long' to your shell profile to maximize"
echo "prompt caching efficiency across long sessions. Run 'pi' to start."
