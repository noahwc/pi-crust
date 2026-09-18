# pi-crust architecture

pi-crust is not a fork. It is a thin, curated installer (`install.sh`, ~540 lines
of bash) plus a few local TypeScript extensions, layered **on top of** stock pi.
This document records: the layering and the one non-obvious installer mechanism
(the runtime-alignment / npm-override block); the caching shape and what
measurement settled; the benchmark harness; a known headless-RPC sandbox gap;
the settled roadmap decisions; and the extension-authoring facts a contributor
needs. It absorbs what was useful from the deleted `plan.md`.

## Layers (lowest to highest)

1. **pi core** — `@earendil-works/pi-coding-agent` + `pi-ai` + `pi-agent-core`
   + `pi-tui`, installed globally by the user (`npm install -g …`). pi-crust pins
   a *minimum* (`>= 0.84.3`) but tracks upstream directly — it does not pin pi
   itself, it aligns whichever pi is installed.
2. **npm packages** — 27 exact-pinned `pi-*` extensions installed into
   `~/.pi/agent/npm/` via `pi install`. Each is independently versioned and
   independently maintained; any one is swappable in `install.sh`. This is the
   composability advantage over an all-in-one fork.
3. **Vendored little-coder extensions** — four (`read-guard`, `output-parser`,
   `quality-monitor`, `context-watchdog`) fetched at a pinned git tag (`v1.18.0`
   by default) from upstream `raw.githubusercontent.com`, sha256-verified,
   `sed`-patched (tool-name strings rewritten to pi conventions; the transform is
   checked — it errors if an expected upstream pattern is absent), and dropped into
   `~/.pi/agent/extensions/`. **Off by default**
   (`PI_CRUST_LOCAL_HARDENING=1` to fetch) — these target small local models, a
   secondary use case. Apache-2.0 derivative (see NOTICE). An overridden `LC_REF`
   skips checksums with a printed notice.
4. **Local extensions** — `extensions/*.ts` in this repo, copied verbatim into
   `~/.pi/agent/extensions/`:

| File | Hooks | Purpose |
| --- | --- | --- |
| `omlx.ts` | `registerProvider` | dynamic oMLX local-model discovery (no-op without `OMLX_URL`) |
| `tool-manager.ts` | `session_start`, `registerTool` | deferred tool loading via `search_tools` — **kept** (see §"Caching shape": cache-preserving `addedToolNames` path) |
| `local-hardening-toggle.ts` | `session_start`, `model_select` | classifies the active model (local vs cloud heuristic) and advises whether the vendored little-coder interceptors are appropriately on/off for it |
| `shipped-loaded-check.ts` | `session_start` | boot assertion: probes `~/.pi/agent/extensions/` for the expected local-extension file set, notifies on any missing (the shipped=loaded assertion) |
| ~~opencode-go-cache~~ (removed 2026-08-28) | — | prompt caching is pi-ai-native (`prompt_cache_key` + retention on openai-completions/responses; `cache_control` on anthropic-messages) plus `pi-cache-optimizer` (stable system-prompt ordering, cache-key fallback). The vendored fork was redundant and is pruned on re-run |

pi auto-loads every `.ts` under `~/.pi/agent/extensions/` at boot, so #3 and #4
*are* the mechanism by which pi-crust injects behavior — there is no separate
plugin manifest.

## Runtime alignment (the npm-override mechanism)

The hard part. Extensions carry peer-deps like `@earendil-works/pi-tui: ^0.80`,
and on 0.x semver `^0.80` excludes 0.81 — so a freshly upgraded pi quietly
breaks an extension's peer. Pi-crust forces every extension import onto the
*active* pi runtime via `package.json` overrides (the `# ── Pi runtime alignment`
block):

+ **Direct deps + self-referencing overrides** for `@earendil-works/pi-agent-core`,
  `pi-ai`, `pi-coding-agent`, `pi-tui`: `dependencies[name] = $pi_version` and
  `overrides[name] = "$name"` (the `$name` self-reference form — npm resolves a
  self-referencing override to the direct dep, pinning the version; this is the
  pattern that avoids `EOVERRIDE` on conflicting direct deps).
+ **Aliased deps** for the pre-rename scope: `@mariozechner/<x>` →
  `npm:@earendil-works/<x>@<version>`, so older extensions importing the old
  scope resolve onto the renamed runtime.
+ **Patched-release overrides** for transitive vulns (`fast-uri`,
  `protobufjs`) pinned within their dependents' accepted ranges.
+ **Nested-copy removal loop**: `pi-lens` depends on `pi-tui` as a *regular*
  dependency (not a peer), so npm parks a stale nested copy beside the top-level
  one — two pi-tui majors resolvable in one process is a rendering/input hazard.
  The loop `rm -rf`s every nested copy so only the aligned top-level remains.

After rewriting `~/.pi/agent/npm/package.json`, the block runs `npm install`
with `npm_config_userconfig` pointed at **this repo's `.npmrc`**. The file
holds no active guard today — the `min-release-age` supply-chain guard was
removed (2026-07-29) after it blocked a freshly-published valid pin; exact
version pinning in `install.sh` is the supply-chain control. The pointer stays
so any future `.npmrc` key applies without an installer change (the ambient
global config may be stricter and would silently differ if the pointer were
dropped).

## Config surfaces the installer writes

| File | What lives here |
| --- | --- |
| `~/.pi/agent/npm/package.json` | runtime alignment overrides + direct deps (above) |
| `~/.pi/agent/settings.json` | disabled heavy tools, skills paths, llama.cpp URL, `subagents` defaults (`defaultModel: opencode-go/deepseek-v4-flash`, `defaultThinking: low`, `defaultExtensions: []` — children launch with `--no-extensions`; caching is pi-ai-native); `compaction` right-sized for constrained windows (`reserveTokens: 10000`, `keepRecentTokens: 6000`) |
| `~/.pi/agent/mcp.json` | Figma official MCP (`directTools: false` → proxy-only) |
| `~/.pi/agent/sandbox.json` | pi-sandbox widened `allowRead` (`~/.nvm`, `~/.gitconfig`, `~/.pi`, project dirs); `allowWrite` covers `.` / `/tmp` / `~/.pi` |
| `~/.pi/agent/models.json` | static omlx provider removed (the extension owns it); `providers["opencode-go"].compat` sets `supportsLongCacheRetention` + `sendSessionAffinityHeaders` (24h `prompt_cache_retention` + session-affinity headers on DeepSeek models; credentials untouched — auth inherited from the built-in); `providers["opencode-go"].modelOverrides` corrects `contextWindow` (32000 floor) + `maxTokens` (12288) because the built-in registry overstates each model's window (~32K real vs 1M declared) — fixes the compaction trigger, overflow detection, and the `/supi-context` gauge; `providers["llama.cpp"].modelOverrides` (when a llama.cpp provider is declared) caps `maxTokens` and can declare `contextWindow` for local windows the server metadata doesn't report |
| `~/.pi/agent/extensions/*.ts` | the local + vendored extensions (#3, #4) |
| `~/.pi/agent/extensions/subagent/config.json` | pi-subagents extension config — `toolDescriptionMode: "compact"` (always-on `subagent` tool schema 7.7k → 3.5k chars) |
| `~/.pi/agent/pi-cachemire.json` | pine-of-glass cachemire tuning — `turnSummaryMinCalls: 3` (cache ledger only on multi-call turns) |
| `~/.pi/agent/extensions/slopchop.json` | shortcut deconflict — `globalShortcut: "alt+c"` (pi-sandbox keeps hard-coded `alt+s`; rebind kept on re-run) |
| `~/.pi/agent/extensions/pi-autoresearch.json` | shortcut deconflict — `shortcuts.fullscreenDashboard: "ctrl+shift+d"` (restores built-in `ctrl+shift+f` transcript search; `null` opt-out preserved) |
| `~/.pi/agent/pi-meantime.json` | pine-of-glass meantime — deliberately absent (feature-flagged off = zero runtime surface); opt in with `{"enabled":true}` |
| `~/.pi/agent/agents/pi-crust/auditor.md` | read-only review subagent |
| `~/.pi/web-search.json` | pi-web-access config (`provider: "all"` fan-out, `summaryModel: opencode-go/deepseek-v4-flash`, `workflow: "auto-summary"`) — note: under `~/.pi/`, NOT `~/.pi/agent/`, per the package's path resolution |
| `~/.pi/agent/web-providers.json` | pi-web-providers config — **`tools.research` only** mapped (→ `perplexity`); `search`/`contents` deliberately unmapped so `web_search`/`web_contents` tools don't register and clash with pi-web-access (keeps the cold-start tool array minimal; `web_research` is the only tool pi-web-providers exposes) |
| `~/.pi/agent/.env` | shared web-key dotenv for both web packages (seeded from tracked `env.example` on first install; `chmod 600`; `denyWrite`-protected by pi-sandbox — written by `install.sh` outside the sandbox, not by pi at runtime) |
| shell profile (`.zshenv`/…) | `OMLX_URL` + `PI_CACHE_RETENTION=long` exports (`PI_CRUST_NO_CACHE_RETENTION=1` to opt out); `PI_CRUST_LOCAL_HARDENING_ACTIVE=1` when interceptors are fetched; `set -a; . ~/.pi/agent/.env; set +a` so pi's process inherits web keys |

All writes are idempotent and merge with existing content (the installer can be
re-run safely).

## Caching shape (why the architecture cares)

pi-ai stamps `cache_control` on three breakpoints in order: **system prompt →
tool definitions → conversation**. An earlier segment changing invalidates
everything after it. Two architectural consequences:

1. **Deferred tool loading does NOT break the cache** (measured + verified).
   Earlier this read "tool-manager mutates the tool segment and forces a full
   prefix re-write — the `cache-tool-churn` decision." **That framing was wrong**
   and is withdrawn. Verified in the pi 0.80.10 dist + Anthropic tool-use-caching
   docs: pi's `wrapRegisteredTool` (`core/extensions/wrapper.js`) diffs
   `activeBefore`/`activeAfter` after a tool executes and attaches any *added*
   names as `addedToolNames: [...]` on the tool *result* — Anthropic's
   `tool_reference`-in-conversation-history mechanism ("adding tools through tool
   search does not break your cache"; the prefix is untouched). `tool-manager.ts`'s
   `search_tools` only *adds* (`setActiveTools([...activeNames, ...matches])`), so
   it feeds the cache-preserving path. **Confirmed by live data** (2026-07
   trial runs): `cacheWrite=0` across 4–6-turn sessions with tools in use (hit rate
   climbing 61%→79% as the prefix amortized; base input grew turn-over-turn at
   base rate, no re-write premiums). `write=0` is the signature of a stable
   cached prefix — the regime where churn *would* show up if it were a problem.
   Decision: **keep tool-manager.** Caveat: `addedToolNames`/`tool_reference` only
   honors on models whose compat sets `supportsToolSearch: true` (pi-ai ships the
   flag; Anthropic models support it per pi PR #6474). On models *without* it,
   added tools fall back to a tools-array rewrite ("Entire cache invalidated") —
   but those are the weak/local models the vendored little-coder path targets,
   not pi-crust's cloud-primary target.
2. **Asynchronously-registered tools (late MCP) can change the tool array
   between turn 1 and turn 2**, killing the cache before it pays off.
   cachemire's fingerprinting names the real culprit (system-prompt edit,
   tool-list change, compaction, TTL) when a miss happens.

**Key reframe.** The metric that matters is **prefix size × cache miss rate**,
not prefix size. A large prefix that always cache-hits is cheap (cache read
≈ 0.1× base); a cache miss re-pays a write premium on the whole prefix at its
current size. This is the whole reason the `cache-tool-churn` question mattered
and why the measurement — not the prefix size — settled it.

The verified pi-ai behavior lives in `pi-ai/dist/api/anthropic-messages.js`
and `openai-completions.js` (`applyAnthropicCacheControl()` stamps the three
breakpoints in order; `getCacheControl()` reads `PI_CACHE_RETENTION` — env only,
no config-file surface; `long` → `ttl:"1h"` on Anthropic, and
`prompt_cache_retention:"24h"` + `prompt_cache_key` on OpenAI-compatible
endpoints; breakpoints are stamped only when the model compat declares
`cacheControlFormat: "anthropic"` — why the vendored `opencode-go-cache`
extension exists separately: it stamps the full recipe (key + 24h retention +
`cache_control` breakpoints, incl. fixed `everyN` mid-conversation breakpoints)
on every opencode-go request regardless of compat, since opencode-go models
don't set that flag).
`core/system-prompt.js` contains no date/timestamp/git-branch — the system
segment is stable by construction, so the usual #1 cache killer is absent.

## Benchmark harness

`benchmarks/` is a shared measurement layer reused by the caching and
edit-format passes:

+ `benchmarks/rpc_client.py` — a `pi --mode rpc` client. `PiRpc.prompt_and_collect`
  drains until `agent_settled` (the true idle signal — *not* the *first* of
  `agent_end`/`agent_settled`, which races compaction retry and causes the next
  prompt to crash with "Agent is already processing"), sends follow-up prompts
  with `streamingBehavior:"followUp"`, and records `PromptResult.turns` — each
  `TurnRecord` carrying that turn's tool calls + usage.
+ `benchmarks/measure_edit_format.py` — 3 small edit-heavy exercises; classifies
  retry turns (an `edit` this turn targeting a file that errored last turn) and
  reports `retry_output_share` against the >20% reorder threshold. A `--tools`
  passthrough constrains the agent to an allowlist (e.g. `--tools edit,read` to
  force `edit` use on models that otherwise rewrite files via `bash`/`write`); the
  allowlist is recorded in the output JSON (`"tools"` field) so constrained runs
  are self-documenting. Per-exercise `try/except` so one hung exercise doesn't
  abort the run.

**Phase 5 result (`measure_edit-format`, 2026-07-28):** on the opencode-go
gateway set, glm-5.2 and mimo-v2.5-pro both passed 3/3 with 0 edit errors and 0%
retry-output share — no edit-format bottleneck. omp-style hashline edits would
buy nothing here. See `docs/TRIALS.md` for the full run log; raw results in
`benchmarks/results/measure_edit_format_*.json`.

## Headless RPC sandbox gap (open)

A real install bug surfaced while benchmarking — affects **any headless
`pi --mode rpc` run**, not just benchmarks. Intermittently the spawned pi
subprocess dies in sandbox setup before the model gets a turn:

+ `Sandbox initialization failed: listen EPERM: operation not permitted
  /tmp/claude/srt-mux-*.sock` — pi-sandbox's IPC socket tries to create under
  `/tmp/claude` (Claude Code's dir), which the sandbox allowlist doesn't cover
  even though `/tmp` is in `allowWrite`.
+ `EPERM $HOME/.pi-lens/sessionstart.log` — pi-lens writes its log
  under `~/.pi-lens`, not in the allowlist (`~/.pi` is; `~/.pi-lens` isn't).

Symptom: `agent_ended: True`, 0 turns, empty assistant text — indistinguishable
from a no-op model response without reading notifications/stderr. It's
intermittent (glm-5.2 / mimo-v2.5-pro ran 5 turns and edited fine; kimi hit the
collision on both attempts). Fix path, tracked as `headless-rpc-sandbox` in
FUTURE.md: widen `sandbox.json` `allowWrite` to include `~/.pi-lens`; and route
pi-sandbox's IPC socket to a project-writable dir instead of `/tmp/claude` (that
path looks like a Claude Code default pi-sandbox should override).

## Settled roadmap decisions (don't relitigate)

+ **omp** = keep pi-crust; study omp for data only, never a migration target.
+ **little-coder** = keep investing (local models are a secondary target);
  vendored set stays off-by-default (`PI_CRUST_LOCAL_HARDENING=1`).
+ **skills** = drop `ship-skills` (~13 solid skills already loaded from
  `~/.claude/skills`; avoids the cache-injection hazard).
+ **command-permission-gate** = skip (pi-sandbox FS allowlist is adequate for a
  trusted-dev + cloud-model target).
+ **`loop-guard.ts`** = not pursued (pi-crust adopted `pi-loop-police@1.13.0`,
  a maintained loop guard).
+ **`pix-ask`** = replaced by `pi-questions@0.3.4` (fixes the questionnaire
  errors that prompted the pix-ask investigation).
+ **`evaluate-omp-adoption`** = study-only, not a migration deliverable.

### Obsolete items (already dropped)

`lsp-ops-gap`, `structural-edit` (pi-lens already delivers via `lsp-navigation`,
`ast-grep-search`, `ast-dump`, `symbol-search` + a `pi-lens-ast-grep` skill),
`review-verdict` (`auditor.md` + `pi-slopchop` cover it), `model-profiles` /
`model-role-routing` (oMLX + pi's native llama.cpp `/llama` already do dynamic
discovery),
`code-exec-tool`, `config-inheritance`, `prompt-tuning-artifacts`,
`little-coder-interop`, `git-workflow`, `add-uninstall`, `cache-mcp-timing`
(verify-only — pi-ai already renders MCP servers as `tool_reference`).

### Explicit non-goals

Being a fork, not a stack: DAP debugger, collab relay, native Rust core, plugin
marketplace, Windows support, ACP editor integration, `pr://` URI schemes.

## Extension-authoring facts (verified against the pi dist)

A contributor adding a new `extensions/*.ts` needs these and shouldn't have to
re-derive them:

+ **`pi-ai` `Usage` carries** `cacheRead` / `cacheWrite` / `cacheWrite1h` /
  `input` / `output`. The `AssistantMessage` on every `turn_end` carries
  `usage`. → pine-of-glass cachemire consumes it for its per-turn `/cache`
  ledger, TTL clock, and miss forensics.
+ **`pi-token-burden` does NOT surface cache fields** (it's a `/token-burden`
  command, not a live statusline hook, and reads no cache fields) — cache
  observability stays in cachemire, not pi-token-burden.
+ **`ExtensionContext` exposes** `ui.setStatus(key, text)`, `ui.notify()`,
  `getSystemPrompt()`, `model`, `abort()`. **`ExtensionAPI` hooks:**
  `on("turn_end", …)`, `on("agent_settled", …)`, `on("session_start", …)`,
  `on("model_select", …)`, `on("registerProvider", …)`, `on("registerTool", …)`.
  `sendUserMessage(text, { deliverAs: "steer" })`.
+ **pi auto-loads every `.ts` under `~/.pi/agent/extensions/` at boot.** Local
  extensions ship as files in `extensions/` and are `cp`'d in by `install.sh`;
  there is no plugin manifest.
+ **`node:` imports in extension `.ts` run fine under jiti** (pi-stop and
  pi-loop-police ship `.ts` with `node:fs` / `node:child_process` imports). The
  LSP `@types/node` warning in this repo is non-blocking — repo convention is
  to ship without type deps.

## Environment gotchas (read before touching install.sh)

+ **`.npmrc` has no active guard.** The `min-release-age` supply-chain guard was
  removed (2026-07-29; it blocked a freshly-published valid pin). Exact version
  pinning in `install.sh` is the control. `npm_config_userconfig` is still
  pointed at `$script_dir/.npmrc` so a re-added guard (e.g. `min-release-age=1`)
  applies to every `pi install` without an installer change. Repo npm operations
  must keep passing that pointer.
+ **To verify a pin resolves without installing**, run
  `npm_config_cache="$(pwd)/.npm-verify-cache" npm view <spec> version` then
  `rm -rf .npm-verify-cache` — the ambient npm cache dir points into Zed's dir
  (EPERM).
+ **Caret semver on 0.x is not what you expect.** `^0.80.0` means
  `>=0.80.0 <0.81.0` — a package peering `^0.80.0` does *not* support pi 0.81.
  Hence the runtime-alignment block.
+ **`pi-lens` depends on pi-tui `^0.80.2` as a regular dependency, not a peer**,
  so it silently nests an older copy. Don't delete the nested-copy removal loop.
+ **Two packages emit ERESOLVE and that is expected** (`pi-sandbox`, `pi-stop`);
  `npm audit fix` needs `--legacy-peer-deps`.
+ **`/tmp` is in `allowWrite` but `/tmp/claude` specifically is effectively
  blocked** for pi-sandbox's socket — see §"Headless RPC sandbox gap".
+ **`~` writes outside `~/.pi` are sandbox-blocked** under pi-sandbox
  (e.g. `~/.pi-crust-toys`, `~/.pi-lens`) — relevant for any extension/tool that
  logs or stores under the home root.

## Pre-install sanity

```bash
bash -n install.sh                            # parses
node --test tests/installer.smoke.test.mjs    # 4/4 should pass (bash -n + shellcheck-if-present + extension-existence + version-constant assertion)
```

shellcheck isn't installed locally; CI (`.github/workflows/ci.yml`) runs it along
with `node --test`.
