# Changelog

All notable changes to pi-crust. Versions are declared by the `PI_CRUST_VERSION`
constant in `install.sh` and tagged on git. The format is based on Keep a
Changelog; this project adheres to Semantic Versioning while pre-1.0 (any
phase may change behavior).

## [Unreleased] — 2026-08-27

### Changed

- **Context-continuation bench verdict (trial-driven, 2026-08-29): no plugin adopted.** 36 trials
  across two backends (`opencode-go/deepseek-v4-flash`, `llama.cpp/kat-coder` @ 32K) and two tasks
  (`continuity`, `continuity-hard`): the config-layer fix alone (window caps, overflow-pattern patch,
  reserve/keep tuning) passes 12/12; `pi-vigilant` and `pi-context-prune` add no measurable benefit at
  n=3; `pi-continue` is 0/6 on flash (consistent abort — its proof-verified resume races the harness
  overflow-recovery retry) and 2/3 on kat-coder. Bench kept in `benchmarks/agent-evals`
  (tasks/continuity*, `run-context-bench.sh`, `setup-context-arms.sh`) for re-runs.

### Added

- **Small-context (32–64K) overflow resilience** (unreleased). The opencode-go
  `zen/go` models in pi's registry overstate their window (1M for `glm-5.2`/
  `deepseek-v4-flash`, 256K for `hy3`) while the gateway enforces ~32–64K, so
  auto-compact and overflow detection never fired before the real limit — and the
  gateway's "Context size has been exceeded" error matched no built-in overflow
  pattern, so pi retried then hard-failed mid-turn instead of compact-and-retry.
  The installer now:
  - **Corrects model metadata** (`~/.pi/agent/models.json`:
    `providers["opencode-go"].modelOverrides`) — `contextWindow` (32000 floor) +
    `maxTokens` (12288) per model, so the compaction trigger, overflow detection,
    and the `/supi-context` gauge read reality and pi stops sending 131K/384K
    `max_tokens`/thinking budgets. Raise via `PI_CRUST_CONTEXT_WINDOW=64000`
    (global) or `PI_CRUST_MODEL_CONTEXT_WINDOW_<ID>` (per model).
  - **Right-sizes compaction** (`settings.json` → `compaction`:
    `reserveTokens: 10000`, `keepRecentTokens: 6000`, env-overridable). pi's
    16K/20K defaults caused an endless post-compact re-compact loop at 32K.
  - **Patches the overflow patterns** — inserts
    `/context size(?: has been)? exceeded/i` into pi's bundled `OVERFLOW_PATTERNS`
    (`dist/bundle/chunks`), checksum-guarded against the verified pi 0.84.3 binary
    and idempotent, so a mid-turn spike triggers compact-and-retry instead of a hard
    fail. On a pi upgrade, refresh the PINNED hash in `install.sh` (or rely on the
    corrected threshold; the chunk mismatch warns and skips rather than corrupting).
  - **Adds `pi-smart-compact@9.5.0`** for higher-fidelity, state-preserving
    summaries on the tight window.
  - **llama.cpp hardening** — pi's llama.cpp provider sets
    `contextWindow = meta.n_ctx ?? meta.n_ctx_train ?? 128000` and
    `maxTokens = contextWindow` (`toPiModel`), so on a 32K box either the window
    is unknown (fallback 128000 → auto-compact never fires) or `max_tokens = n_ctx`
    lets a long generation fill the KV cache mid-stream ("Context size has been
    exceeded"). The overflow-pattern patch above converts that error to
    compact-and-retry; in addition, install.sh now applies
    `providers["llama.cpp"].modelOverrides` (capped `maxTokens`, optional declared
    `contextWindow`) to every llama.cpp model id declared in `models.json` plus
    `PI_CRUST_LLAMA_MODEL_IDS`, driven by `PI_CRUST_LLAMA_CONTEXT_WINDOW` /
    `PI_CRUST_LLAMA_MAX_TOKENS`.

- **opencode-go DeepSeek cache compat** (`~/.pi/agent/models.json`: `providers["opencode-go"].compat`):
  `supportsLongCacheRetention: true` + `sendSessionAffinityHeaders: true` on
  install (idempotent `??=`-merge, manual `false` opt-outs preserved). The
  built-in provider's compat already carries `thinkingFormat`/
  `requiresReasoningContentOnAssistantMessages` but not the two cache flags, so
  pi-ai skipped `prompt_cache_retention:"24h"` (under `PI_CACHE_RETENTION=long`)
  and session-affinity headers on openai-completions, and pi-cache-optimizer
  warned every boot. Provider-level (not model-level) so every opencode-go model
  benefits; auth inherits from the built-in — no credentials written. Also
  fixes the `Invalid models.json schema: providers: must have required
  properties providers` boot error: the root schema requires `providers`
  (`ModelsConfigSchema`), and the installer previously left a fresh file as
  `{}` — pi rejects the whole file (models.json silently ignored), which would
  have defeated this override too. The omlx cleanup merge now seeds
  `providers: {}` first.

- **Extension shortcut deconfliction**: pi-slopchop's `alt+s` (overlapping
  pi-sandbox's hard-coded sandbox toggle) is rebound to `alt+c` via
  `~/.pi/agent/extensions/slopchop.json`, and pi-autoresearch's
  `ctrl+shift+f` fullscreen-dashboard (which was shadowing pi's built-in
  transcript search) is rebound to `ctrl+shift+d` via
  `~/.pi/agent/extensions/pi-autoresearch.json`. Both installer merges use
  undefined-checks (not `??=`), so a manual rebind — or a `null` opt-out for
  autoresearch — survives re-runs. Verified conflict-free against the full
  built-in TUI/app keybinding table and every extension in the stack.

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
