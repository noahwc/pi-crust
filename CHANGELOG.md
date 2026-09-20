# Changelog

All notable changes to pi-crust. Versions are declared by the `PI_CRUST_VERSION`
constant in `install.sh` and tagged on git. The format is based on Keep a
Changelog; this project adheres to Semantic Versioning while pre-1.0 (any
phase may change behavior).

## [Unreleased] — 2026-09-19

### Changed

- **UI extension swapped: `pi-zentui@0.21.0` → `pi-open-tui@0.3.6` (2026-09-19).**
  pi-open-tui brings the header (model/thinking/cwd), a responsive Starship-style
  footer (Git state, runtime, context, cost), a rounded editor with model metadata,
  prompt-box user messages, turn telemetry (TPS/TTFT/stalls), and a thinking peek
  ticker; settings persist to `~/.pi/agent/open-tui.json` and the installer now
  prunes the old package from `packages` (`npm:pi-zentui@`) and `node_modules`.
  Peers `@earendil-works/pi-* >=0.81` — below `min_pi_version` 0.85.1, so no bump.
  Extension entry moves from `+extensions/zentui/index.ts` to
  `+extensions/open-tui/index.ts` (written by `pi install` from the package's
  `pi.extensions` field). Peer-lib comment, README/parity docs, and the bench
  verify-keep list updated accordingly.

- **Compaction engine is now switchable, and `pi-blackhole` is the default
  (`PI_CRUST_COMPACTION=blackhole|smart|native`, 2026-09-19).** pi's extension
  runner keeps the **last** non-cancel `session_before_compact` result
  (`dist/core/extensions/runner.js`), and CLI `-e` paths load *before* settings
  `packages` — so two compaction engines silently race on load order and the
  registered package always beats `-e`. The installer now registers exactly one
  and prunes the other's node_modules; `install.sh` also writes
  `~/.pi/agent/pi-blackhole/pi-blackhole-config.json` (`memory:true` on
  `opencode-go/deepseek-v4-flash` workers, `midRunCompaction:"off"`, and a
  hand-tuned `pi-crust` window curve `0.65 @32K → 0.80 @64K → 0.85 @128K →
  0.70 @1M` replacing blackhole's shipped `0.90 @32K → 0.40 @1M`).
  - **Why:** the engine A/B (flash @32K, n=3 × both continuity tiers, 18 trials)
    put the three engines at pass-rate parity (blackhole 6/6, smart-compact 6/6,
    pi-native 5/6) while blackhole's compactions cost **0 summary LLM tokens** vs
    ~1.7k in + ~1.5k out each — and its trigger is the only one that scales with
    the model's window, which is the stated requirement (one config for a 1M cloud
    model and a 32–64K local box). Full method + numbers in
    `benchmarks/agent-evals/CONTEXT-BENCH.md` §"Engine A/B".
  - **Bench tooling:** new `drivers/bench-agent-dir.sh` (symlink farm of
    `~/.pi/agent` with a filtered `settings.json`, so an arm can drop one engine
    without touching daily config), `pi-native`/`blackhole` arms in
    `drivers/run-pi.sh`, `PI_BENCH_ARMS`/`PI_BENCH_CONTEXT_WINDOW` in
    `run-context-bench.sh` + `drivers/setup-context-arms.sh`, and a collator that
    honours `AGENT_EVALS_RESULTS`.
  - **Pins:** `pi-blackhole@0.5.6` (was 0.5.5 until the same release upgraded pi —
    0.5.6 requires `@earendil-works/pi-* >=0.85.1`).
    kat-coder wall-clock (the deterministic-compaction win on a decode-bound box)
    is still unmeasured — the llama.cpp server was down.

- **pi upgraded to 0.86.0; every extension pin refreshed (2026-09-19).**
  `min_pi_version` 0.84.3 → **0.85.1** (the highest peer floor in the new set:
  `pine-of-glass@0.12.0` and `pi-blackhole@0.5.6` both declare
  `@earendil-works/pi-* >=0.85.1`); the stack is verified against **pi 0.86.0**
  (`npm install -g --ignore-scripts @earendil-works/pi-coding-agent@0.86.0`).
  17 of 26 pins were behind; all 26 are now current:

  | package | was → now |
  | --- | --- |
  | pi-mcp-adapter | 2.27.0 → 2.34.0 |
  | pi-web-access | 0.25.0 → 0.30.0 |
  | pi-subagents | 0.56.0 → 0.70.0 |
  | pi-sandbox | 0.6.5 → 0.6.8 |
  | @juicesharp/rpiv-ask-user-question | 2.7.1 → 2.10.1 |
  | pi-experiences | 0.1.63 → 0.1.65 |
  | @narumitw/pi-goal | 0.54.0 → 0.54.7 |
  | pi-lens | 4.1.2 → 4.2.1 |
  | @ff-labs/pi-fff | 0.10.5 → 0.10.6 |
  | pi-cache-optimizer | 2.8.6 → 2.8.10 |
  | @mrclrchtr/supi-bash-timeout | 6.0.0 → 7.1.0 |
  | @mrclrchtr/supi-context | 6.0.0 → 7.1.0 |
  | pine-of-glass | 0.10.2 → 0.12.0 |
  | @narumitw/pi-btw | 0.55.3 → 0.60.1 |
  | pi-autoresearch | 1.6.2 → 1.8.1 |
  | pi-agent-browser-native | 0.5.0 → 0.6.15 |
  | pi-vision-handoff | 0.10.0 → 0.10.4 |
  | pi-blackhole | 0.5.5 → 0.5.6 |

  **Re-verified before bumping** (the config surface install.sh writes is
  unchanged in every new version): pi-subagents still reads
  `subagents.defaultModel/defaultThinking/defaultExtensions` from settings and
  `toolDescriptionMode` from `extensions/subagent/config.json`; pine-of-glass
  still reads `turnSummaryMinCalls` from `pi-cachemire.json`; pi-sandbox still
  takes `allowWrite`/`denyWrite`; pi-slopchop's `globalShortcut`, pi-autoresearch's
  `shortcuts.fullscreenDashboard`, `~/.pi/web-search.json`
  (`provider`/`summaryModel`/`workflow`) and `web-providers.json`
  (`tools.research`, `providers.perplexity`) all still resolve. Full-tree
  resolution was dry-run for pi 0.86.0 (435 packages, no ERESOLVE — `pi install`
  already passes `--legacy-peer-deps`, which is what absorbs the stale
  `pi-stop` peer range `^0.74.0`).
  - **Overflow-pattern patch re-pinned for 0.86.0:** the chunk hash moved from
    `0d162b10…` to `8091e2b1…` (`chunk-7YM6BE7Y.js`; the same `sed` still applies —
    the `context[_ ]length[_ ]exceeded` entry and its trailing comma are unchanged,
    confirmed with `node --check` on a patched copy). Without this the installer
    would print "pi changed; NOT patching" and the zen/go
    "Context size has been exceeded" recovery would regress.

- **little-coder vendoring split into two tiers; `LC_REF` bumped v1.18.0 → v1.20.0;
  `checkpoint` added (2026-09-19).** The vendored set was all-or-nothing
  behind `PI_CRUST_LOCAL_HARDENING=1`, which meant the two guards that are useful
  on *any* model were off unless you were driving a small local one.
  - **Always on** — `_shared/intervention.ts`, `output-parser`,
    `quality-monitor`, `checkpoint`. Each fires only on a *detected* failure
    (empty response, hallucinated tool name, verbatim repeated tool call,
    malformed args, fenced/prose tool call) or is a silent best-effort file
    backup, so they are quiet on a healthy cloud turn.
  - **Opt-in** (`PI_CRUST_LOCAL_HARDENING=1`, unchanged gate) — `read-guard`,
    `context-watchdog`. These inject harness-intervention messages mid-run and
    `context-watchdog` can wedge a live session on a mid-run compaction
    (oh-my-pi#4786).
  - **`checkpoint` is new** — a pre-edit backup net: copies a file to
    `~/.little-coder/checkpoints/<session>/` before `write`/`edit` touches it
    (first-write-wins; `.absent` sentinel for new files). It is *not* rewind — no
    restore command, no conversation state, and no pruning, so README documents
    the unbounded growth and the one-line cleanup. The README "checkpoint/rewind"
    known gap is narrowed to rewind only, with the vetted MIT candidates listed.
  - **Turning the opt-in tier off now fully reverts it.** The installer now
    removes only the opt-in dirs (the always-on tier is refetched either way)
    *and* strips the stale `PI_CRUST_LOCAL_HARDENING_ACTIVE` export from the shell
    profile — previously it was left behind, so `local-hardening-toggle.ts` kept
    reporting the interceptors as loaded after a hardening-off re-install.
  - **The pin bump fixed a latent breakage.** v1.20.0's `context-watchdog` grew a
    `./local-estimate.ts` dependency that the installer did not fetch (v1.18.0 was
    self-contained), so the extension would have failed to load silently. That
    file is now fetched and checksummed; `output-parser` and `context-watchdog`
    checksums were refreshed for v1.20.0.
  - **Bash-3.2 safety.** The fetch loop now runs on every install, so the
    `declare -A` checksum map was replaced with flat `rel/path|sha256` lists — an
    associative array would have forced bash 4 onto the default path.
  - **Companions updated.** `local-hardening-toggle.ts` now advises on the opt-in
    tier only (the failure-gated tier needs no advisory); `shipped-loaded-check.ts`
    now asserts the always-on vendored files exist at boot, closing the "silent
    fetch failure" hole for a tier that is no longer optional. Docs: README
    vendored section (tier table + checkpoint caveats), `docs/architecture.md`,
    `FUTURE.md`, and `NOTICE` (whose ref tag had been stale at v1.11.0).

- **opencode-go model overrides are opt-in only (2026-09-19).** The 32K floor +
  12288 `maxTokens` blanket override on all 20 opencode-go ids was removed — it
  existed to handle small constrained models gracefully, not as a default for
  cloud models. `install.sh` now writes nothing to
  `providers["opencode-go"].modelOverrides` unless `PI_CRUST_CONTEXT_WINDOW` /
  `PI_CRUST_MAX_TOKENS` / `PI_CRUST_MODEL_CONTEXT_WINDOW_<ID>` are set.
  Motivated by the FrontierHarness Eval reading: the harness is measured on the
  route it is installed against, so a blanket 32K window capped a ~1M-token
  gateway route to a fraction of the baseline's context on the long-horizon tasks
  that decide the benchmark. Details:
  - **Opt in, don't inherit.** Setting `PI_CRUST_CONTEXT_WINDOW=64000` (or a
    per-model `PI_CRUST_MODEL_CONTEXT_WINDOW_<ID>`) writes `contextWindow` and
    defaults `maxTokens` to `min(12288, window)` unless `PI_CRUST_MAX_TOKENS`
    overrides it — a declared window without an output cap is the failure mode
    the block exists to prevent (pi falls back to the registry `maxTokens` and
    the gateway rejects the request).
  - **Stale-config cleanup.** Values this installer wrote before (the exact
    `32000`/`12288` pair) are stripped when no knob re-applies them. Hand-written
    values, other ids, and a user's own `maxTokens` are never touched, and a knob
    replaces a legacy value but not a value the user set. The previous revision
    of this change deleted the whole `modelOverrides` object, which would have
    silently discarded user-authored entries.
  - **Unmatched per-model knobs now warn** instead of silently doing nothing when
    the id is missing from the managed list.
  - The llama.cpp small-local-model caps (`PI_CRUST_LLAMA_CONTEXT_WINDOW` /
    `PI_CRUST_LLAMA_MAX_TOKENS`, applied to declared llama.cpp model ids) are
    unchanged — and now run unconditionally (previously nested inside the
    overflow-patch branch, so they were skipped whenever the patch was already
    applied or the chunk wasn't found).
  - Docs corrected: `docs/architecture.md` no longer describes the 32K floor as
    current behavior, and README §small-context frames the caps as an opt-in for
    routes that enforce less than their registry entry declares.

- **`pi-package-updater` dropped (2026-09-19).** The startup notifier fired ~22
  npm registry fetches per boot for a `/updates` pager that went unused. Removed
  from the package list, pruned from `settings.json` (`stalePrefixes`) and from
  `~/.pi/agent/npm/node_modules` (`cleanup_paths`) so a re-install actually
  uninstalls it. Update checking is now manual (registry check + pin bump in
  `install.sh`); the vendored `extensions/updates.ts` it had replaced was retired
  2026-07-19, so no update-notifier ships at all. README (stack table 29 → 28
  packages, boot-cost note, §update notifications) and the three
  `docs/*-equivalent.md` parity rows updated.

- **Context-continuation bench verdict (trial-driven, 2026-08-29): no plugin adopted.** 36 trials
  across two backends (`opencode-go/deepseek-v4-flash`, `llama.cpp/kat-coder` @ 32K) and two tasks
  (`continuity`, `continuity-hard`): the config-layer fix alone (window caps, overflow-pattern patch,
  reserve/keep tuning) passes 12/12; `pi-vigilant` and `pi-context-prune` add no measurable benefit at
  n=3; `pi-continue` is 0/6 on flash (consistent abort — its proof-verified resume races the harness
  overflow-recovery retry) and 2/3 on kat-coder. Bench kept in `benchmarks/agent-evals`
  (tasks/continuity*, `run-context-bench.sh`, `setup-context-arms.sh`) for re-runs.

### Added

- **Small-context (32–64K) overflow resilience** (unreleased). Some opencode-go
  `zen/go` routes enforce a smaller window than the registry declares (1M for
  `glm-5.2`/`deepseek-v4-flash`, 256K for `hy3`), so auto-compact and overflow
  detection never fired before the real limit — and the gateway's "Context size
  has been exceeded" error matched no built-in overflow pattern, so pi retried
  then hard-failed mid-turn instead of compact-and-retry. The installer:
  - **Corrects model metadata (opt-in)** — see the Changed entry above:
    `providers["opencode-go"].modelOverrides` is written ONLY when an env knob
    asks for it (`PI_CRUST_CONTEXT_WINDOW` / `PI_CRUST_MAX_TOKENS` globally,
    `PI_CRUST_MODEL_CONTEXT_WINDOW_<ID>` per model). Where a route enforces less
    than its registry entry declares, opting in makes the compaction trigger,
    overflow detection, and the `/supi-context` gauge read reality and stops pi
    sending 131K/384K `max_tokens`/thinking budgets.
  - **Right-sizes compaction** (`settings.json` → `compaction`:
    `reserveTokens: 10000`, `keepRecentTokens: 6000`, env-overridable). pi's
    16K/20K defaults caused an endless post-compact re-compact loop at 32K.
  - **Patches the overflow patterns** — inserts
    `/context size(?: has been)? exceeded/i` into pi's bundled `OVERFLOW_PATTERNS`
    (`dist/bundle/chunks`), checksum-guarded against the verified pi binary
    (hash re-pinned for pi 0.86.0 — see the Changed entry above) and idempotent, so
    a mid-turn spike triggers compact-and-retry instead of a hard
    fail. On a pi upgrade, refresh the PINNED hash in `install.sh` (or rely on the
    corrected threshold; the chunk mismatch warns and skips rather than corrupting).
  - **Adds `pi-smart-compact@9.5.0`** for higher-fidelity, state-preserving
    summaries on the tight window. *Superseded 2026-09-19: the default compaction
    engine is now `pi-blackhole` (see the Changed entry above); pi-smart-compact
    stays available via `PI_CRUST_COMPACTION=smart`.*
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
