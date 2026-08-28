# Changelog

All notable changes to pi-crust. Versions are declared by the `PI_CRUST_VERSION`
constant in `install.sh` and tagged on git. The format is based on Keep a
Changelog; this project adheres to Semantic Versioning while pre-1.0 (any
phase may change behavior).

## [Unreleased] — 2026-08-27

### Changed

- **REMOVED the vendored `opencode-go-cache` extension** (`extensions/opencode-go-cache.ts`
  - runtime copy + subagent allowlist): fully redundant — pi-ai natively sends
  `prompt_cache_key` + retention on openai-completions/responses and stamps
  `cache_control` on anthropic-messages, and `pi-cache-optimizer` covers stable
  system-prompt ordering + cache-key fallback. `install.sh` now prunes the stale
  local file and settings entries on re-run; `subagents.defaultExtensions` is
  `[]` (children ship no extensions).

- **suPi adoption (efficiency round follow-up)**: added `@mrclrchtr/supi-bash-timeout@6.0.0` (auto-fills a 120s bash timeout on LLM-omitted timeouts — prevents headless stalls), swapped the near-dead `pi-token-burden` for `@mrclrchtr/supi-context@6.0.0` (live context/token monitor; its `context_report` agent tool is parked in tool-manager's dormant set so it costs no base prefix), pruned the old npm dir. Both zero/model-token-minimal.

## [0.5.0] — 2026-08-27

### Added

- **Vendored `opencode-go-cache` local extension** (`extensions/opencode-go-cache.ts`)
  — a fork of `pi-opencode-go-cache@0.3.1` (MIT, nnocte) that fixes the
  breakpoint-density gap (FUTURE.md `opencode-go-breakpoint-density`).
  Upstream stamps only 5 breakpoints (2 system + last 2 conversation messages +
  last tool) and re-strips/re-stamps the "last 2" every turn, so they *move* and
  never form a stable cached conversation prefix — the whole conversation is
  re-read at full price every turn, and any mid-session mutation invalidates
  back to the system breakpoint. The fork adds **fixed mid-conversation
  breakpoints every N user/assistant messages** plus the last message
  (`PI_OPENCODE_GO_CACHE_EVERY_N`, default 12; 0 reverts to upstream's last-2),
  capped at `PI_OPENCODE_GO_CACHE_MAX_CONV_BP` (default 5; oldest dropped). Fixed
  breakpoints re-land at the same messages each turn, so the prefix up to the
  most recent one cache-hits across turns — bounding re-read to the last ≤N
  messages. All other upstream behavior is preserved (per-session
  `prompt_cache_key`, 24h retention, GLM/Zhipu skip, footer status, try/catch).
  Measurement of the delta with pine-of-glass `/cache` remains (FUTURE.md).
  Installed by `install.sh` into `~/.pi/agent/extensions/` and added to the
  `shipped-loaded-check` EXPECTED set.

### Changed

- **Replaced the `pi-opencode-go-cache` npm pin with the vendored local fork.**
  Removed `pi-opencode-go-cache@0.3.1` from the packages array; re-runs prune the
  npm dir (`cleanup_paths`) and the stale `packages` entry in `settings.json`,
  and migrate `subagents.defaultExtensions` from the npm node_modules path to
  `~/.pi/agent/extensions/opencode-go-cache.ts`. The extension now loads as a
  local extension (pi auto-loads `~/.pi/agent/extensions/*.ts`) for the main
  session and via `defaultExtensions` for subagents.

- **Replaced `pi-questions` with `@juicesharp/rpiv-ask-user-question@2.7.1`.**
  `pi-questions@0.3.4` was stale (no publish since 2026-05-04, 114 days; 20
  dl/wk — below the stack's own 250 dl/wk selection bar) and its repo is
  near-inactive. The replacement is an exact feature match (structured
  questionnaire for `ask_user` with typed options instead of free-form replies),
  actively maintained (updated 2026-08-24), and at **43.6k dl/wk** — a ~2000×
  download jump. Re-runs prune the `pi-questions` npm dir (`cleanup_paths`) and
  its stale `packages` entry in `settings.json`. No install.sh config block
  existed for `pi-questions`, so the swap is pin + prune only.

- **Raised the pi floor to 0.84.3 and bumped 20 pinned packages** to their
  latest npm release (pi itself is already at 0.84.3, the current latest).
  Bumped pins:
  `pi-mcp-adapter` 2.18.0→2.27.0, `pi-web-access` 0.18.0→0.25.0,
  `pi-subagents` 0.40.0→0.56.0, `pi-sandbox` 0.6.2→0.6.5,
  `@xaccefy/pi-xtodo` 0.7.6→0.9.4, `pi-memory` 0.4.0→0.4.2,
  `pi-experiences` 0.1.49→0.1.63, `pi-render-cache` 1.1.0→1.2.0,
  `pi-loop-police` 1.14.0→1.14.1, `@narumitw/pi-plan-mode` 0.46.0→0.55.0,
  `@narumitw/pi-goal` 0.46.0→0.54.0, `pi-lens` 3.8.74→4.1.2,
  `@ff-labs/pi-fff` 0.10.1→0.10.5, `pine-of-glass` 0.9.1→0.10.2,
  `@narumitw/pi-btw` 0.46.0→0.55.3, `@firstpick/pi-extension-cd` 0.1.2→0.1.3,
  `pi-agent-browser-native` 0.2.72→0.5.0, `atlas-vision-mcp` 1.2.0→1.4.0,
  `@pi-stef/figma` 0.3.4→0.3.5, `pi-zentui` 0.16.0→0.21.0. Of these, four cross a
  major boundary (`pi-lens` 3→4, `pi-agent-browser-native` 0.2→0.5,
  `pi-zentui` 0.16→0.21, `typescript-language-server` 5→6) — re-verify by
  re-running `install.sh` (boot + smoke test) as the stack's pin policy
  requires. `pi-web-providers`, `pi-stop`, `pi-slopchop`, `pi-token-burden`,
  `pi-autoresearch`, `pi-package-updater` were already at latest and unchanged
  (a stale-package review found `pi-token-burden` and `pi-stop` have no public
  repo and trail the 250 dl/wk bar; kept as best-in-category pending a stronger
  alternative — see FUTURE.md).
- **LSP/server pins bumped**: `typescript-language-server` 5.3.0→6.0.0,
  `@tobilu/qmd` 2.5.3→2.8.3 (`typescript`, `vscode-langservers-extracted`,
  `yaml-language-server` already current). The `fast-uri`/`protobufjs`
  overrides are untouched — they pin transitive patched releases within
  dependents' accepted ranges, and a major bump there would exceed those
  ranges.
- **little-coder vendoring bumped** `LC_REF` v1.12.0 → v1.18.0. All 7 fetched
  files re-checksummed; both `sed` tool-name patterns (`Read, Write, Edit, Bash,
  Glob, Grep` and `WebFetch, WebSearch`) confirmed still present upstream at
  v1.18.0 (an overridden `LC_REF` skips checksums with the usual notice).

### Fixed (docs)

- **Removed the stale `pi-opencode-go-provider` row** from the README stack
  table — opencode-go is a built-in pi-ai provider (registered via
  `OPENCODE_API_KEY` / `/login OpenCode Go`, present at
  `@earendil-works/pi-ai/dist/providers/opencode-go.js`); the "required peer
  for pi-opencode-go-cache" note was doc drift from before pi-ai bundled it.
  The `pi-opencode-go-cache` npm row was also removed (it is now a vendored
  local extension, documented in the caching section + `docs/architecture.md`'s
  local-extensions table); the stack header is now "28 packages" (27 npm-pinned
  and the dynamically-resolved `pi-tui` peer).
- Synced the pi floor (`0.83`→`0.84.3`), package count, and local-extension
  count (4→5) across README, FUTURE baseline, and `docs/architecture.md`.

### Changed — efficiency round (2026-08-26/27, bench/perf)

- **`tool-manager` rebuilt on pi's native dynamic tool loading**
  ([docs/extensions#dynamic-tool-loading](https://pi.dev/docs/latest/extensions#dynamic-tool-loading)):
  a curated 12-tool workhorse set is the default active surface, heavy/domain
  suites (figma, ast-grep, experiences, plan-mode, browser/MCP, memory ops…)
  stay registered-but-dormant and load on demand through a `search_tools`
  loader (purely additive `setActiveTools`). The session-start handler now
  respects user tool restrictions (`--tools`) instead of clobbering them.
  Effect: default per-request prefix **34K → 7.3K tokens**, ttt billed cost
  **−47%**, and the intermittent tool-surface bloat runs eliminated (iterations
  I6–I9 in `benchmarks/agent-evals/EXPERIMENTS.md`).
- **`pi-cache-optimizer` adopted as the default cache strategy**; the vendored
  `opencode-go-cache` fork ships **disabled by default** (redundant on the
  opencode-go/deepseek route; kept for other routes — re-enable by removing the
  `-extensions/opencode-go-cache.ts` settings entry). Its stable system-prompt
  rewrite gives zero first-prefix variance (I12–I15: ttt 30s / $0.0016,
  PASS 5/5).
- **Package surface pruned**: `pi-xtodo`, `plan-mode`, and the stale `pix-ask`
  removed from pins/settings; `atlas-vision-mcp` swapped for
  `pi-vision-handoff@0.10.0`; stale settings-entry prunes added to `install.sh`.
  Full plugin-inventory audit (weekly adoption, roles, overlaps) in
  EXPERIMENTS.md.
- **Benchmark harness == product**: headless bench runs use the default pi
  config (no bespoke allowlists/opt-outs); task prompts trimmed to
  at-most-once verification; browser gates hardened (`networkidle` →
  `domcontentloaded`, 10s selector timeout) — eliminating gate flakes.
- **Bench infrastructure**: 3-task × 3-harness × 10-run billed-cost benchmark
  (ttt/cart/list, deepseek-v4-flash @ opencode-go, thinking pinned high across
  harnesses; per-trial phase accounting — startup/llm/tool ms — cost with
  catalog rates, overhead proxy `firstInputTokens`, tool-call and reasoning
  evidence; opencode billed totals read from session rows incl. children).
  Apples-to-apples medians and min–max ranges: `~/code/agent-evals/REPORT.md`.

## [0.4.0] — 2026-08-03

### Added

- **`@firstpick/pi-extension-cd@0.1.2`** — `/cd` session-cwd switcher: ranked directory suggestions (aliases, history, parent/home, child dirs), persistent history + aliases stored atomically in `~/.pi/agent/state/cd-history.json`, and conversation-preserving forks into the target cwd via `SessionManager`. Source-reviewed (MIT, 26 KB): registers only the `/cd` and `/cd-refresh` slash commands — zero tools, zero model-token footprint, no network, no shell exec. No install.sh config block needed (store path overridable via `PI_CD_HISTORY_STORE_PATH`).

### Changed

- **Public-release preparation.** Benchmark run artifacts (`benchmarks/logs/`, old `benchmarks/results/` runs, a generated HTML dashboard) were removed from the tree and from git history; machine-specific paths were scrubbed from retained docs; LICENSE/NOTICE now name the sole author; the repo `package.json` declares `license`/`repository`/`homepage`. Commit history and messages are otherwise unchanged.
- **Dependency install-scripts allowlist.** npm 11+ blocks dependency lifecycle
  scripts by default; `install.sh` now writes an explicit `allowScripts` map
  (`pi-memory`, `protobufjs`, `@ast-grep/cli`, `@google/genai` — each audited
  as a no-op or binary verifier) into `~/.pi/agent/npm/package.json` before any
  `pi install`/`npm install`, so installs no longer emit the
  `npm approve-scripts --allow-scripts-pending` advisory. Manual
  `npm deny-scripts` entries are preserved.
- **Raised the pi floor to 0.83.0 and bumped 11 pinned packages** — the stack is
  now verified against pi 0.83 (TypeBox 1.3.7 runtime; native llama.cpp `/llama`
  router support since 0.81). `install.sh` enforces >= 0.83.0. Bumped pins:
  `pi-mcp-adapter` 2.11.0→2.18.0, `pi-web-access` 0.15.0→0.18.0,
  `pi-sandbox` 0.6.1→0.6.2, `@xaccefy/pi-xtodo` 0.5.6→0.7.6,
  `pi-render-cache` 1.0.4→1.1.0, `pi-loop-police` 1.13.0→1.14.0,
  `@narumitw/pi-plan-mode` 0.27.0→0.46.0, `@narumitw/pi-goal` 0.27.2→0.46.0,
  `@narumitw/pi-btw` 0.43.0→0.46.0, `pi-lens` 3.8.71→3.8.74,
  `pi-zentui` 0.12.0→0.16.0.
- **Removed the stale better-sqlite3 native rebuild.** The
  `npm rebuild better-sqlite3` step was dead code — `better-sqlite3` is not in
  the dependency tree (pi-memory@0.4.0 replaced pi-hermes-memory and dropped
  it). The `pi_node` discovery now just anchors the LSP-server installs.
- **Removed `pi-llama-cpp`** — superseded by pi 0.81+'s native llama.cpp
  support (`/login llama.cpp` + `/llama`; router mode, which the pi-crust
  llama.cpp machine runs). The installer now exports
  `LLAMA_BASE_URL=http://127.0.0.1:8010` (native env key) instead of writing
  the package's `llamaServerUrl` settings key; the stale `llamaServerUrl`
  key, settings.json registration, and npm dir are pruned. `omlx` unchanged.

## [0.3.0] — 2026-08-01

Dev tooling added: the repo now has a minimal `package.json` (dev-only,
`@types/node` + `typescript` + `markdownlint-cli2`), a `tsconfig.json`, and a
`.markdownlint.json` so editors/LSP and CI can type-check and lint the
TypeScript extensions and docs. `npm run check` = typecheck + md lint + tests.

Subagent stack reinstated: back to the **official `pi-subagents`** (pi.dev)
with **deepseek-v4-flash as the default subagent model**, configured lean for
tokens and turns. `@tintinweb/pi-subagents` is removed from the stack and
pruned from existing installs.

### Added

- **`pine-of-glass@0.9.1`** — observability TUI (contextimate, traceline,
  cachemire, and feature-flagged-off meantime). Verified zero model-token
  footprint against the package source: no `registerTool` anywhere, nothing
  injected into LLM context (cachemire's own docs: "nothing cachemire renders
  enters LLM context, session entries, or exports"). Token/turn tuning
  applied in install.sh:
  - `cachemire.turnSummaryMinCalls: 3` (`~/.pi/agent/pi-cachemire.json`) — the
    default 1 prints a cache ledger line after every user turn; 3 shows it only
    for multi-call turns, cutting per-turn TUI interruptions.
  - `meantime` deliberately left off — feature-flagged (`registerMeantime`
    registers nothing unless `enabled: true`); opt in via
    `{"enabled":true}` in `~/.pi/agent/pi-meantime.json` on request.

### Changed

- **Package swap: `@tintinweb/pi-subagents@0.14.3` → `pi-subagents@0.40.0`.**
  The official package ships 9 builtin agents (scout, researcher, planner,
  worker, reviewer, context-builder, oracle, delegate, advisor) plus chains,
  parallel fan-out, and a fleet view. Reinstated over the fork for its leaner
  settings surface, symlink-following agent discovery, and smaller always-on
  tool schema.
- **`subagents.defaultModel: "opencode-go/deepseek-v4-flash"`** — every
  builtin/package/user agent without its own `model:` frontmatter runs on the
  cheap flash tier instead of inheriting the high-thinking main session model.
- **`subagents.defaultThinking: "low"`** — agents without a `thinking:`
  frontmatter (e.g. `delegate`, the `auditor`) run at low thinking; builtins'
  own deliberate levels (scout low, reviewer/planner/oracle/worker high) are
  left untouched. Bump per-run with `/run <agent>[model=...:high]`.
- **`subagents.defaultExtensions: [pi-opencode-go-cache]`** — spawned
  children do **not** inherit pi-crust's ~25 ambient extensions; the one
  allowlisted extension is the cache stamper (see "Subagent cache coverage
  closed" below), so each child is pi core + its frontmatter `tools:` +
  cache stamping — the single biggest per-spawn token saving with caching
  intact.
- **`toolDescriptionMode: "compact"` restored**
  (`~/.pi/agent/extensions/subagent/config.json`) — always-on `subagent` tool
  schema cut from ~7.7k to ~3.5k chars.
- **Claude agents shim: copies → symlinks.** The official package follows file
  symlinks (the fork rejected them), so `~/.claude/agents/*.md` edits propagate
  without re-running install.sh.
- **`pi-btw@0.4.1` → `@narumitw/pi-btw@0.43.0`.** Same author (Dan
  Bachelder); the scoped package is the actively-maintained successor (narumiruna
  `pi-extensions` monorepo, alongside `@narumitw/pi-plan-mode` and
  `@narumitw/pi-goal`), updated the day of this release vs the standalone
  package stale since June. Cleanup: old `pi-btw` npm dir + settings.json
  entry pruned on re-run.
- **Subagent cache coverage closed**: `subagents.defaultExtensions` now
  allowlists `pi-opencode-go-cache` (the only extension children load).
  Subagent children launch with `--no-extensions`, so without this their
  opencode-go requests missed the fine-grained `cache_control` breakpoints
  - 24h retention the main session gets; multi-turn workers and review loops
  now stay cache-warm. The extension registers zero tools and adds zero input
  tokens, so the lean-children goal is preserved.
- **Removed the custom `cache-prefix-audit` / `cache-metrics` extensions**
  (`extensions/` + stale live copies deleted). pine-of-glass cachemire covers
  both — TTL clock, per-turn ledger, and `/cache` forensics that names the
  culprit on a real miss — with TUI-inline display instead of `notify()`
  popups that stole focus. No useful behavior lost: the sysprompt/tool-array
  change flagging was a false-positive factory (deferred `search_tools`
  loading is cache-preserving on cloud models), and hit-rate totals live in
  cachemire's ledger + the footer CH marker.
- **`summaryModel` → `opencode-go/deepseek-v4-flash`** in `~/.pi/web-search.json`
  — search synthesis now runs on the same cheap flash tier as subagents
  (was `opencode-go/mimo-v2.5-pro`); `workflow: "auto-summary"` unchanged.
- **Cleanup:** `@tintinweb/pi-subagents` npm dir removed and its settings.json
  `packages` entry pruned on re-run.

## [0.2.0] — 2026-07-28

Trial-session release: the caching pass and the edit-format pass closed by
measurement, and a real headless-RPC sandbox gap surfaced.

### Resolved (by measurement → no code change)

- **`cache-tool-churn` → keep `tool-manager`.** Research (pi's
  `wrapRegisteredTool` routes *added* tools through the cache-preserving
  `addedToolNames`/`tool_reference` path, and `search_tools` only adds) plus
  live data (`cache-metrics` showed `cacheWrite=0` across 4–6-turn sessions
  with tools in use) agree. Deferred tool loading does **not** churn the cached
  prefix on `supportsToolSearch`-capable (cloud) models. The prior
  "conflicts with caching, may be removed" caveat in `docs/architecture.md` is
  withdrawn. See `docs/architecture.md` §"Caching shape".
- **`measure-edit-format` → clears.** Real runs
  (`benchmarks/results/measure_edit_format_*.json`) on the opencode-go gateway
  set: glm-5.2 and mimo-v2.5-pro both 3/3 pass, 0 edit errors, 0% retry-output
  share (the >20% reorder threshold is far away). No edit-format bottleneck →
  omp-style hashline edits would buy nothing on this stack. See
  `docs/TRIALS.md`.

### Changed

- **`min-release-age` supply-chain guard removed.** The repo `.npmrc` key was
  disabled (`=0`) but every doc advertised `=1` — doc drift that masqueraded as
  a real guard. Removed for real (2026-07-29, per user request) after it blocked
  a freshly-published valid pin (pi-web-access 0.15.0). Exact version pinning in
  `install.sh` is now the sole supply-chain control; `npm_config_userconfig` is
  still pointed at `.npmrc` so a guard can be re-added there without touching the
  installer. Fixed across `install.sh`, README, `docs/architecture.md`, FUTURE.
  Also corrects a false premise in the prior `[0.2.0]` note below — 0.14.0 was
  pinned believing the guard was active, but it was already off.
- **pi-web-access `0.13.0 → 0.15.0`** + a new `~/.pi/web-search.json` config
  block in `install.sh` (merged idempotently): `provider: "all"` fans every
  query across all eligible providers at once (Exa keyless MCP + TAVILY_API_KEY
  via env, merged/deduped) — the depth + quota-resilience fix (Tavily quota
  exhaustion no longer kills search); `summaryModel: "opencode-go/mimo-v2.5-pro"`
  makes MiMo always synthesize the merged answer; `workflow: "auto-summary"`
  returns MiMo's synthesis directly to the agent (the package default
  `summary-review` would time out in agent-driven use and fall back to a
  deterministic summary, bypassing MiMo). Keys stay in env, not the config
  file. Edit `~/.pi/web-search.json` to override. (Pinned through to 0.15.0 now
  that the guard no longer blocks it.)
- **Added `pi-web-providers@3.5.1` for async deep research only.** Its
  `web_search` / `web_contents` would clash with pi-web-access (same tool names,
  different schemas), so `install.sh` writes `~/.pi/agent/web-providers.json`
  mapping **only** `tools.research` (→ `perplexity` / `sonar-deep-research`);
  `search` and `contents` are left unmapped, so pi-web-providers registers only
  the `web_research` tool — call it directly, it dispatches a background job and
  saves a Markdown report to `.pi/artifacts/research/` on completion. Keeps the
  cold-start tool array minimal. Switch the backend by changing `tools.research`
  to `openai` (o4-mini-deep-research), `exa`, `gemini`, `linkup`, or `valyu`.

### Added

- **Shared web-key env file.** `install.sh` seeds `~/.pi/agent/.env` from the
  new tracked `env.example` on first run (never overwrites an existing one;
  best-effort fills any of the keys already exported in the invoking shell),
  `chmod 600`s it, and appends a one-line `set -a; . ~/.pi/agent/.env; set +a` to
  the shell profile so every shell (and pi's process) inherits the keys. Both
  pi-web-access and pi-web-providers read from it. The example is named
  `env.example` (no leading dot) precisely because pi-sandbox `denyWrite`s
  `.env`/`.env.*` — the visible template dodges the glob.
- `.gitignore` (excludes `.scratch/`, `__pycache__/`, `.npm-verify-cache/`, real
  `.env*`; keeps `env.example`).
- `env.example` — the tracked template (per-provider keys for pi-web-access +
  pi-web-providers; Exa works keyless, every other line optional).
- `benchmarks/measure_edit_format.py --tools <allowlist>` passthrough: forces
  models that avoid `edit` (kimi rewrote files via `bash`/`write`) to use it.
  The allowlist is recorded in the output JSON (`"tools"` field) so constrained
  runs are self-documenting.
- `docs/TRIALS.md` — the live measurement record (moved from `.scratch/`).

### Changed (docs)

- `docs/architecture.md` expanded: caching shape updated with the
  `addedToolNames` finding + live hit-rate data; new sections for the benchmark
  harness, the headless-RPC sandbox gap, and extension-authoring facts absorbed
  from the now-deleted `plan.md`.
- `FUTURE.md` slimmed to open items only; resolved findings and settled roadmap
  decisions moved to `docs/architecture.md`.
- `plan.md` removed (absorbed into `docs/architecture.md`).
- README §"Vendored from little-coder" default tag corrected `v1.11.0` →
  `v1.12.0` (doc drift; `install.sh` already pinned `v1.12.0`) and the session-
  continuity guidance updated to reflect that deferred loading is
  cache-preserving.

### Known issues (open)

- **Headless `pi --mode rpc` sandboxes die in setup** — intermittent
  `Sandbox initialization failed: listen EPERM /tmp/claude/srt-mux-*.sock`
  plus `EPERM ~/.pi-lens/sessionstart.log` abort the RPC subprocess before the
  model gets a turn. Affects any headless run, not just benchmarks. Fix path
  tracked as `headless-rpc-sandbox` in FUTURE.md. See `docs/architecture.md`
  §"Headless RPC sandbox gap".

## [0.1.0] — 2026-07-28

Initial versioned release of the rewritten roadmap + the first concrete
deliverables of the upgrade plan (FUTURE.md §Phase 1-7).

### Added

- `PI_CRUST_VERSION` constant in `install.sh`; this CHANGELOG.
- MIT `LICENSE` and `NOTICE` crediting itayinbarr/little-coder (Apache-2.0
  derivative).
- `extensions/cache-prefix-audit.ts` — hashes the system prompt + tool array
  each turn and surfaces a one-line notice when either changes, making
  cache-invalidation observable. Installed by `install.sh`.
- `extensions/cache-metrics.ts` — surfaces per-session cache hit rate (read /
  write / write-1h / base input / output from `turn_end` usage) in the
  `pi-crust:cache` statusline cell and a summary on `agent_settled`.
  FUTURE.md Phase 1 cache-metrics delivered as a local extension, not a
  `pi-token-burden` patch (which would be overwritten on update).
- `extensions/shipped-loaded-check.ts` — at `session_start`, probes
  `~/.pi/agent/extensions/` for the expected local-extension set and notifies
  on any missing file. The surviving fragment of the old `fix-vendored-loading`
  item, folded into `cold-start-budget`.
- `PI_CACHE_RETENTION=long` persisted to the user's shell profile (reusing the
  OMLX export machinery), with opt-out via `PI_CRUST_NO_CACHE_RETENTION=1`.
- `tests/installer.smoke.test.mjs`, `.shellcheckrc`, and
  `.github/workflows/ci.yml` (shellcheck + `node --test`).
- `docs/architecture.md` documenting the layering + runtime-alignment/npm-override
  mechanism.

### Changed

- Phase 0 maintenance bumps (all verified present on the npm registry):
  `@tintinweb/pi-subagents` 0.14.2 → 0.14.3; `@narumitw/pi-goal` 0.24.0 →
  0.27.2; `@narumitw/pi-plan-mode` 0.24.0 → 0.27.0; `@xaccefy/pi-xtodo`
  0.5.4 → 0.5.6; `pi-agent-browser-native` 0.2.71 → 0.2.72; `pi-sandbox`
  0.6.0 → 0.6.1.
- little-coder vendoring hardened (`harden-vendoring`): `LC_REF` bumped
  v1.11.0 → v1.12.0; each fetched file sha256-verified against a pinned
  checksum (fail-loud on mismatch/missing path); the tool-name `sed` transform
  is now checked (errors if an expected pattern is absent upstream). An
  overridden `LC_REF` skips checksums with a printed notice.
- `extensions/local-hardening-toggle.ts` added (`runtime-hardening-toggle`):
  at `session_start`/`model_select` it classifies the active model (local
  provider set + contextWindow ≤ 64k heuristic) and advises via statusline /
  warning when interceptors are loaded but a cloud model is active (or vice
  versa). The installer writes `PI_CRUST_LOCAL_HARDENING_ACTIVE=1` to the shell
  profile when it fetches the interceptors, which the toggle reads.
- `FUTURE.md` rewritten: 36 prior items evaluated, obsolete ones dropped
  (`lsp-ops-gap`, `structural-edit` — pi-lens already delivers; `command-
  permission-gate`, `ship-skills`, `evaluate-omp-adoption`, etc.), remaining
  work reordered behind two measurements (cache hit rate; edit-format failure
  rate). `evidence-ledger` marked "evaluate later" per user direction. See
  FUTURE.md §"Obsolete".

### Notes

- pi-crust has since replaced `@xynogen/pix-ask` with `pi-questions@0.3.4`
  (fixed the questionnaire errors that prompted the pix-ask investigation) and
  added `pi-loop-police@1.13.0` (a maintained loop guard), so the custom
  `loop-guard.ts` experiment is not pursued.
- Pre-1.0: major phase releases may shift behavior; re-verify by booting the
  stack after each bump.
