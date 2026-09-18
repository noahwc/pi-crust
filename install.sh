#!/usr/bin/env bash
# shellcheck disable=SC2250,SC2292,SC2312
# pi-crust — a curated pi.dev harness stack (Claude Code-like usability, pi modularity)
set -euo pipefail
PI_CRUST_VERSION="0.5.0" # bump per release; see CHANGELOG.md

# ── helpers ───────────────────────────────────────────────────────────────
# require_cmd <name> <hint>: fail fast when a required binary is missing.
require_cmd() {
	local name="$1" hint="${2:-}"
	if ! command -v "$name" >/dev/null 2>&1; then
		echo "missing required command: $name" >&2
		[ -n "$hint" ] && echo "$hint" >&2
		exit 1
	fi
}

# json_merge <file> <js-body>: read <file> as JSON ({} when absent), run <js-body>
# with `c` bound to the parsed object, write back 2-space-indented with a trailing
# newline. Every pi-crust config default uses this idempotent-merge pattern — `??=`
# keeps a manual tweak on re-run. The read/parse/write boilerplate lives here;
# call sites state only the merge.
json_merge() {
	local file="$1" body="$2"
	node -e '
		const fs = require("fs");
		const p = process.argv[1];
		let c = {};
		try { c = JSON.parse(fs.readFileSync(p, "utf8")); } catch {}
		'"$body"'
		fs.writeFileSync(p, JSON.stringify(c, null, 2) + "\n");
	' "$file"
}

# shell_export <profile> <key> <value> <comment>: append `export KEY=VALUE` to
# <profile> unless KEY is already exported there (idempotent re-runs).
shell_export() {
	local profile="$1" key="$2" value="$3" comment="$4"
	if grep -qsE "^[[:space:]]*export[[:space:]]+${key}=" "$profile"; then
		echo "    ${key}: already exported in $profile — left as-is"
	else
		{
			printf '\n# %s\n' "$comment"
			printf 'export %s=%s\n' "$key" "$value"
		} >>"$profile"
		echo "    ${key}: exported ${key}=${value} in $profile"
	fi
}

require_cmd pi "install it first: npm install -g --ignore-scripts @earendil-works/pi-coding-agent"
require_cmd node "install Node.js 20+ first (this script and pi itself need it)"
require_cmd rg "install it first: brew install ripgrep (pi's grep tool and pi-sandbox depend on it)"

# pi >= 0.84.3 required: the stack is verified against pi 0.84.3 (TypeBox 1.3.7
# runtime; native llama.cpp /llama router support landed in 0.81, which the
# LLAMA_BASE_URL export below relies on). Older pi lacks those exports.
pi_version=$(pi --version)
min_pi_version="0.84.3"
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
	pi_minor="${pi_version%.*}" # 0.80.3 -> 0.80
	pi_tui_pin="@earendil-works/pi-tui@~${pi_minor}.0"
	echo "==> pi-tui ${pi_version} not published; pinning ~${pi_minor}.0 (same minor as pi)"
fi
pi_tui_version="$(npm view "$pi_tui_pin" version | tail -n 1)"
pi_tui_pin="@earendil-works/pi-tui@$pi_tui_version"

# Exact version pins: the last stack verified end-to-end (boot + smoke test).
# Bump deliberately — re-verify, then update the pin. Exact pinning is the
# supply-chain control — the repo .npmrc's min-release-age guard was removed
# (2026-07-29); it blocked valid freshly-published pins. See .npmrc.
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
	pi-mcp-adapter@2.27.0  # MCP server support (41k/wk)
	pi-web-access@0.25.0   # web search + URL fetch + video/GitHub/PDF (29k/wk); config in ~/.pi/web-search.json (see below)
	pi-web-providers@3.5.1 # async deep research only (web_research) — mapped below; no web_search/web_contents to avoid clashing with pi-web-access (395/wk)
	pi-subagents@0.56.0    # task-style isolated subagents — official pi.dev package, 9 builtin agents (27.5k/wk)
	pi-sandbox@0.6.5       # OS-level sandboxing with interactive prompts (827/wk)
	# @xaccefy/pi-xtodo@0.9.4                  # simplified multi-step todo tracking (600/wk) — DISABLED 2026-08-27 (user: rarely used; todo tool removed from surface)
	@juicesharp/rpiv-ask-user-question@2.7.1 # structured questionnaire UI for ask_user — typed options instead of free-form (43.6k/wk); replaced stale pi-questions (20/wk, no publish since 2026-05)
	pi-memory@0.4.2                          # persistent memory
	pi-experiences@0.1.63                    # human-reviewed habit learning (behavioral layer alongside skills/memory)
	pi-stop@1.3.0                            # stop-loss tool for long-running/expensive tasks (432/wk)
	pi-render-cache@1.2.0                    # Stop pinning the CPU when streaming (90/wk)
	pi-loop-police@1.14.1                    # Stop model loops (1729/wk)

	# planning & review
	# @narumitw/pi-plan-mode@0.55.0 # Codex-like read-only /plan (1.6k/wk) — DISABLED 2026-08-27 (user: rarely used; plan tools removed from surface)
	@narumitw/pi-goal@0.54.0 # /goal mode with goal_complete/goal_blocked tools (1.2k/wk)
	pi-slopchop@0.10.1       # diff review with FIX/DISCUSS annotations (721/wk)

	# reliability & efficiency
	pi-lens@4.1.2          # LSP/linter/type-check feedback loop (8.5k/wk)
	pi-smart-compact@9.5.0 # verification-oriented smart compaction — preserves goals/files/decisions/open-loops in the summary, participates when pi's native compact flow starts (paired with the small-context compaction tuning below; 5k/mo)
	@ff-labs/pi-fff@0.10.5 # fuzzy file/content search (5.1k/wk)
	# NOTE: the vendored opencode-go-cache extension was REMOVED 2026-08-28 —
	# fully redundant. pi-ai natively sends prompt_cache_key + retention on
	# openai-completions/responses AND stamps cache_control on
	# anthropic-messages; pi-cache-optimizer (pin below) covers stable-prompt
	# ordering + cache-key fallback. The fork's everyN breakpoints added
	# nothing on top. The upstream npm dir + any stale local copy are pruned
	# via cleanup_paths; subagent children load no cache extension (pi-ai
	# natives it).
	pi-token-burden@0.6.5              # token usage monitoring (460/mo)
	pi-cache-optimizer@2.8.6           # prompt/KV cache hit-rate optimizer (jiangge, MIT, zero deps): stable system-prompt ordering, OpenAI-compatible cache-key fallback, proxy-compat warnings, footer cache stats (overlaps pine-of-glass cachemire's footer — disable via env if unused). ADOPTED 2026-08-27 over the vendored opencode-go-cache fork (bench A/B ttt n=5: 30s/$0.0016 vs 35s/$0.0018, zero prefix-bloat runs; the vendored opencode-go-cache fork was REMOVED 2026-08-28 as redundant — pi-ai natives the keys/retention + anthropic cache_control)
	@mrclrchtr/supi-bash-timeout@6.0.0 # auto-fills a 120s default timeout on bash calls the LLM omits — prevents headless/daemon stalls (the exact 30-min hang class hit in the bench); configurable via /supi-settings or SuPi config. Zero tools/tokens (tool_call interceptor only).
	@mrclrchtr/supi-context@6.0.0      # live context-window + token-use monitor (REPLACED pi-token-burden 2026-08-27: near-dead 58/wk vs 4.6k/mo active). TUI footer + one context_report agent tool, PARKED in tool-manager's dormant set so it costs no base prefix (loads via search_tools).
	pine-of-glass@0.10.2               # observability TUI (contextimate/traceline/cachemire; meantime off by default) — zero model-token footprint (1.9k/wk)

	# workflow
	@narumitw/pi-btw@0.55.3          # side questions without polluting history (2.2k/wk)
	pi-autoresearch@1.6.2            # metric-driven experiment loops (1k/wk)
	pi-package-updater@0.1.1         # startup update notifier + /updates changelog pager
	@firstpick/pi-extension-cd@0.1.3 # /cd session-cwd switcher — ranked dir suggestions, persistent history, aliases (413/mo); slash-commands only, zero tools/tokens

	# frontend & design (Figma Config 2026 additions)
	pi-agent-browser-native@0.5.0 # agent-browser as native tool for UI verification (2.1k/wk)
	pi-vision-handoff@0.10.0      # vision-bridge for text-only models: pick a vision model, it describes images and hands the text description back (monotykamary, MIT, zero deps) — REPLACED atlas-vision-mcp 2026-08-27 (user swap: interactive picker + model choice instead of fixed bridge; atlas-vision pruned via cleanup_paths/settings)

	# ui
	pi-zentui@0.21.0 # Starship-style statusline + TUI polish (1.5k/wk)
)

script_dir=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$HOME/.pi/agent/npm"
# Point every `pi install` below at THIS repo's .npmrc (via npm_config_userconfig)
# instead of the user's global ~/.npmrc. pi runs npm from its own agent dir, so
# exporting npm_config_userconfig at the repo file is what makes the folder's
# settings win cwd-independent. The .npmrc currently holds no active guard
# (min-release-age was removed; exact pinning is the control) — the pointer stays
# so any future .npmrc key applies without an installer change. Also drop any stale
# copy an earlier install left in the agent npm dir, which as a project-level
# config there would shadow this file.
rm -f "$HOME/.pi/agent/npm/.npmrc"

# npm 11+ blocks dependency lifecycle scripts by default (secure posture).
# Re-allow only the audited set — each is a verified no-op or verifier, not a
# build step pi-crust depends on (audited 2026-08-02):
#   pi-memory     postinstall is dev-checkout-only git-hook setup; no-op when
#                 installed under node_modules (deliberately never nags qmd)
#   protobufjs    postinstall copies long.js into dist (legacy bundling step)
#   @ast-grep/cli postinstall verifies the platform binary, which already
#                 ships as an optional dependency
#   @google/genai preinstall is `echo no-op`
# Written to the agent package.json before any `pi install`/`npm install` so
# the whole run is hint-free; a manual `npm deny-scripts` entry is preserved
# by the per-name merge.
node - "$HOME/.pi/agent/npm/package.json" <<'NODE'
const fs = require("node:fs");
const packageJsonPath = process.argv[2];
let packageJson = {};
try { packageJson = JSON.parse(fs.readFileSync(packageJsonPath, "utf8")); } catch {}
packageJson.allowScripts ??= {};
for (const [name, allowed] of Object.entries({
  "pi-memory": true,
  "protobufjs": true,
  "@ast-grep/cli": true,
  "@google/genai": true,
})) {
  if (packageJson.allowScripts[name] === undefined) {
    packageJson.allowScripts[name] = allowed;
  }
}
fs.writeFileSync(packageJsonPath, `${JSON.stringify(packageJson, null, 2)}\n`);
NODE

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

# Anchor the LSP-server installs below to the node that owns the most-recently-
# installed pi package: pi may be installed under multiple nvm versions, and the
# LSPs must be discoverable via NVM_BIN from that same node. Prefer a node ≥24
# (NMV 137), which the current pi runtime expects.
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
	echo "WARNING: Could not find Node with NMV≥137 (Node 24+). Using PATH node — LSP servers may land under a different nvm version."
	pi_node="node"
fi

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
	"typescript-language-server@6.0.0"
_global_install "typescript" "tsc" \
	"typescript@7.0.2"
_global_install "vscode-json-language-server" "vscode-json-language-server" \
	"vscode-langservers-extracted@4.10.0"
_global_install "yaml-language-server" "yaml-language-server" \
	"yaml-language-server@1.24.0"
_global_install "qmd (pi-memory backend)" "qmd" \
	"@tobilu/qmd@2.8.3"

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
json_merge "$HOME/.pi/agent/sandbox.json" '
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
'
echo "    pi-sandbox: widened allowRead (nvm, gitconfig, pi, home dirs) — git unblocked"

# ── Stale file cleanup ──────────────────────────────────────────────────────
# Remove extensions/configs from packages pi-crust no longer ships. Idempotent
# so re-running install.sh after a stack change leaves no orphaned loaders
# (pi loads every .ts in ~/.pi/agent/extensions/ at boot, so leftovers keep
# running even after the npm package is uninstalled).
cleanup_paths=(
	"$HOME/.pi/agent/extensions/rtk.ts"                               # vendored rtk hook (pre-0.9 stack)
	"$HOME/.pi/agent/extensions/pi-rtk-optimizer"                     # rtk-optimizer runtime config dir
	"$HOME/.pi/agent/npm/node_modules/pi-rtk-optimizer"               # rtk-optimizer package
	"$HOME/.pi/agent/npm/node_modules/pi-btw"                         # standalone pi-btw package (replaced by @narumitw/pi-btw)
	"$HOME/.pi/agent/npm/node_modules/@tintinweb/pi-subagents"        # @tintinweb/pi-subagents fork (replaced by official pi-subagents)
	"$HOME/.pi/agent/npm/node_modules/@xynogen/pix-ask"               # pi-hypa package
	"$HOME/.pi/agent/npm/node_modules/@hypabolic/pi-hypa"             # pi-hypa package
	"$HOME/.pi/agent/npm/node_modules/@gotgenes/pi-permission-system" # permission-system package
	"$HOME/.pi/agent/npm/node_modules/@isr4el-silv4/loop-guard"       # loop-guard package
	"$HOME/.pi/agent/npm/node_modules/pi-shazam"                      # pi-shazam package (replaced by pi-lens)
	"$HOME/.pi/agent/npm/node_modules/pi-llama-cpp"                   # pi-llama-cpp (superseded by pi 0.81+ native /llama router support)
	"$HOME/.pi/agent/npm/node_modules/pi-hermes-memory"               # pi-hermes-memory package (replaced by pi-memory)
	"$HOME/.pi/agent/npm/node_modules/pi-chrono"                      # pi-chrono package
	"$HOME/.pi/agent/npm/node_modules/pi-opencode-go-cache"           # upstream npm package (fork removed 2026-08-28 — pi-ai natives cache keys/retention + anthropic cache_control)
	"$HOME/.pi/agent/extensions/opencode-go-cache.ts"                 # removed local fork (superseded by pi-ai native + pi-cache-optimizer)
	"$HOME/.pi/agent/npm/node_modules/pi-questions"                   # stale ask_user questionnaire (replaced by @juicesharp/rpiv-ask-user-question)
	"$HOME/.pi/agent/npm/node_modules/atlas-vision-mcp"               # replaced by pi-vision-handoff (2026-08-27 user swap)
	"$HOME/.pi/agent/npm/node_modules/pi-token-burden"                # replaced by @mrclrchtr/supi-context (2026-08-27)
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
json_merge "$HOME/.pi/agent/mcp.json" '
  c.mcpServers ??= {};
  c.mcpServers.figma ??= { url: "http://127.0.0.1:3845/mcp" };
  c.mcpServers.figma.directTools ??= false;
'
echo "    figma (official MCP): proxy-only routing (directTools=false)"

# pi-subagents: defaults for subagent delegation, merged idempotently. The
# official pi.dev package reads the `subagents` block from this same
# settings.json (getUserAgentSettingsPath). Three defaults, each chosen for
# token/turn efficiency:
#   defaultModel: "opencode-go/deepseek-v4-flash" — every builtin/package/user
#       agent without its own `model:` frontmatter runs on the cheap flash tier
#       instead of inheriting the (high-thinking) main session model.
#   defaultThinking: "low" — agents without a `thinking:` frontmatter run at
#       low thinking; the builtins' own deliberate levels (scout low, reviewer
#       high, …) are left untouched. Override per-run with
#       /run <agent>[model=...:high].
#   defaultExtensions: [] — children launch with --no-extensions (the empty
#       allowlist sets extensions: []), so no extension ships into subagents;
#       prompt caching comes from pi-ai natively (keys/retention + anthropic
#       cache_control) + pi-cache-optimizer in the main session.
# Also prunes stale package entries from the packages array (pi install does
# not uninstall; the npm dirs are removed via cleanup_paths above, this drops
# their settings.json registrations).
json_merge "$HOME/.pi/agent/settings.json" '
  const stalePrefixes = [
    "npm:@tintinweb/pi-subagents",
    "npm:pi-btw@", // standalone pi-btw, replaced by @narumitw/pi-btw
    "npm:pi-llama-cpp", // superseded by pi 0.81+ native /llama (router mode)
    "npm:pi-opencode-go-cache@", // npm package + vendored fork both removed 2026-08-28 (pi-ai native cache keys + pi-cache-optimizer)
    "npm:pi-questions@", // stale (no publish since 2026-05); replaced by @juicesharp/rpiv-ask-user-question
    "npm:@xynogen/pix-ask@", // stale pi-hypa package — node_modules pruned (see cleanup_paths), settings entry is drift; the structured questionnaire is rpiv-ask-user-question
  ];
  if (Array.isArray(c.packages)) {
    c.packages = c.packages.filter((entry) => {
      const src = typeof entry === "string" ? entry : entry?.source;
      return typeof src !== "string" || !stalePrefixes.some((prefix) => src.startsWith(prefix));
    });
  }
  delete c.llamaServerUrl; // pi-llama-cpp key; native support reads LLAMA_BASE_URL
  c.subagents ??= {};
  c.subagents.defaultModel ??= "opencode-go/deepseek-v4-flash";
  c.subagents.defaultThinking ??= "low";
  // Children load no extensions (the removed cache fork used to be the one
  // allowlisted child extension; pi-ai now natives prompt-cache keys/retention
  // and anthropic cache_control, so there is nothing to carry over).
  c.subagents.defaultExtensions = [];
  // Drop the stale disable entry for the removed local fork if present.
  if (Array.isArray(c.extensions)) {
    c.extensions = c.extensions.filter((e) => e !== "-extensions/opencode-go-cache.ts");
  }
'
echo "    pi-subagents: defaultModel=opencode-go/deepseek-v4-flash · defaultThinking=low · defaultExtensions=[] (children launch with no extensions; pi-ai natives prompt caching); stale @tintinweb/pi-subagents + pi-btw + pi-opencode-go-cache + pi-questions entries pruned"

# Small-context compaction tuning: pi's defaults (reserveTokens 16384,
# keepRecentTokens 20000) are self-defeating on a ~32K window. After a compact
# the kept 20K + system (~8K) + summary (~2-3K) ~= 30K already exceeds the trigger
# (window - reserve), so pi re-compacts every turn (an endless loop) instead of
# settling after one pass. Right-sizing keeps the invariant
#   keepRecent <= window - reserve - (system + summary)
# so compaction runs once and leaves real output headroom. Global by design (pi
# has no per-model compaction) so these bias toward the constrained floor; raise
# keepRecent for large-window local models. Override with PI_CRUST_RESERVE_TOKENS /
# PI_CRUST_KEEP_RECENT_TOKENS (and PI_CRUST_CONTEXT_WINDOW, see model overrides).
json_merge "$HOME/.pi/agent/settings.json" '
  c.compaction ??= {};
  c.compaction.enabled ??= true;
  c.compaction.reserveTokens ??= Number.parseInt(process.env.PI_CRUST_RESERVE_TOKENS || "10000", 10) || 10000;
  c.compaction.keepRecentTokens ??= Number.parseInt(process.env.PI_CRUST_KEEP_RECENT_TOKENS || "6000", 10) || 6000;
'
echo "    compaction: reserveTokens=10000 · keepRecentTokens=6000 (32K-safe trigger at window-reserve; override via PI_CRUST_RESERVE_TOKENS/PI_CRUST_KEEP_RECENT_TOKENS)"

# pi-subagents compact tool description: the always-on `subagent` tool schema
# (tool description + safety guidance) is ~7.7k chars in full mode; compact
# mode cuts it to ~3.5k — ~4.2k chars saved on every main-session request.
# This is the package's own extension config path
# (~/.pi/agent/extensions/subagent/config.json), same file the pi.dev docs
# reference for toolDescriptionMode.
mkdir -p "$HOME/.pi/agent/extensions/subagent"
json_merge "$HOME/.pi/agent/extensions/subagent/config.json" 'c.toolDescriptionMode ??= "compact";'
echo "    pi-subagents: toolDescriptionMode=compact (7.7k → 3.5k chars of always-on context)"

# pine-of-glass: pure TUI observability (contextimate / traceline / cachemire /
# meantime) — no model-facing surface. Verified against the package source:
# zero tools registered (no registerTool anywhere), nothing injected into LLM
# context (cachemire's own docs: "nothing cachemire renders enters LLM context,
# session entries, or exports"; the rest are event listeners + TUI renderers +
# slash commands, which cost nothing unless invoked). So the tuning below is
# about turn efficiency (TUI noise), not model tokens:
#
#   pi-meantime.json: deliberately NOT created — feature-flagged off
#       (registerMeantime returns before registering any event/command/UI when
#       enabled is false), so absence = zero runtime surface. Opt in only on
#       request: echo '{"enabled":true}' > ~/.pi/agent/pi-meantime.json
#   pi-cachemire.json: turnSummaryMinCalls 1 → 3. The default prints a cache
#       ledger line after EVERY user turn; 3 shows it only for multi-call turns
#       (where it's informative), cutting per-turn interruptions. Cache TTL
#       clock + miss warnings are unchanged.
json_merge "$HOME/.pi/agent/pi-cachemire.json" 'c.turnSummaryMinCalls ??= 3;'
echo "    pine-of-glass: zero model-token footprint (no tools, no context injection) · cachemire turnSummaryMinCalls=3 (ledger on multi-call turns only) · meantime left off"

# Extension shortcut deconfliction: pi's ExtensionRunner warns on duplicate
# shortcuts and the LAST registration silently wins, shadowing the other — boot
# noise at best, a dead keybinding at worst (e.g. pi-sandbox's alt+s toggle or
# the built-in alt-screen transcript search losing out to an extension). Both
# conflicts in the stack are resolved config-side, keystroke-preserving the
# more load-bearing binding and rebinding the other to a free key (verified
# against the full built-in TUI/app keybinding table + every extension in this
# stack):
#   pi-slopchop globalShortcut alt+s → alt+c   (pi-sandbox's alt+s is hard-coded
#       with no config knob, so the sandbox toggle keeps the key; "c" reads as
#       comment/critique for the diff-reviewer).
#   pi-autoresearch fullscreenDashboard ctrl+shift+f → ctrl+shift+d  (restores
#       the built-in transcript search; "d" for dashboard).
# Explicit user values survive re-runs (undefined-check, not ??=, so a manual
# null opt-out for autoresearch is preserved).
json_merge "$HOME/.pi/agent/extensions/slopchop.json" '
  if (c.globalShortcut === undefined) c.globalShortcut = "alt+c";
'
json_merge "$HOME/.pi/agent/extensions/pi-autoresearch.json" '
  c.shortcuts ??= {};
  if (c.shortcuts.fullscreenDashboard === undefined) {
    c.shortcuts.fullscreenDashboard = "ctrl+shift+d";
  }
'
echo "    shortcut deconflict: pi-slopchop alt+s→alt+c (sandbox toggle keeps alt+s) · pi-autoresearch ctrl+shift+f→ctrl+shift+d (built-in transcript search restored)"

# pi-web-access: configured in ~/.pi/web-search.json (NOT ~/.pi/agent/, per the
# package's own path resolution). Defaults that fix search depth +
# quota-resilience + cheap synthesis, merged idempotently (re-run won't
# clobber a manual tweak):
#   provider:"all"      fans every query across ALL eligible providers at once
#                       (Exa zero-config MCP is keyless + any keyed providers
#                       you have, e.g. TAVILY_API_KEY) and merges/dedupes. If
#                       Tavily quota dies, Exa still returns → no single point
#                       of failure. This is the depth fix.
#   summaryModel        the model that synthesizes the merged results into the
#                       answer the agent sees. Set to opencode-go/deepseek-v4-flash
#                       — the same cheap flash tier subagents default to — so
#                       search synthesis stays on the workhorse model (search
#                       providers themselves don't take a pi-side model: they
#                       return links+snippets and summaryModel writes the answer).
#   workflow:"auto-summary"  returns the summaryModel synthesis directly to the
#                       agent. The package default "summary-review" opens a
#                       curator UI and, on timeout in agent-driven use, falls
#                       back to a *deterministic* summary which would bypass
#                       summaryModel. auto-summary is what makes "always
#                       summaryModel" actually true. The curator is still
#                       available via /websearch or /curator on for interactive
#                       sessions.
# API keys are NOT written here (secrets stay in env): TAVILY_API_KEY (and the
# other provider env vars) retain their existing precedence over this file, so
# export the ones you have; Exa works keyless with no key. Override any of
# these by editing ~/.pi/web-search.json directly — install only sets defaults.
json_merge "$HOME/.pi/web-search.json" '
  c.provider      ??= "all";
  c.summaryModel  ??= "opencode-go/deepseek-v4-flash";
  c.workflow      ??= "auto-summary";
'
echo "    pi-web-access: provider=all (multi-provider fan-out, Exa keyless+Tavily via env) · summaryModel=opencode-go/deepseek-v4-flash · workflow=auto-summary"

# pi-web-providers: installed ONLY for async deep research. Its web_search and
# web_contents would clash with pi-web-access (same tool names, different
# schemas). So the config below maps ONLY `web_research` to a provider and leaves
# `search` and `contents` unmapped — pi-web-providers then registers ONLY the
# `web_research` tool, keeping the cold-start tool array small. Call it directly;
# it returns a short dispatch notice immediately and posts a completion message
# with a saved Markdown report under .pi/artifacts/research/ when done.
# Provider choice: credentials are read from the shared ~/.pi/agent/.env (see the
# env-file block below). Default `perplexity` uses PERPLEXITY_API_KEY for sonar-
# deep-research — change `tools.research` to `openai` (o4-mini-deep-research),
# `exa` (deep-search), `gemini`, `linkup`, or `valyu` to use another backend.
json_merge "$HOME/.pi/agent/web-providers.json" '
  c.tools ??= {};
  c.tools.research ??= "perplexity";
  // Never set search/contents here — that would register clashing tools.
  c.providers ??= {};
  c.providers.perplexity ??= { credentials: { api: "PERPLEXITY_API_KEY" } };
'
echo "    pi-web-providers: web_research → perplexity (PERPLEXITY_API_KEY from ~/.pi/agent/.env); web_search/web_contents unmapped (no clash with pi-web-access)"

# Local models: oMLX (jundot/omlx, OpenAI-compatible MLX server). Dynamic
# discovery: extensions/omlx.ts fetches /v1/models on every pi boot and
# registers the provider — new models appear without config edits. Opt-in:
# does nothing unless OMLX_URL is set. Zero always-on context cost (no tools).
mkdir -p "$HOME/.pi/agent/extensions"
cp "$script_dir/extensions/omlx.ts" "$HOME/.pi/agent/extensions/omlx.ts"
cp "$script_dir/extensions/tool-manager.ts" "$HOME/.pi/agent/extensions/tool-manager.ts"
cp "$script_dir/extensions/local-hardening-toggle.ts" "$HOME/.pi/agent/extensions/local-hardening-toggle.ts"
cp "$script_dir/extensions/shipped-loaded-check.ts" "$HOME/.pi/agent/extensions/shipped-loaded-check.ts"
echo "    tool-manager: deferred tool loading installed (manages active tools on session start)"
echo "    local-hardening-toggle: advises on/off for vendored interceptors per active model"
echo "    shipped-loaded-check: asserts the expected extension set is present at boot"
# Drop any static omlx provider from models.json (the extension owns it now).
# Note: the root schema REQUIRES `providers` (pi-coding-agent ModelsConfigSchema:
# Type.Object({ providers: Type.Record(...) })) — a fresh file parses to {} and
# must be molded into {"providers":{}} or pi rejects the whole file at boot
# (non-fatal, but models.json is then silently ignored, which would also defeat
# the opencode-go compat override below).
json_merge "$HOME/.pi/agent/models.json" '
  c.providers ??= {};
  if (c.providers?.omlx) {
    delete c.providers.omlx;
  }
'
echo "    omlx: dynamic model discovery extension installed"

# opencode-go DeepSeek cache/routing compat: the built-in provider's model compat
# (pi-ai dist/providers/data/opencode-go.json) already carries
# thinkingFormat/requiresReasoningContentOnAssistantMessages but NOT
# supportsLongCacheRetention/sendSessionAffinityHeaders — pi-cache-optimizer
# warns, and worse, the flags cost real cache hits: pi-ai sends
# prompt_cache_retention:"24h" on openai-completions only when the compat says
# supportsLongCacheRetention (gated by PI_CACHE_RETENTION=long, exported above)
# and stamps x-session-affinity/x-client-request-id only when
# sendSessionAffinityHeaders is set. Provider-level override covers every
# opencode-go model (deepseek-v4-flash/-pro/vision, minimax-m3) and merges onto
# the built-in — credentials are never touched (composeApiKeyAuth inherits the
# built-in auth). ??= keeps any manual override, e.g. sendSessionAffinityHeaders:
# false if the proxy 403s on custom headers (pi-cache-optimizer treats an
# explicit false as a valid opt-out).
json_merge "$HOME/.pi/agent/models.json" '
  c.providers ??= {};
  c.providers["opencode-go"] ??= {};
  c.providers["opencode-go"].compat ??= {};
  c.providers["opencode-go"].compat.supportsLongCacheRetention ??= true;
  c.providers["opencode-go"].compat.sendSessionAffinityHeaders ??= true;
'
echo "    opencode-go compat: supportsLongCacheRetention + sendSessionAffinityHeaders (24h cache retention + session affinity on deepseek-v4-flash; auth untouched)"

# opencode-go small-context model overrides: the built-in registry overstates each
# model's window (1M for glm-5.2 / deepseek-v4-flash, 256K for hy3, ...), but the
# zen/go gateway actually enforces ~32-64K. Pi inherits the inflated window, so
# auto-compact (window - reserve), silent-overflow detection (usage > window), and
# the supi-context pressure gauge all under-read — the user hits "Context size has
# been exceeded" mid-turn with no recovery. modelOverrides correct contextWindow
# (fixes the compaction trigger, overflow detection, and the gauge) and cap
# maxTokens so pi stops sending 131K/384K max_tokens / thinking budgets the gateway
# rejects. Defaults are the safe 32K floor; raise globally with
# PI_CRUST_CONTEXT_WINDOW=64000 or per model with PI_CRUST_MODEL_CONTEXT_WINDOW_<ID>
# (id uppercased, non-alnum -> _).
json_merge "$HOME/.pi/agent/models.json" '
  c.providers ??= {};
  c.providers["opencode-go"] ??= {};
  c.providers["opencode-go"].modelOverrides ??= {};
  const globalWindow = Number.parseInt(process.env.PI_CRUST_CONTEXT_WINDOW || "32000", 10) || 32000;
  const globalMax = Number.parseInt(process.env.PI_CRUST_MAX_TOKENS || "12288", 10) || 12288;
  const ids = ["deepseek-v4-flash","deepseek-v4-flash-vision-exp","deepseek-v4-pro","glm-5.1","glm-5.2","glm-5.3","hy3","kimi-k2.6","kimi-k2.7-code","kimi-k3","minimax-m2.7","minimax-m3","mimo-v2.5","mimo-v2.5-pro","qwen3.6-plus","qwen3.7-plus","qwen3.7-max","qwen3.8-max","longcat-2.0","ox-alpha-free"];
  for (const id of ids) {
    const key = "PI_CRUST_MODEL_CONTEXT_WINDOW_" + id.toUpperCase().replace(/[^A-Z0-9]+/g, "_");
    const w = Number.parseInt(process.env[key] || "", 10) || globalWindow;
    c.providers["opencode-go"].modelOverrides[id] ??= {};
    c.providers["opencode-go"].modelOverrides[id].contextWindow ??= w;
    c.providers["opencode-go"].modelOverrides[id].maxTokens ??= globalMax;
  }
'
echo "    opencode-go context: modelOverrides contextWindow=${PI_CRUST_CONTEXT_WINDOW:-32000} · maxTokens=${PI_CRUST_MAX_TOKENS:-12288} (registers overstate ~32K; raise globally or per model via PI_CRUST_MODEL_CONTEXT_WINDOW_<ID>)"

# Overflow-pattern patch for constrained windows: pi's overflow recovery only fires
# when a provider error matches OVERFLOW_PATTERNS; the zen/go gateway's
# "Context size has been exceeded" matches none, so a mid-turn request that slips
# past the (now-correct) threshold is retried a few times then hard-fails instead
# of compact-and-retry. This inserts a matching pattern into pi's bundled
# OVERFLOW_PATTERNS (dist/bundle/chunks — self-contained, this is what actually
# runs). Checksum-guarded + idempotent: only patches the exact pi binary
# byte-for-byte we verified; any other revision warns and skips rather than
# corrupting. On a pi upgrade, refresh the PINNED hash (shasum -a 256 of the chunk
# containing "context[_ ]length[_ ]exceeded").
pi_dist_dir="$(node -e '
  const fs = require("fs"), path = require("path");
  let p = process.argv[1];
  for (let i = 0; i < 32 && fs.existsSync(p) && fs.lstatSync(p).isSymbolicLink(); i++) {
    const t = fs.readlinkSync(p);
    p = t.startsWith("/") ? t : path.resolve(path.dirname(p), t);
  }
  process.stdout.write(path.dirname(path.dirname(p)));
' "$(command -v pi)")"
overflow_chunk=""
if [ -d "$pi_dist_dir/bundle/chunks" ]; then
	overflow_chunk="$(grep -rl 'context\[_ \]length\[_ \]exceeded' "$pi_dist_dir/bundle/chunks" 2>/dev/null | head -n 1)"
fi
if [ -z "$overflow_chunk" ]; then
	echo "    context-overflow patch: pi bundle chunk not found under $pi_dist_dir/bundle/chunks — skipping (pi upgraded?); corrected threshold-compaction still applies"
elif grep -qF 'context size(?: has been)? exceeded' "$overflow_chunk"; then
	echo "    context-overflow patch: /context size(?: has been)? exceeded/ already present — idempotent, no-op"
else
	chunk_sha="$(shasum -a 256 "$overflow_chunk" | awk '{print $1}')"
	if [ "$chunk_sha" = "0d162b1014afe5343a86c2606a1c40f5cc3cccf7d739ffd304ba54cac0b1ec50" ]; then
		cp "$overflow_chunk" "$overflow_chunk.pi-crust.bak"
		if sed -E -i '' 's|/context\[_ \]length\[_ \]exceeded/i|/context size(?: has been)? exceeded/i,/context[_ ]length[_ ]exceeded/i|' "$overflow_chunk" &&
			grep -qF 'context size(?: has been)? exceeded' "$overflow_chunk"; then
			rm -f "$overflow_chunk.pi-crust.bak"
			echo "    context-overflow patch: added /context size(?: has been)? exceeded/ to pi $pi_version overflow patterns (compact-and-retry on zen/go overflow)"
		else
			mv -f "$overflow_chunk.pi-crust.bak" "$overflow_chunk"
			echo "    context-overflow patch: FAILED — reverted (no change made)"
		fi
	else
		echo "    context-overflow patch: chunk sha256 $chunk_sha != pinned 0d162b10… — pi changed; NOT patching. Update the PINNED hash or file upstream."
	fi

	# Per-provider small-context model overrides (NOT llama.cpp-only): pi's /llama
	# router / custom llama.cpp provider builds models from server metadata with
	#   contextWindow = meta.n_ctx ?? meta.n_ctx_train ?? 128000
	#   maxTokens     = contextWindow
	# (pi dist/extensions/llama/provider.js toPiModel) — the same pattern as the
	# opencode-go registry overstating windows above: anywhere the declared window
	# diverges from the real one, compaction triggers and overflow detection drift.
	# On a 32K box that produces two failure modes:
	#   1. When the server does not report n_ctx in /v1/models meta, pi assumes the
	#      128000 fallback → auto-compact (window - reserve) never fires at the real
	#      n_ctx, and the provided request is rejected when it exceeds n_ctx
	#      ("Context size has been exceeded" — covered by the overflow-pattern patch
	#      above).
	#   2. maxTokens = contextWindow, so pi sends max_tokens = n_ctx on every
	#      request; long generations (thinking / tool-heavy turns) fill the KV cache
	#      and the server dies MID-generation — compaction cannot prevent that, only
	#      an output cap can.
	# Fix: modelOverrides per llama.cpp model id. Applied to every llama.cpp model
	# id already declared in models.json, plus ids in PI_CRUST_LLAMA_MODEL_IDS
	# (comma-separated). Knobs:
	#   PI_CRUST_LLAMA_CONTEXT_WINDOW — declare n_ctx when server meta lacks it.
	#   PI_CRUST_LLAMA_MAX_TOKENS     — cap output/thinking budget (default 12288,
	#                                   never above the declared window).
	if [ -f "$HOME/.pi/agent/models.json" ] && grep -q '"llama.cpp"' "$HOME/.pi/agent/models.json" 2>/dev/null; then
		json_merge "$HOME/.pi/agent/models.json" '
  c.providers ??= {};
  if (c.providers["llama.cpp"]) {
    const env = process.env;
    const lw = Number.parseInt(env.PI_CRUST_LLAMA_CONTEXT_WINDOW || "", 10) || 0;
    const lm = Number.parseInt(env.PI_CRUST_LLAMA_MAX_TOKENS || "12288", 10) || 12288;
    c.providers["llama.cpp"].modelOverrides ??= {};
    const ids = new Set((env.PI_CRUST_LLAMA_MODEL_IDS || "").split(",").map((s) => s.trim()).filter(Boolean));
    for (const m of (c.providers["llama.cpp"].models || [])) ids.add(m.id);
    for (const id of ids) {
      const ov = c.providers["llama.cpp"].modelOverrides[id] ??= {};
      if (lw > 0) ov.contextWindow ??= lw;
      const win = ov.contextWindow || lw || 128000;
      ov.maxTokens ??= Math.min(lm, win);
    }
  }
'
		echo "    per-provider context: modelOverrides capped maxTokens=${PI_CRUST_LLAMA_MAX_TOKENS:-12288} (+ contextWindow when PI_CRUST_LLAMA_CONTEXT_WINDOW set) on declared llama.cpp models; same policy everywhere — see README §small context"
	else
		echo "    per-provider context: no llama.cpp provider in models.json — /llama-discovered models cap maxTokens on the box itself (see README §small context)"
	fi
fi

# The extension is a silent no-op when OMLX_URL is unset — the #1 reason "no
# omlx models show up". So if the user already exported OMLX_URL, or an omlx
# server answers on the default endpoint, persist the export to their shell
# profile (idempotent) so discovery just works on the next boot. Otherwise
# print the tip. The export stays a no-op whenever the server is down.
omlx_url="${OMLX_URL:-http://127.0.0.1:8090}"
case "$(basename "${SHELL:-zsh}")" in
zsh) omlx_profile="$HOME/.zshenv" ;; # read by every zsh context, like pi's other env vars
bash) omlx_profile="$HOME/.bash_profile" ;;
*) omlx_profile="$HOME/.profile" ;;
esac

omlx_reachable=0
if command -v curl >/dev/null 2>&1 &&
	curl -fsS --max-time 2 "$omlx_url/v1/models" >/dev/null 2>&1; then
	omlx_reachable=1
fi

if [ -n "${OMLX_URL:-}" ] || [ "$omlx_reachable" = "1" ]; then
	if grep -qsE '^[[:space:]]*export[[:space:]]+OMLX_URL=' "$omlx_profile"; then
		echo "    omlx: OMLX_URL already exported in $omlx_profile — left as-is"
	else
		{
			printf '\n# oMLX local model discovery (pi-crust). Silent no-op when the server is down.\n'
			printf 'export OMLX_URL=%s\n' "$omlx_url"
		} >>"$omlx_profile"
		echo "    omlx: exported OMLX_URL=$omlx_url in $omlx_profile ($([ "$omlx_reachable" = 1 ] && echo 'server detected' || echo 'from env'))"
		echo "          open a new shell or 'source $omlx_profile' to pick it up"
	fi
else
	echo "    omlx: no server on $omlx_url — add 'export OMLX_URL=<url>' to $omlx_profile to enable"
fi

# llama.cpp: pi 0.81+ ships native router-mode support (/login llama.cpp +
# /llama load/unload/HF download). It reads LLAMA_BASE_URL (env) or the /login
# credential — NOT settings.json#llamaServerUrl (that was pi-llama-cpp's key,
# removed 2026-08-03). Persist the export idempotently, like OMLX_URL, so
# discovery just works on pi-crust's expected local port 8010.
llama_base_url="${LLAMA_BASE_URL:-http://127.0.0.1:8010}"
shell_export "$omlx_profile" "LLAMA_BASE_URL" "$llama_base_url" \
	"pi-crust: llama.cpp router URL for pi's native /llama support (router mode)"
echo "           open a new shell or 'source $omlx_profile' to pick it up"

# ── PI_CACHE_RETENTION persistence ─────────────────────────────────────────────
# pi-ai reads PI_CACHE_RETENTION (env-only; no config key). "long" yields
# ttl:"1h" on Anthropic (where supported) and prompt_cache_retention:"24h" +
# prompt_cache_key on OpenAI-compatible endpoints. Reuses the OMLX profile
# selection ($omlx_profile: .zshenv/.bash_profile/.profile) so it lands in the
# same shell rc. Opt out with PI_CRUST_NO_CACHE_RETENTION=1.
# Tradeoff: 1h cache writes cost more than 5m writes, so `long` wins on sessions
# with think-time gaps and loses on rapid short ones — on by default, removable.
if [ "${PI_CRUST_NO_CACHE_RETENTION:-0}" != "1" ]; then
	shell_export "$omlx_profile" "PI_CACHE_RETENTION" "long" \
		"pi-crust: long-lived prompt cache retention (env-only in pi-ai). Remove with PI_CRUST_NO_CACHE_RETENTION=1."
	echo "           open a new shell or 'source $omlx_profile' to pick it up"
else
	echo "    cache: PI_CACHE_RETENTION export skipped (PI_CRUST_NO_CACHE_RETENTION=1)"
fi

# ── Shared web key env file (~/.pi/agent/.env) ─────────────────────────────
# Single source of API keys for pi-web-access and pi-web-providers. Not a pi
# config surface — a plain dotenv that both packages read. install.sh creates it
# from env.example on first run (if absent), fills in values the user already
# exported in their shell, and apps a hint line. pi-sandbox denies writes to .env
# files, but this file is written by install.sh (outside pi-sandbox) at install
# time; at runtime the values need to be in the actual process env, so the
# block ALSO appends a one-line source to $omlx_profile so every shell picks
# them up. Secrets are never printed.
pi_env="$HOME/.pi/agent/.env"
if [ ! -f "$pi_env" ]; then
	cp "$script_dir/env.example" "$pi_env" 2>/dev/null || true
	# Inline-fill any key the user already exports in their shell (best-effort;
	# only the ones set in THIS install invocation's env).
	for var in TAVILY_API_KEY BRAVE_API_KEY EXA_API_KEY PERPLEXITY_API_KEY \
		GEMINI_API_KEY OPENAI_API_KEY PPLX_API_KEY LINKUP_API_KEY \
		VALYU_API_KEY SERPER_API_KEY PARALLEL_API_KEY FIRECRAWL_API_KEY; do
		val="${!var:-}" # indirect expansion — value of the env var named by $var
		if [ -n "$val" ]; then
			sed -i.bak -E "s|^# ${var}=.*|${var}=${val}|" "$pi_env" 2>/dev/null && rm -f "$pi_env.bak"
		fi
	done
	{
		printf 'Filled by pi-crust install on %(%Y-%m-%d %H:%M) from values set in your shell.\n' "$(date)"
		printf 'Edit ~/.pi/agent/.env to add/rotate keys. Re-running install never overwrites it.\n'
	} >>"$pi_env"
fi
# Make the env file load in every shell (idempotent) so pi's process inherits
# the keys. The earlier OMLX/PI_CACHE_RETENTION exports live in the same profile.
pi_env_src="[ -f \"$pi_env\" ] && set -a && . \"$pi_env\" && set +a"
if ! grep -qsF "$pi_env_src" "$omlx_profile" 2>/dev/null; then
	{
		printf '\n# pi-crust: load shared web-key env file for pi-web-access + pi-web-providers.\n'
		printf '%s\n' "$pi_env_src"
	} >>"$omlx_profile"
	echo "    web keys: ~/.pi/agent/.env created and sourced in ${omlx_profile}"
else
	echo "    web keys: ~/.pi/agent/.env already sourced in ${omlx_profile} — left as-is"
fi
chmod 600 "${pi_env}" 2>/dev/null

# ── Vendored extensions from little-coder (Apache-2.0) ───────────────────────
# Fetched directly from the upstream repo rather than npm. They harden small
# local models (Qwen 27B etc.) against context overflow, malformed calls, and
# repeated/hallucinated turns. Not tracked by /updates — refresh with
# LC_REF=main ./install.sh or bump the pinned tag (and the checksum list below).
#
# OFF by default: these interceptors inject "harness intervention" messages and
# the context-watchdog can wedge a live session on mid-run compaction (upstream
# oh-my-pi#4786) — behaviour that only pays off when driving small local models.
# Enable with PI_CRUST_LOCAL_HARDENING=1 ./install.sh. When disabled we also
# remove any previously-vendored copies, since pi auto-loads every extensions/
# subdir at boot and a stale interceptor would keep firing and can break the TUI.
#
# Supply-chain hardening (FUTURE.md `harden-vendoring`): each fetched file is
# sha256-verified against a pinned checksum recorded at v1.18.0; a mismatch or
# missing path fails loudly instead of silently shipping a broken/partial set.
# The tool-name sed transform is checked — it errors if an expected pattern is
# absent upstream (signal that the patch drifted), rather than silently no-op'ing.
lc_ext_dir="${HOME}/.pi/agent/extensions"
lc_dirs=(_shared read-guard output-parser quality-monitor context-watchdog)
if [ "${PI_CRUST_LOCAL_HARDENING:-0}" = "1" ]; then
	LC_REF="${LC_REF:-v1.18.0}"
	if [ "$LC_REF" != "v1.18.0" ]; then
		echo "    little-coder: LC_REF=$LC_REF overrides the pinned v1.18.0 — checksum verification SKIPPED (you are trusting the ref you named)"
	fi
	lc_base="https://raw.githubusercontent.com/itayinbarr/little-coder/${LC_REF}/.pi/extensions"
	mkdir -p "${lc_ext_dir}/_shared" \
		"${lc_ext_dir}/read-guard" \
		"${lc_ext_dir}/output-parser" \
		"${lc_ext_dir}/quality-monitor" \
		"${lc_ext_dir}/context-watchdog"

	# Pinned sha256 checksums at v1.18.0 (computed against the tagged release).
	# When bumping LC_REF: re-compute with `curl -fsSL <url> | shasum -a 256` and
	# update both the tag and this list in the same change.
	declare -A lc_sha256=(
		["_shared/intervention.ts"]="f1abd3df8fde51616a3c334fbdbf11ff82775bafb563b10e549bdd6cc890bb79"
		["read-guard/index.ts"]="f05a89062e1bfd711b32b263e806a0d43d0d36a3683cbfe3230f5881d05e03a4"
		["output-parser/index.ts"]="4bbc1464c1cc28a7e9f9611721628f8e1bf3c84c5c46d491e9f9047daa18278b"
		["output-parser/parser.ts"]="d96a9e7df2ca485b83eee8fa1a88f7e127e1aa0dda116c9eb4348a8c9b7662e7"
		["quality-monitor/index.ts"]="f6f3842cbc9359ab4ec13a1bf6c7ca4466604de6aafbd93a0afafa64726fefbf"
		["quality-monitor/quality.ts"]="d7d6944fbc831b23caaf9c58d1ab5d85b8f0527573507ed85b3e7934da9fb956"
		["context-watchdog/index.ts"]="80e6a8059c578515bfe2b8826880353e8dcd6a6e61e45f433a1997ccd988c599"
	)

	echo "==> fetching little-coder extensions @ ${LC_REF}"
	lc_fetch_failed=0
	for f in "${!lc_sha256[@]}"; do
		url="${lc_base}/${f}"
		out="${lc_ext_dir}/${f}"
		if ! curl -fsSL "${url}" -o "${out}"; then
			echo "    little-coder: FAIL fetch ${f} (network or missing path at ${LC_REF})" >&2
			lc_fetch_failed=1
			continue
		fi
		# Verify checksum only when on the pinned ref; an overridden ref is trusted as-is.
		if [ "$LC_REF" = "v1.18.0" ]; then
			actual=$(shasum -a 256 "$out" | cut -d' ' -f1)
			if [ "$actual" != "${lc_sha256[$f]}" ]; then
				echo "    little-coder: FAIL checksum $f — expected ${lc_sha256[$f]}, got $actual" >&2
				lc_fetch_failed=1
			fi
		fi
	done
	if [[ "${lc_fetch_failed}" = "1" ]]; then
		echo "ERROR: little-coder fetch/checksum verification failed at ${LC_REF} — aborting (set LC_REF to override and skip checksums, or fix the pin)." >&2
		exit 1
	fi

	# Patch little-coder's tool-name strings to pi conventions so correction
	# messages refer to tools that actually exist in pi-crust. Checked transform:
	# error if an expected pattern is absent upstream (the patch drifted), rather
	# than silently no-op'ing and shipping stale Claude tool names.
	qm="${lc_ext_dir}/quality-monitor/quality.ts"
	for pat in 'Read, Write, Edit, Bash, Glob, Grep' 'WebFetch, WebSearch'; do
		if ! grep -qF "${pat}" "${qm}"; then
			echo "ERROR: little-coder tool-name patch expected pattern not found in quality.ts: '${pat}' — upstream drifted at ${LC_REF}; update the patch or pin." >&2
			exit 1
		fi
	done
	sed -i.bak \
		-e 's/Read, Write, Edit, Bash, Glob, Grep/read, write, edit, bash, find, grep/g' \
		-e 's/WebFetch, WebSearch/web_search, fetch_content/g' \
		"${qm}"
	rm -f "${qm}.bak"
	echo "    little-coder: read-guard, output-parser, quality-monitor, context-watchdog vendored + checksum-verified @ ${LC_REF}"
	# Mark interceptors active so the runtime toggle (local-hardening-toggle.ts)
	# can advise the user when they switch to a cloud model. Idempotently added
	# to the same shell profile the other pi-crust exports use.
	shell_export "${omlx_profile}" "PI_CRUST_LOCAL_HARDENING_ACTIVE" "1" \
		"pi-crust: marks vendored little-coder interceptors as loaded (consumed by local-hardening-toggle.ts)."
else
	lc_removed=0
	for d in "${lc_dirs[@]}"; do
		if [[ -e "${lc_ext_dir}/${d}" ]]; then
			rm -rf "${lc_ext_dir:?}/${d}"
			lc_removed=1
		fi
	done
	if [[ "${lc_removed}" = "1" ]]; then
		echo "    little-coder: removed vendored interceptors (set PI_CRUST_LOCAL_HARDENING=1 to re-enable)"
	else
		echo "    little-coder: skipped (set PI_CRUST_LOCAL_HARDENING=1 to enable for small local models)"
	fi
fi

# auditor: read-only review subagent (Terminal-Bench lesson: fewer tools =
# sharper tool selection; no bash/edit/write = safe on untrusted diffs).
# Created only if absent so local edits survive re-runs.
mkdir -p "${HOME}/.pi/agent/agents/pi-crust"
if [[ ! -f "${HOME}/.pi/agent/agents/pi-crust/auditor.md" ]]; then
	cat >"${HOME}/.pi/agent/agents/pi-crust/auditor.md" <<'EOF'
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
	json_merge "$HOME/.pi/agent/settings.json" '
    c.skills ??= [];
    if (!c.skills.includes("~/.claude/skills")) c.skills.push("~/.claude/skills");
  '
	echo "    claude shim: ~/.claude/skills added to pi skills paths"
fi

# agents: pi-subagents (official) reads ~/.pi/agent/agents/**/*.md (legacy user
# agent dir) with the same name/description/tools/model frontmatter as Claude.
# File symlinks are followed (directory symlinks are not), so link each .md
# individually rather than copying — edits in ~/.claude/agents propagate without
# re-running install.sh. (The previous @tintinweb fork rejected symlinks and
# required copies; official pi-subagents accepts links.)
if [ -d "$HOME/.claude/agents" ]; then
	mkdir -p "$HOME/.pi/agent/agents/claude"
	find "$HOME/.claude/agents" -maxdepth 1 -name '*.md' \
		-exec ln -sf {} "$HOME/.pi/agent/agents/claude/" \;
	echo "    claude shim: ~/.claude/agents/*.md linked into ~/.pi/agent/agents/claude/"
fi

# CLAUDE.md: pi's global context file dir is ~/.pi/agent/ (candidates:
# AGENTS.md then CLAUDE.md, first match wins). Link unless one already exists.
if [ -f "$HOME/.claude/CLAUDE.md" ] &&
	[ ! -e "$HOME/.pi/agent/AGENTS.md" ] && [ ! -e "$HOME/.pi/agent/CLAUDE.md" ]; then
	ln -s "$HOME/.claude/CLAUDE.md" "$HOME/.pi/agent/CLAUDE.md"
	echo "    claude shim: global CLAUDE.md linked as pi context file"
fi

echo
if [ "${#failed[@]}" -gt 0 ]; then
	echo "WARNING: ${#failed[@]} package(s) failed to install:"
	printf '  - %s\n' "${failed[@]}"
	echo "Check the npm error above (network, registry, or bad pin)."
fi
echo "Done. $((${#packages[@]} - ${#failed[@]}))/${#packages[@]} packages installed."
echo ""
echo "pi-crust $PI_CRUST_VERSION installed. Run 'pi' to start."
echo "Open a new shell (or source your profile) to pick up the PI_CACHE_RETENTION=long"
echo "export the installer added; set PI_CRUST_NO_CACHE_RETENTION=1 before re-running to skip it."
