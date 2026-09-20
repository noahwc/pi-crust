# pi-crust

A curated [pi.dev](https://pi.dev) harness stack, loosely modeled on [LazyPi](https://lazypi.org/) but re-selected against three criteria (checked 2026-07-13):

- **>250 npm downloads/week** — widely used enough to trust
- **Actively maintained** — recent releases, multiple versions
- **Token-efficient and reliable** — Claude Code-like usability without the bloat

```bash
./install.sh
```

Re-run anytime; `pi install` skips what's already installed. Every package is **pinned to an exact version** — the last stack verified end-to-end (clean install + boot + model call). To upgrade, bump a pin, re-run, and re-verify.

**Docs:** [`CHANGELOG.md`](CHANGELOG.md) (versioned releases) · [`docs/architecture.md`](docs/architecture.md) (layers, runtime alignment, caching shape, benchmark harness, settled decisions) · [`docs/TRIALS.md`](docs/TRIALS.md) (live measurement logs) · [`FUTURE.md`](FUTURE.md) (open work).

**For contributors:** `npm run check` runs the full local gate — `tsc --noEmit` type-check of the extensions (`@types/node` from the dev-only `package.json`), markdownlint over README + docs (`.markdownlint.json`), and the node:test suite. install.sh itself is shellchecked in CI.

## Prerequisites (manual)

The script checks these and exits if missing:

- **pi >= 0.85.1** — `npm install -g --ignore-scripts @earendil-works/pi-coding-agent` (`--ignore-scripts` per pi's supply-chain guidance). The stack is verified against pi 0.86.0; the floor is the highest peer requirement in the pinned extension set (pine-of-glass 0.12.0 and pi-blackhole 0.5.6 declare `@earendil-works/pi-* >=0.85.1`), and `install.sh` refuses to run on older pi. **After upgrading pi, re-run `./install.sh`** — it re-aligns the extension runtime to the new pi/pi-tui and re-applies the overflow-pattern patch, whose pinned chunk hash is version-specific (it prints `pi changed; NOT patching` if the hash no longer matches). If you have pi under multiple node installs (nvm + homebrew), upgrade the one that wins on `PATH` — `head -1 $(which pi)` is `#!/usr/bin/env node`, so pi runs under your PATH node.
- **Node.js 22.19+** — pi-experiences' engine floor; the script's config steps also use `node`.
- **ripgrep** — `brew install ripgrep`. pi's builtin `grep` tool spawns `rg`, and pi-rtk-optimizer groups `rg` results.

Good to know before first run:

- **Supply-chain control = exact version pinning.** Every package in `install.sh` is pinned to an exact version (the last stack verified boot + smoke test); there is no `min-release-age` guard — it was removed (2026-07-29) after it blocked a freshly-published valid pin. `install.sh` still wires `npm_config_userconfig` at the repo's [`.npmrc`](.npmrc) (kept as a stable hook), so re-adding a guard there (e.g. `min-release-age=1`) applies to every `pi install` without touching the installer. To upgrade a package: bump its pin in `install.sh`, re-run, re-verify.
- **First boot is slow (~4 min)** — one-time indexing (memory index, fff cache, TS extension transpile). Subsequent boots take seconds.

**Boot/CPU notes:** pi-memory's `qmd embed` runs in `background` mode (the default — semantic/deep memory search depends on it). It's incremental: it embeds only new/changed chunks and no-ops in under a second when current; the only one-time cost is the initial embedding-model download. Remaining boot costs to know about: `@ff-labs/pi-fff` scans cwd **and your home dir** on every start (`enableHomeDirScanning` is hard-coded upstream; the frecency DB makes repeat scans incremental), pi re-transpiles all TS extensions via jiti on every boot under Node (the Bun binary avoids this).

- **Figma MCP connection errors at boot are harmless** — the official Dev Mode server (127.0.0.1:3845) is only up while the Figma desktop app runs.

The script also applies token-efficiency config defaults:

- **Heavy/situational tools are deferred, not hard-disabled** — the vendored `tool-manager.ts` extension rebuilds the active tool set on session start (workhorse tools active, the rest registered-but-parked) and pi's native deferred tool loading brings a parked tool back via `search_tools` on demand. That replaced the old `extensions: ["!**"]` blanket disable (which cost the same whether the tool was used or not). The heavy packages — `pi-agent-browser-native`, `pi-vision-handoff`, `pi-autoresearch` — stay installed and re-enable mid-session via `pi config` or `search_tools`.
- **pi-subagents compact tool description** (`~/.pi/agent/extensions/subagent/config.json`) — `toolDescriptionMode: "compact"` cuts the always-on `subagent` tool schema from ~7.7k to ~3.5k chars.
- **pi-subagents lean delegation defaults** (`subagents` block in `~/.pi/agent/settings.json`) — `defaultModel: "opencode-go/deepseek-v4-flash"` (cheap flash tier for every subagent without its own `model:`), `defaultThinking: "low"` (builtins' own deliberate levels untouched), and `defaultExtensions: []` (children launch with `--no-extensions` — prompt caching comes from pi-ai natively: `prompt_cache_key` + retention on openai paths and `cache_control` on anthropic-messages, plus main-session `pi-cache-optimizer`). Per-run overrides: `/run worker[model=...:high] "..."`.
- **pine-of-glass: verified zero model-token cost** — the observability TUI (contextimate/traceline/cachemire) registers no tools and injects nothing into LLM context (cachemire's own docs: "nothing cachemire renders enters LLM context, session entries, or exports"). `/contextimate`, `/cache`, `/pace` are slash commands that cost nothing unless invoked. `meantime` stays off by default (feature-flagged; `{"enabled":true}` in `~/.pi/agent/pi-meantime.json` to opt in). `cachemire` is tuned to print its per-turn ledger only on multi-call turns (`turnSummaryMinCalls: 3` in `~/.pi/agent/pi-cachemire.json`) to cut TUI noise.
- **Official Figma MCP pinned to proxy-only** (`directTools: false` in `~/.pi/agent/mcp.json`) — @pi-stef/figma is the direct-tool path; the official Dev Mode server stays reachable through the `mcp` proxy tool without registering its ~10 tool schemas alongside.
- **Dependency install-scripts allowlist** — npm 11+ blocks dependency lifecycle scripts by default; `install.sh` re-allows only the audited set (`pi-memory`, `protobufjs`, `@ast-grep/cli`, `@google/genai`) via `allowScripts` in `~/.pi/agent/npm/package.json`. Each is a verified no-op or binary verifier (audited 2026-08-02) — no postinstall step is load-bearing for the stack.

It also shims your Claude Code assets into pi (each step skipped if the source doesn't exist):

- **Skills** — `~/.claude/skills` is added to pi's `skills` paths in `~/.pi/agent/settings.json`. Both use the same Agent Skills `SKILL.md` standard; pi ignores unknown frontmatter fields.
- **Agents** — `~/.claude/agents/*.md` are symlinked into `~/.pi/agent/agents/claude/` for pi-subagents (same `name`/`description`/`tools`/`model` frontmatter). The official pi-subagents package follows file symlinks (no re-run needed to pick up edits); the previous `@tintinweb` fork rejected them and required copies. Caveats: Claude tool names (`Read`, `Bash`) and model aliases (`sonnet`) may not resolve to pi equivalents — remove or adjust those fields if a shimmed agent misbehaves.
- **CLAUDE.md** — project-level `CLAUDE.md` files (cwd + parent dirs) already work natively. Globally, `~/.claude/CLAUDE.md` is symlinked as `~/.pi/agent/CLAUDE.md` unless an `AGENTS.md`/`CLAUDE.md` already exists there (`AGENTS.md` wins if both exist). Caveat: Claude's `@file.md` import syntax is not expanded by pi.

And it installs an **`auditor` subagent** (`~/.pi/agent/agents/pi-crust/auditor.md`) — a read-only reviewer with only `read, grep, find, ls` (no bash/edit/write), safe on untrusted diffs and lean per the Terminal-Bench lesson that fewer tools sharpen tool selection. Use it via `/run auditor "Review this diff"` or let pi-subagents dispatch it.

Recommended (manual, from the official pi docs):

- `PI_CACHE_RETENTION=long` is now **applied automatically** by `install.sh` (exported to your shell profile, reusing the OMLX machinery). Opt out with `PI_CRUST_NO_CACHE_RETENTION=1 ./install.sh`. Docs of the tradeoff and the **session-continuity** guidance below.
- Global conventions live in `~/.pi/agent/AGENTS.md` (pi also walks up parent dirs for `AGENTS.md`/`CLAUDE.md`).
- Read-only top-level sessions: `alias pi-review='pi --tools read,grep,find,ls'` — no write/edit/bash, safer and leaner for large PR review.
- Route models per workload: strong model + `--thinking high` for architecture/debugging, cheap model for routine edits (per-run: `/run worker[model=claude-haiku-4-5] "..."`). Subagents already default to `opencode-go/deepseek-v4-flash` at `low` thinking via the installer (see above); bump per-run or with `subagents.agentOverrides.<agent>.model` in settings. Compaction is on by default and now costs no model call (deterministic `compile()` + observational memory; `keepRecentTokens: 6000` on the constrained floor) — see §Small/constrained context windows.
- **OpenCode Go**: after `pi install`, run `/login` → **Use a subscription** → **OpenCode Go** and paste your API key. pi-ai natively stamps prompt caching on every route (`prompt_cache_key` + 24h retention on OpenAI-compatible, `cache_control` on anthropic-messages), and `pi-cache-optimizer` keeps the system prompt stable for maximal prefix hits — no extra config needed.

### Prompt caching & session continuity

pi-ai stamps `cache_control` on three breakpoints in order: **system prompt → tool definitions → conversation**. A cached prefix is re-read at ≈0.1× base; a cache miss re-pays a write premium on the whole prefix at its current size. So the goal is **prefix size × cache miss rate**, not prefix size alone — a big stable prefix that always cache-hits is cheap.

**Prompt caching is pi-ai-native + optimizer-stabilized.** pi-ai itself sends `prompt_cache_key` + 24h retention on OpenAI-compatible requests (openai-completions/responses) and stamps `cache_control` breakpoints on anthropic-messages. `pi-cache-optimizer@2.8.6` (jiangge, MIT, zero deps) keeps the system prompt ordered stably and provides an OpenAI-compatible cache-key fallback, so the request prefix stays cache-warm (bench: default prefix 34K→7.3K tokens after tool-surface curation; ttt 30s / $0.0016, zero prefix-bloat runs — benchmarks/agent-evals/EXPERIMENTS.md). A previously vendored `opencode-go-cache` fork was removed as redundant — pi-ai natives the keys/retention and `cache_control`.

Cache observability comes from **pine-of-glass cachemire** — a cache TTL clock above the editor, a per-turn ledger (shown on multi-call turns), and `/cache` forensics that names the culprit on a real miss (TTL expiry, compaction, model switch, system-prompt edit, tool-list change). The custom `cache-prefix-audit` / `cache-metrics` extensions were **removed**: cachemire covers both, and its display is TUI-inline rather than popup notifications that steal focus.

Session-continuity guidance (workflow, not code):

- **Subagents stay cache-warm natively.** pi-subagents children launch with `--no-extensions`; prompt caching is pi-ai-native (keys/retention + `cache_control`), so nothing extra is allowlisted. Children stamp their own session key, so their first turn misses the parent's cache — a known cross-session-key improvement, not yet implemented.

- **Prefer `/resume` over a fresh session** for related work. `prompt_cache_key` derives from the **sessionId**, so a fresh session is always cold even for the same repo and an identical prefix; `/resume` reuses the key and keeps the warm cache.
- **Choose your model before the context gets deep.** Switching mid-session (Ctrl+P, `/model`) moves to a different cache namespace — the prefix you'd built is cold from the switch onward. Route by role at session start where possible.
- **Deferred tool loading is cache-safe** on cloud models: `search_tools` adds tools via pi's `addedToolNames`/`tool_reference` path, which does **not** rewrite the cached tool segment (verified in the pi dist; confirmed by live 2026-07 measurements showing `cacheWrite=0` across multi-turn sessions with tools in use). Late-registering *MCP servers* are the real cache risk — they append tool definitions after turn 1 and force a prefix re-write. If you suspect churn, check cachemire's `/cache`.
- **Tradeoff of `PI_CACHE_RETENTION=long`**: 1 h cache writes cost more than 5 min writes (Anthropic ≈2× vs 1.25× base), so `long` wins on sessions with think-time gaps between turns and loses on rapid-fire short ones. It's on by default; opt out with `PI_CRUST_NO_CACHE_RETENTION=1 ./install.sh`.

See `docs/architecture.md` §"Caching shape" for the verified dist behavior and the `cache-tool-churn` closure (deferred loading keeps the cache warm; `docs/TRIALS.md` has the live numbers).

### Small / constrained context windows (32K–64K)

pi's model registry can overstate a gateway's real window — the opencode-go `zen/go`
entries declare up to 1M tokens while the gateway enforces ~32–64K. When pi believes
the window is huge, auto-compact (`contextWindow - reserveTokens`) and silent-overflow
detection never fire before the server rejects the request, and a provider overflow
error that matches no built-in pattern ("Context size has been exceeded") is retried
then hard-fails instead of compact-and-retry. The installer addresses the failure
class at four layers (idempotent `??=`-merges; cache-safe — the stable prompt
prefix from `pi-cache-optimizer` is untouched, compaction only rewrites the prefix
when it genuinely must):

- **Corrected model metadata (opt-in)** — opencode-go models keep their
  registry-declared windows and default `maxTokens`; the installer writes nothing
  to `models.json` → `providers["opencode-go"].modelOverrides` unless you opt in.
  If a gateway enforces a smaller window than its registry entry declares (the
  compaction trigger, overflow detection, and the `/supi-context` gauge under-read,
  then "Context size has been exceeded" mid-turn with no recovery), set
  `PI_CRUST_CONTEXT_WINDOW=64000` (global, with `PI_CRUST_MAX_TOKENS`) or
  `PI_CRUST_MODEL_CONTEXT_WINDOW_<ID>` (per model; id uppercased, non-alnum → `_`).
- **Right-sized compaction** — `settings.json` → `compaction` sets
  `reserveTokens: 10000`, `keepRecentTokens: 6000`. pi's 16K/20K defaults are
  self-defeating at 32K: post-compact context would already exceed the trigger, so
  pi would re-compact every turn (a loop). These keep `keepRecent <= window -
  reserve - (system + summary)` so compaction settles in one pass. Override with
  `PI_CRUST_RESERVE_TOKENS` / `PI_CRUST_KEEP_RECENT_TOKENS`. Global, so they bias
  toward the constrained floor — raise `keepRecent` for large-window local models.
- **Overflow-pattern patch** — inserts `/context size(?: has been)? exceeded/i` into
  pi's bundled `OVERFLOW_PATTERNS` (checksum-guarded + idempotent against the
  verified pi binary) so a mid-turn spike triggers pi's built-in compact-and-retry
  recovery instead of a hard failure.

**Compaction engine — `PI_CRUST_COMPACTION` (`blackhole` | `smart` | `native`).**
Exactly one extension may own pi's `session_before_compact` hook: the runner keeps
overwriting the result with each handler's return value and only short-circuits on
`cancel`, so the last registered handler wins and two engines silently race on load
order (CLI `-e` paths load before settings `packages`, so a package always beats
`-e`). The installer therefore registers exactly one:

- `blackhole` (default) — **pi-blackhole** (`npm:pi-blackhole@0.5.6`, requires
  pi ≥ 0.85.1): deterministic `compile()` summary + observational memory +
  a window-aware trigger curve. Compaction costs **no model call** — the engine A/B
  (2026-09-19, flash @32K, n=3 × both continuity tiers) measured pass-rate parity
  (6/6 blackhole vs 6/6 smart-compact vs 5/6 pi-native) at **0 summary LLM tokens
  vs ~1.7k in + ~1.5k out per compaction**, and the window curve is the one setting
  that scales from a 32K box to a 1M cloud model without retuning. See
  `benchmarks/agent-evals/CONTEXT-BENCH.md` §"Engine A/B".
  The installer writes `~/.pi/agent/pi-blackhole/pi-blackhole-config.json`:
  - `memory: true` — Observer/Reflector/Dropper run on the cheap tier
    (`opencode-go/deepseek-v4-flash`, the same model subagents default to), never
    the session model, and their reflections survive every compaction. Opt out with
    `PI_CRUST_BLACKHOLE_MEMORY=0`.
  - `compactAfterPreset: "pi-crust"` — a hand-tuned curve replacing blackhole's
    shipped `default` (0.90 @32K → 0.40 @1M, which fires *after* pi's own
    `window − reserveTokens` line on a 32K box and discards 60% of a 1M window):

    | window | ratio | threshold |
    | --- | --- | --- |
    | 32,768 | 0.65 | 21,299 (under pi's 22,768 line) |
    | 65,536 | 0.80 | 52,429 |
    | 131,072 | 0.85 | 111,411 |
    | 1,048,576 | 0.70 | 734,003 |

    Override with `PI_CRUST_BLACKHOLE_RATIO` (global ratio) or
    `PI_CRUST_BLACKHOLE_RESERVE_TOKENS` (window − reserve).
  - `midRunCompaction: "off"` — blackhole's own default. The threshold is
    evaluated at `agent_end`; mid-turn pressure is answered by pi's overflow path,
    which still routes through blackhole's hook (verified: 10/10 A/B compactions
    were `fromHook=true`, `compactor=blackhole`, `usage=null`). `"resume"` adds an
    abort + synthetic resume at `turn_end` — the mechanism that made pi-continue
    fail 0/6 on flash, so it stays off.
  - If the gateway enforces a smaller window than its registry entry declares, set
    `PI_CRUST_CONTEXT_WINDOW=64000` and the worker model entries inherit it too
    (otherwise the observer chunk of 40k plus its 8k reserve can exceed the real
    window and the worker call fails retryably).
- `smart` — **pi-smart-compact**: LLM summary + fail-closed verification, preserves
  goals/files/decisions/open-loops on the tight window. Verify with `/supi-context`:
  the gauge should show real pressure and auto-compact should fire once per fill
  rather than never-then-fail.
- `native` — pi's built-in summarizer only (no compaction extension).

**Trial verdict (2026-08-29): no continuation/prune plugin adopted.** Benchmarks on flash
and the llama.cpp box (kat-coder) at 32K showed the config above already survives mid-turn
compaction 12/12 across both `continuity` tiers; `pi-vigilant`/`pi-context-prune` were parity
(no measurable gain at n=3) and `pi-continue` aborts on flash (races overflow recovery) — see
`benchmarks/agent-evals/CONTEXT-BENCH.md`.

**Per-provider small-context policy** (applies to every backend, not just
llama.cpp): pi's llama.cpp provider trades on server metadata —
`contextWindow = meta.n_ctx ?? meta.n_ctx_train ?? 128000` and
`maxTokens = contextWindow` (`toPiModel` in pi's llama extension) — the same
inflated/unknown-window failure class as the opencode-go registry. On a small
window that produces two failure modes: (1) when the server doesn't report
`n_ctx` in `/v1/models` (fallback 128000) auto-compact never fires at the real
limit, and (2) `max_tokens = n_ctx` — a long thinking/tool-heavy generation
fills the KV cache and the server dies mid-stream ("Context size has been
exceeded", which the overflow-pattern patch above converts to compact-and-
retry). Declare the real window and cap the output budget for your llama.cpp
models: `PI_CRUST_LLAMA_CONTEXT_WINDOW=32768 PI_CRUST_LLAMA_MAX_TOKENS=12288
./install.sh` (applied as `models.json`
`providers["llama.cpp"].modelOverrides` for every model id you already
declared there, plus any in `PI_CRUST_LLAMA_MODEL_IDS="id1,id2"`). These
small-local-model caps run unconditionally; opencode-go/cloud models are NOT
capped by default — they keep registry windows and `maxTokens`. Apply the same
tuning anywhere else only where you need it (`PI_CRUST_CONTEXT_WINDOW` /
`PI_CRUST_MODEL_CONTEXT_WINDOW_<ID>` for opencode-go).

## The stack (28 settings entries)

26 exact-pinned extensions + the selected compaction engine (`PI_CRUST_COMPACTION`,
`pi-blackhole` by default) + the `pi-tui` pin that tracks your installed pi.

### Core — Claude Code parity

| Package                            | dl/wk | Why                                                                                                                                                                                                                        |
| ---------------------------------- | ----- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| pi-mcp-adapter                     | 41k   | MCP server support                                                                                                                                                                                                         |
| pi-web-access                      | 29k   | Web search + URL fetch                                                                                                                                                                                                     |
| pi-subagents                        | 27.5k | Task-style isolated subagents — official pi.dev package, 9 builtin agents (scout/researcher/planner/worker/reviewer/context-builder/oracle/delegate/advisor); reinstated over the @tintinweb fork (leaner settings surface, symlink-following agent dir, compact tool description) |
| @juicesharp/rpiv-ask-user-question | 43.6k | Structured questionnaire for `ask_user` — typed options instead of free-form replies; replaced `pi-questions` (stale, 20/wk)                                                                                                  |
| pi-sandbox                         | 827   | OS-level sandboxing (Claude Code sandbox equivalent) — prompts alone don't contain an approved command; chosen over pi-landstrip (2.3k, Linux Landlock only)                                                               |
| @xaccefy/pi-xtodo                  | 600   | Simplified multi-step todo tracking                                                                                                                                                                                        |
| pi-memory                          | —     | Persistent memory                                                                                                                                                                                                          |
| pi-experiences                     | ~700  | Human-reviewed habit learning — proposes "When → Do" habits from repeated corrections, nothing activates without approval. Complements memory (facts) with behavior. Caveat: brand-new research package, single maintainer |
| pi-stop                            | 432   | Stop-loss tool for long-running/expensive tasks — lets the model abort early when a cost or time threshold is hit                                                                                                          |
| pi-render-cache                     | 90    | Stops pinning the CPU when streaming (rendering throttle)                                                                                                                                                                |
| pi-loop-police                      | 1.7k  | Stops model loops — detects and interrupts repeated/self-referential turn cycles                                                                                                                                          |
| pi-web-providers                    | 395   | Async deep research only (`web_research` → perplexity); `web_search`/`web_contents` deliberately unmapped so they don't clash with pi-web-access                                                                           |

### Planning & review

| Package                | dl/wk | Why                                                                                                                                                                                                               |
| ---------------------- | ----- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| @narumitw/pi-plan-mode | 1.6k  | Read-only `/plan` mode; chosen over pi-plan (1 release ever, 103/wk), @juanibiapina/pi-plan (stale since March), and @plannotator/pi-extension (7.1k but open bugs: #922 drops base system prompt, #956 security) |
| @narumitw/pi-goal      | 1.2k  | `/goal` mode with `goal_complete`/`goal_blocked` tools — persistent goal tracking across turns                                                                                                                    |
| pi-slopchop            | 721   | Terminal diff review with FIX/DISCUSS annotations — for large PR reviews                                                                                                                                          |

### Reliability & token efficiency

| Package                   | dl/wk | Why                                                                                                                                                                     |
| ------------------------- | ----- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| pi-lens                   | 8.5k  | LSP/linter/type-check feedback loop; chosen over @narumitw/pi-lsp (3k)                                                                                                  |
| @ff-labs/pi-fff           | 5.1k  | Fuzzy file/content search — fills Claude Code's @-file-mention ergonomics                                                                                               |
| pi-blackhole              | 6.7k/mo | **Default compaction engine** — deterministic `compile()` summary (goal/files/commits/preferences/brief transcript, zero LLM calls), observational memory (Observer/Reflector/Dropper on the cheap tier) whose reflections survive every compaction, a window-aware trigger curve, and a `recall` tool that searches the raw session file past the compaction boundary. Supersedes pi-vcc + pi-observational-memory; see §Small/constrained context windows |
| pi-smart-compact          | 5k    | **Opt-in engine** (`PI_CRUST_COMPACTION=smart`) — LLM summary with fail-closed verification, preserves goals/files/decisions/open-loops on the tight window |
| pi-token-burden           | 460   | Token usage monitoring — breakdown by package, per-turn and cumulative                                                                                                  |
| pine-of-glass             | 1.9k  | Observability TUI — contextimate (what fills the context window: sysprompt/AGENTS.md/skill frontmatter/tool schemas/session), traceline (one trace line per tool call), cachemire (cache TTL clock + `/cache` forensics); zero model-token footprint (no tools registered, nothing injected into LLM context); meantime (tempo/pace) ships feature-flagged off |

### Workflow & UI

| Package            | dl/wk | Why                                                                                                                         |
| ------------------ | ----- | --------------------------------------------------------------------------------------------------------------------------- |
| @narumitw/pi-btw    | 2.2k  | Side questions without polluting session history — actively-maintained successor to standalone pi-btw (same author)                                                                                                       |
| @firstpick/pi-extension-cd | 413/mo | `/cd` session-cwd switcher — ranked dir suggestions (aliases, history, parent/home, children), persistent history, aliases; slash-commands only, zero tools/tokens |
| pi-open-tui        | 2.4k  | polished TUI: animated header, Starship-style footer, rounded editor + model metadata, turn telemetry — replaced pi-zentui 2026-09-19 (statusline survey: pi-powerbar 396, @narumitw/pi-statusline 1k, @zigai/pi-footer 494) |
| pi-autoresearch    | 1k    | Metric-driven experiment loops (run → measure → keep/discard); state lives in git, not context                              |

> `pi-package-updater` was dropped 2026-09-19: the startup notifier fired ~22 npm
> registry fetches per boot for a `/updates` pager we did not use. Upgrades stay
> explicit and pinned — check npm by hand or bump `install.sh` pins.

### Frontend & design (Figma Config 2026 additions)

| Package                 | dl/wk | Why                                                                                                                                                                       |
| ----------------------- | ----- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| pi-agent-browser-native | 2.1k  | Browser automation for UI/prototype verification; chosen over pire-browser (2.5k, Firefox-only), pi-chrome (1.4k, acts as your profile), pi-chrome-devtools (1k, raw CDP) |
| pi-vision-handoff       | 800   | Vision bridge for text-only models — picks a vision model, describes the image, hands the text back. Replaced atlas-vision-mcp (2026-08-27): interactive picker + model choice instead of a fixed bridge                                                              |
| @pi-stef/figma          | 466   | Figma REST tools with compact design context + Jira-linked summaries; complements the official Figma MCP server (via pi-mcp-adapter) for quick, token-lean reads          |

### Vendored from [little-coder](https://github.com/itayinbarr/little-coder) (Apache-2.0)

These are fetched directly from the upstream GitHub repo at a pinned tag (`v1.20.0` by default; override with `LC_REF=main ./install.sh`) rather than installed as npm packages. Each fetched file is sha256-verified against the pin (an overridden `LC_REF` skips checksums with a printed notice). They add **zero always-on tool schemas** — `checkpoint` uses no tool at all, the rest are lifecycle interceptors.

**Two tiers (split 2026-09-19).** The always-on tier only fires on a *detected* failure or is a silent best-effort backup, so it is safe and quiet on a healthy cloud turn — but it is on for every model now, so a **false positive costs one steered turn on a frontier model too**. To turn the loudest of them off: delete `~/.pi/agent/extensions/quality-monitor`, comment its entry in both `lc_dirs_core` and `lc_files_core` (`install.sh`), and comment the `quality.ts` sed-patch block — that patch is checked and aborts the install if the file is absent. The opt-in tier injects harness-intervention messages mid-run and can wedge a live session, so it stays gated behind `PI_CRUST_LOCAL_HARDENING=1 ./install.sh`.

| Extension | Tier | What it does |
| --- | --- | --- |
| quality-monitor | always on | Catches empty responses, unknown/hallucinated tool names, malformed arguments, and repeated tool-call loops; steers the model with a correction message (capped at 2 consecutive corrections). Skips turns that ended `aborted` (Esc/thinking-budget/turn-cap) or `error` — a partial turn is not a model quality failure — and adds a targeted hint when a provider rejects the thinking level. |
| output-parser | always on | Detects fenced code blocks, `\`\`\`tool`,`<tool_call>`, and bare-JSON tool-call attempts in assistant text and nudges the model back to native tool calls. |
| checkpoint | always on | Best-effort pre-edit backup net: copies a file into `~/.little-coder/checkpoints/<session>/` before `write`/`edit` touches it, and writes a `.absent` sentinel when the file did not exist. First-write-wins per session. **This is a recovery net, not rewind** — there is no restore command and no conversation state; you recover by copying the file back by hand. It also never prunes, so see the cleanup note below. |
| read-guard | opt-in | Trims oversized `read` results when the estimated token count would exceed the live context window. Window-relative, so it is inert on large windows. |
| context-watchdog | opt-in | Fires `ctx.compact()` at a configurable percentage of the live context window (default 80%, tunable via `LITTLE_CODER_COMPACT_AT_PERCENT`) to prevent small-window overflows. Can wedge a live session on a mid-run compaction ([oh-my-pi#4786](https://github.com/oh-my-pi/oh-my-pi/issues/4786)). |

> **Opt-in tier — off by default.** Enable with `PI_CRUST_LOCAL_HARDENING=1 ./install.sh`. When it's off, the installer removes any previously-vendored copy of *that tier only* (pi auto-loads every `extensions/` subdir at boot, so a stale interceptor would keep firing) and strips the stale `PI_CRUST_LOCAL_HARDENING_ACTIVE` export from your shell profile. The always-on tier is unaffected either way. `local-hardening-toggle.ts` prints a status hint when a local model is active and the opt-in tier is missing, and warns when the opt-in tier is loaded on a cloud model.

**`checkpoint` storage grows without bound.** It keeps one full-file copy per first-touch per session, forever, under `~/.little-coder/checkpoints/`. Nothing reads it back automatically, so clear it whenever you like: `rm -rf ~/.little-coder/checkpoints/*`.

Tool-name strings in `quality-monitor` are sed-patched during fetch from little-coder conventions (`Read/Write/Edit/Bash/Glob/Grep/WebFetch/WebSearch`) to pi conventions (`read/write/edit/bash/find/grep/web_search/fetch_content`). Because these files are fetched rather than installed as npm packages, they are invisible to `pi install` and to the pins — nothing auto-updates them. Refresh by re-running install with `LC_REF=main`, or bump the pinned tag (and recompute the checksums) in `install.sh`; `shipped-loaded-check.ts` warns at boot if the always-on tier is missing on disk.

### Known gaps

- **Checkpoint *rewind*** (restore code + conversation to an earlier turn) — still no solution (pi-chrono removed). The vendored little-coder [`checkpoint`](#vendored-from-little-coder-apache-20) is a *backup net*, not a rewind: it copies files before `write`/`edit` and has no restore command, no conversation state, and no pruning. Vetted candidates if you want real rewind — `pi-workspace-history` (522/wk, `/undo`+`/redo`+`/checkpoint` synced to `/tree`, dirty guard), `pi-rewind` (320/wk, `/rewind` picker + `Esc+Esc` + diff preview + redo stack), `pi-undo-redo` (245/wk, hybrid git/non-git); avoid `@ayulab/pi-rewind` (GPL-3.0) and `better-pi-rewind` (no license).

## Setup notes

- **Figma access is dual-path**: register Figma's official Dev Mode MCP server with pi-mcp-adapter for deep design context; use @pi-stef/figma for quick token-lean reads (needs a PAT in `~/.pi/sf/figma/config.json`, chmod 600 — manual).
- **Update notifications + changelogs: not shipped.** The vendored `extensions/updates.ts` (pinned-package notifier + `/updates` pager) was retired 2026-07-19 along with deferred tool loading, and the npm `pi-package-updater` that replaced it was dropped 2026-09-19 (~22 registry fetches per boot for a pager that went unused). Upgrades stay explicit and pinned — check the registry and bump the pin in `install.sh` yourself. Ecosystem alternatives vetted: pi-updater (117/wk) wraps pi's native update banner into an install prompt but has no changelogs and auto-installs latest, which fights the pin policy; @pi-unipi/updater (70/wk) is Unipi-only.
- **Local models via [llama.cpp](https://github.com/ggml-org/llama.cpp)**: pi 0.81+ ships native router-mode support — `/login llama.cpp` connects to the router, `/llama` loads/unloads models and downloads from Hugging Face (catalog persisted across restarts). The installer exports `LLAMA_BASE_URL=http://127.0.0.1:8010` to your shell profile (idempotent; override with `LLAMA_BASE_URL` or `/login`). Router mode only — a plain single-model `llama-server` needs router setup (the now-removed `pi-llama-cpp` package covered single-server mode).
- **Local models via [oMLX](https://github.com/jundot/omlx)**: the script installs `extensions/omlx.ts` into `~/.pi/agent/extensions/` — an async extension factory that fetches `/v1/models` from `$OMLX_URL` on every pi boot and registers the provider dynamically. It's driven by `OMLX_URL`, and **the installer sets this up for you**: if you already exported `OMLX_URL`, or an omlx server answers on the default `http://127.0.0.1:8090` during install, it appends `export OMLX_URL=…` to your shell profile (`~/.zshenv` for zsh — read by every shell — else `~/.bash_profile`/`~/.profile`), idempotently. Otherwise it prints the exact export line to add. Without `OMLX_URL` the extension does nothing (this silent no-op is the usual reason "no omlx models show up"), and it stays a no-op whenever the server is down — so the export is safe to leave in place. Point it elsewhere by exporting `OMLX_URL` before running install. New models appear in `/model` on the next boot with no config edits. Context windows come from `max_model_len`; non-chat utilities (OCR/embeddings) are filtered out. For small local models (e.g. Qwen 27B), the vendored little-coder extensions provide additional guardrails. `output-parser`, `quality-monitor`, and `checkpoint` are always on; `read-guard` and `context-watchdog` are opt-in via `PI_CRUST_LOCAL_HARDENING=1 ./install.sh` (see above). Notes: the dummy `apiKey: "omlx"` is required for keyless local servers to show in `/model`; compat is pinned to `system` role + `max_tokens` for MLX chat templates; flip `reasoning: false` in the extension if you serve a thinking model. Ecosystem alternative if you outgrow it: `@hypabolic/crossbar` (310/wk, pi-hypa's author) — generic Ollama/LM Studio/any-OpenAI-server connector with in-TUI onboarding.
- **Web search (pi-web-access config)** — `install.sh` writes defaults to `~/.pi/web-search.json` (merged idempotently; edit the file to override): `provider: "all"` fans every query across all eligible providers at once — Exa (keyless, zero-config MCP) plus any keyed providers you export (e.g. `TAVILY_API_KEY`), merged and deduped, so **Tavily quota exhaustion no longer kills search** and depth improves from multi-provider fan-out. `summaryModel: "opencode-go/deepseek-v4-flash"` makes the cheap flash tier (same as subagents) synthesize the merged answer the agent sees — search providers themselves return links+snippets; `summaryModel` reads them and writes the summary. `workflow: "auto-summary"` returns that synthesis directly to the agent — necessary because the package default `summary-review` opens a curator UI and, on timeout in agent-driven use, falls back to a deterministic summary that bypasses `summaryModel`. The curator is still available via `/websearch` or `/curator on` for interactive sessions. Keys stay in env, not the config file.
- **Web keys (shared env file)** — `install.sh` copies the tracked [`env.example`](env.example) to `~/.pi/agent/.env` on first run (never overwrites an existing one), best-effort fills in any keys already exported in your shell, `chmod 600`s it, and appends `set -a; . ~/.pi/agent/.env; set +a` to your shell profile so pi's process inherits the keys. Both pi-web-access and pi-web-providers read from it. Edit `~/.pi/agent/.env` to add/rotate keys (.gitignored; never committed). The template is named `env.example` (not `.env.example`) because pi-sandbox `denyWrite`s `.env`/`.env.*`.
- **Deep research (pi-web-providers, async)** — `pi-web-providers@3.5.1` is installed **only** for async deep research: `install.sh` writes `~/.pi/agent/web-providers.json` mapping just `tools.research` (→ `perplexity` / `sonar-deep-research` by default, key via `PERPLEXITY_API_KEY`). Its `web_search`/`web_contents` are left unmapped so they don't clash with pi-web-access's tools — pi-web-providers therefore registers **only** `web_research`, keeping the cold-start tool array minimal. Call `web_research` directly: it dispatches a background job, returns immediately, and saves a Markdown report to `.pi/artifacts/research/` + posts a completion message when done. Switch the backend by changing `tools.research` to `openai` (o4-mini-deep-research), `exa`, `gemini`, `linkup`, or `valyu` and exporting the matching key.
- **Token usage analysis** - Use `pi -e npm:pi-token-burden` to get a breakdown of token usage by package.
- **pi-lens LSP server discovery** - `pi-lens` relies on language servers to function. The script installs `typescript-language-server`, `vscode-json-language-server`, and `yaml-language-server` globally into the same Node environment that pi uses (`NVM_BIN`), so pi-lens can discover them automatically.
- **pi-memory search backend** - `pi-memory` relies on `qmd` for vector search. The script installs `@tobilu/qmd` globally alongside the LSPs.
- **pi-sandbox configuration** - The script widens `pi-sandbox`'s default `allowRead` config to cover `~/.nvm`, `~/.gitconfig`, `~/.pi`, and project directories. Without this, git subprocesses abort (due to blocked `.gitconfig` reads) and extensions fail to find node. In pi-sandbox 0.6+, writable paths are also readable, and project-local settings compose with the global settings instead of replacing them.

## Known overlaps

- **pi-open-tui vs plan-mode statusline** — @narumitw/pi-plan-mode emits plan state to the statusline; verify pi-open-tui renders it.
- **plan-mode vs extension tools** — plan mode hides extension tools by default while active, including pi-goal, pi-xtodo, and pi-fff tools; use `/plan tools` to re-enable the tools needed for that session.
- **`PI_CACHE_RETENTION=long` vs pi-cache-optimizer** — the env var sets `prompt_cache_retention` globally; pi-cache-optimizer adds stable-prompt ordering + cache-key fallback and is the maintained path (overlaps pine-of-glass cachemire's footer, opt-out via `PI_CACHE_OPTIMIZER_NO_*`).
- **quality-monitor vs pi-loop-police** — both catch a model repeating itself, from different angles: `pi-loop-police@1.14.1` (npm pin, always installed) is the maintained loop guard, while the always-on vendored `quality-monitor` adds empty-response / hallucinated-tool-name / malformed-args detection and is the only one that can *steer* a correction into the live turn. They are complementary, not redundant — but if you see double loop warnings, `quality-monitor`'s `repeated_tool_call` check is the one to drop first (it deliberately ignores a repeat whose previous turn also ran a state-changing tool, so it should stay quiet on legitimate re-runs).
