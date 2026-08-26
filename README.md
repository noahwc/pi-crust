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

- **pi >= 0.84.3** — `npm install -g --ignore-scripts @earendil-works/pi-coding-agent` (`--ignore-scripts` per pi's supply-chain guidance). The stack is verified against pi 0.84.3 (TypeBox 1.3.7 runtime, native llama.cpp `/llama` router support since 0.81); `install.sh` refuses to run on older pi. If you have pi under multiple node installs (nvm + homebrew), upgrade the one that wins on `PATH` — `head -1 $(which pi)` is `#!/usr/bin/env node`, so pi runs under your PATH node.
- **Node.js 22.19+** — pi-experiences' engine floor; the script's config steps also use `node`.
- **ripgrep** — `brew install ripgrep`. pi's builtin `grep` tool spawns `rg`, and pi-rtk-optimizer groups `rg` results.

Good to know before first run:

- **Supply-chain control = exact version pinning.** Every package in `install.sh` is pinned to an exact version (the last stack verified boot + smoke test); there is no `min-release-age` guard — it was removed (2026-07-29) after it blocked a freshly-published valid pin. `install.sh` still wires `npm_config_userconfig` at the repo's [`.npmrc`](.npmrc) (kept as a stable hook), so re-adding a guard there (e.g. `min-release-age=1`) applies to every `pi install` without touching the installer. To upgrade a package: bump its pin in `install.sh`, re-run, re-verify.
- **First boot is slow (~4 min)** — one-time indexing (memory index, fff cache, TS extension transpile). Subsequent boots take seconds.

**Boot/CPU notes:** pi-memory's `qmd embed` runs in `background` mode (the default — semantic/deep memory search depends on it). It's incremental: it embeds only new/changed chunks and no-ops in under a second when current; the only one-time cost is the initial embedding-model download. Remaining boot costs to know about: `@ff-labs/pi-fff` scans cwd **and your home dir** on every start (`enableHomeDirScanning` is hard-coded upstream; the frecency DB makes repeat scans incremental), pi re-transpiles all TS extensions via jiti on every boot under Node (the Bun binary avoids this), and `pi-package-updater` fires ~22 npm registry fetches at startup (drop the package if you don't use `/updates`).

- **Figma MCP connection errors at boot are harmless** — the official Dev Mode server (127.0.0.1:3845) is only up while the Figma desktop app runs.

The script also applies token-efficiency config defaults:

- **Heavy/Situational tools disabled by default** (`extensions: ["!**"]` in `~/.pi/agent/settings.json`) — `pi-agent-browser-native` (~4k tokens), `atlas-vision-mcp` (~1.7k tokens), `@pi-stef/figma`, and `pi-autoresearch` are disabled by default to save context window. Re-enable them via `pi config` mid-session when needed. *(Note: autonomous lazy-loading via tools like `pi-lazy-extensions` exists, but is currently too new for the pi-crust stack).*
- **pi-subagents compact tool description** (`~/.pi/agent/extensions/subagent/config.json`) — `toolDescriptionMode: "compact"` cuts the always-on `subagent` tool schema from ~7.7k to ~3.5k chars.
- **pi-subagents lean delegation defaults** (`subagents` block in `~/.pi/agent/settings.json`) — `defaultModel: "opencode-go/deepseek-v4-flash"` (cheap flash tier for every subagent without its own `model:`), `defaultThinking: "low"` (builtins' own deliberate levels untouched), and `defaultExtensions: [opencode-go-cache (vendored fork)]` (children do **not** inherit pi-crust's ~25 ambient extensions — the one allowlisted extension is the cache stamper, which registers zero tools and adds zero input tokens, so subagent requests on opencode-go keep the fine-grained `cache_control` breakpoints the main session gets while everything else stays excluded). Per-run overrides: `/run worker[model=...:high] "..."`.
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
- Route models per workload: strong model + `--thinking high` for architecture/debugging, cheap model for routine edits (per-run: `/run worker[model=claude-haiku-4-5] "..."`). Subagents already default to `opencode-go/deepseek-v4-flash` at `low` thinking via the installer (see above); bump per-run or with `subagents.agentOverrides.<agent>.model` in settings. Compaction is already on by default (summarizes at the context limit, keeps the last ~20k tokens), so long cheap-model loops don't hit a quality cliff.
- **OpenCode Go**: after `pi install`, run `/login` → **Use a subscription** → **OpenCode Go** and paste your API key. pi-crust's vendored `opencode-go-cache` extension (a local fork of `pi-opencode-go-cache` with env-tunable `everyN` mid-conversation breakpoints) then automatically stamps prompt caching on every request — no env vars or `models.json` overrides needed. Tune density with `PI_OPENCODE_GO_CACHE_EVERY_N` (default 12; 0 reverts to the upstream 5-breakpoint scheme).

### Prompt caching & session continuity

pi-ai stamps `cache_control` on three breakpoints in order: **system prompt → tool definitions → conversation**. A cached prefix is re-read at ≈0.1× base; a cache miss re-pays a write premium on the whole prefix at its current size. So the goal is **prefix size × cache miss rate**, not prefix size alone — a big stable prefix that always cache-hits is cheap.

**opencode-go gets a denser, vendored scheme.** pi-crust ships a local fork of `pi-opencode-go-cache` (`extensions/opencode-go-cache.ts`, copied into `~/.pi/agent/extensions/`) that stamps `prompt_cache_key` + 24h retention + `cache_control` breakpoints on every opencode-go request. Beyond the upstream 5-breakpoint layout (2 system + last 2 messages + last tool — where the "last 2" are re-stripped and re-stamped each turn, so they *move* and never form a stable cached conversation prefix), it also stamps **fixed mid-conversation breakpoints every N user/assistant messages** plus the last message. Fixed breakpoints re-land at the same messages each turn, so the prefix up to the most recent one cache-hits across turns — bounding re-read to the last ≤N messages instead of re-paying the whole conversation every turn. Knobs: `PI_OPENCODE_GO_CACHE_EVERY_N` (default 12; 0 reverts to the upstream last-2 scheme) and `PI_OPENCODE_GO_CACHE_MAX_CONV_BP` (default 5; oldest dropped when exceeded). Extra markers are harmless for non-GLM models (the gateway ignores surplus ones; GLM/Zhipu are skipped automatically). Measure the delta with pine-of-glass `/cache`.

Cache observability comes from **pine-of-glass cachemire** — a cache TTL clock above the editor, a per-turn ledger (shown on multi-call turns), and `/cache` forensics that names the culprit on a real miss (TTL expiry, compaction, model switch, system-prompt edit, tool-list change). The custom `cache-prefix-audit` / `cache-metrics` extensions were **removed**: cachemire covers both, and its display is TUI-inline rather than popup notifications that steal focus.

Session-continuity guidance (workflow, not code):

- **Subagents stay cache-warm too.** pi-subagents children launch with `--no-extensions`, so without an explicit allowlist their opencode-go requests would miss the `cache_control` breakpoints. The installer's `subagents.defaultExtensions` allowlists exactly one extension — the vendored `opencode-go-cache` fork (zero tools, zero input tokens) — so multi-turn workers and review loops on opencode-go keep the fine-grained breakpoints. Forked-context children (planner/worker/oracle/advisor) still stamp their *own* session key, so their first turn misses the parent's cache — a potential cross-session-key improvement, not yet implemented.

- **Prefer `/resume` over a fresh session** for related work. `prompt_cache_key` derives from the **sessionId**, so a fresh session is always cold even for the same repo and an identical prefix; `/resume` reuses the key and keeps the warm cache.
- **Choose your model before the context gets deep.** Switching mid-session (Ctrl+P, `/model`) moves to a different cache namespace — the prefix you'd built is cold from the switch onward. Route by role at session start where possible.
- **Deferred tool loading is cache-safe** on cloud models: `search_tools` adds tools via pi's `addedToolNames`/`tool_reference` path, which does **not** rewrite the cached tool segment (verified in the pi dist; confirmed by live 2026-07 measurements showing `cacheWrite=0` across multi-turn sessions with tools in use). Late-registering *MCP servers* are the real cache risk — they append tool definitions after turn 1 and force a prefix re-write. If you suspect churn, check cachemire's `/cache`.
- **Tradeoff of `PI_CACHE_RETENTION=long`**: 1 h cache writes cost more than 5 min writes (Anthropic ≈2× vs 1.25× base), so `long` wins on sessions with think-time gaps between turns and loses on rapid-fire short ones. It's on by default; opt out with `PI_CRUST_NO_CACHE_RETENTION=1 ./install.sh`.

See `docs/architecture.md` §"Caching shape" for the verified dist behavior and the `cache-tool-churn` closure (deferred loading keeps the cache warm; `docs/TRIALS.md` has the live numbers).

## The stack (28 packages)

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
| pi-token-burden           | 460   | Token usage monitoring — breakdown by package, per-turn and cumulative                                                                                                  |
| pine-of-glass             | 1.9k  | Observability TUI — contextimate (what fills the context window: sysprompt/AGENTS.md/skill frontmatter/tool schemas/session), traceline (one trace line per tool call), cachemire (cache TTL clock + `/cache` forensics); zero model-token footprint (no tools registered, nothing injected into LLM context); meantime (tempo/pace) ships feature-flagged off |

### Workflow & UI

| Package            | dl/wk | Why                                                                                                                         |
| ------------------ | ----- | --------------------------------------------------------------------------------------------------------------------------- |
| @narumitw/pi-btw    | 2.2k  | Side questions without polluting session history — actively-maintained successor to standalone pi-btw (same author)                                                                                                       |
| @firstpick/pi-extension-cd | 413/mo | `/cd` session-cwd switcher — ranked dir suggestions (aliases, history, parent/home, children), persistent history, aliases; slash-commands only, zero tools/tokens |
| pi-zentui          | 1.5k  | Starship-style statusline + TUI polish; chosen over pi-powerbar (396), @narumitw/pi-statusline (1k), @zigai/pi-footer (494) |
| pi-autoresearch    | 1k    | Metric-driven experiment loops (run → measure → keep/discard); state lives in git, not context                              |
| pi-package-updater | —     | Startup update notifier + `/updates` changelog pager — shows outdated pins and lets you read release notes inline           |

### Frontend & design (Figma Config 2026 additions)

| Package                 | dl/wk | Why                                                                                                                                                                       |
| ----------------------- | ----- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| pi-agent-browser-native | 2.1k  | Browser automation for UI/prototype verification; chosen over pire-browser (2.5k, Firefox-only), pi-chrome (1.4k, acts as your profile), pi-chrome-devtools (1k, raw CDP) |
| atlas-vision-mcp        | 774   | Screenshot vision bridge so text-only cheap models can verify UI — pairs with autoresearch loops                                                                          |
| @pi-stef/figma          | 466   | Figma REST tools with compact design context + Jira-linked summaries; complements the official Figma MCP server (via pi-mcp-adapter) for quick, token-lean reads          |

### Vendored from [little-coder](https://github.com/itayinbarr/little-coder) (Apache-2.0)

These are fetched directly from the upstream GitHub repo at a pinned tag (`v1.18.0` by default; override with `LC_REF=main ./install.sh`) rather than installed as npm packages. Each fetched file is sha256-verified against the pin (an overridden `LC_REF` skips checksums with a printed notice). They are tuned for small local models and add **zero always-on tool schemas**.

> **Opt-in — off by default.** These interceptors inject "harness intervention" messages and `context-watchdog` can wedge a live session on a mid-run compaction ([oh-my-pi#4786](https://github.com/oh-my-pi/oh-my-pi/issues/4786)) — behaviour that only pays off when driving small local models. Enable with `PI_CRUST_LOCAL_HARDENING=1 ./install.sh`. When it's off, the installer removes any previously-vendored copies (pi auto-loads every `extensions/` subdir at boot, so a stale interceptor would keep firing).

| Extension | What it does |
| --- | --- |
| read-guard | Trims oversized `read` results when the estimated token count would exceed the live context window. Window-relative, so it is inert on large windows. |
| output-parser | Detects fenced code blocks, `\`\`\`tool`,`<tool_call>`, and bare-JSON tool-call attempts in assistant text and nudges the model back to native tool calls. |
| quality-monitor | Catches empty responses, unknown/hallucinated tool names, malformed arguments, and repeated tool-call loops; steers the model with a correction message (capped at 2 consecutive corrections). |
| context-watchdog | Fires `ctx.compact()` at a configurable percentage of the live context window (default 80%, tunable via `LITTLE_CODER_COMPACT_AT_PERCENT`) to prevent small-window overflows. |

Tool-name strings in `quality-monitor` are sed-patched during fetch from little-coder conventions (`Read/Write/Edit/Bash/Glob/Grep/WebFetch/WebSearch`) to pi conventions (`read/write/edit/bash/find/grep/web_search/fetch_content`). They are **not tracked by `/updates`**; refresh by re-running install with `LC_REF=main` or by bumping the pinned tag in `install.sh`.

### Known gaps

- **Checkpoint/rewind without touching project git** — no current solution (pi-chrono removed).

## Setup notes

- **Figma access is dual-path**: register Figma's official Dev Mode MCP server with pi-mcp-adapter for deep design context; use @pi-stef/figma for quick token-lean reads (needs a PAT in `~/.pi/sf/figma/config.json`, chmod 600 — manual).
- **Update notifications + changelogs**: the script installs `extensions/updates.ts` into `~/.pi/agent/extensions/` — on startup it checks every installed package against npm's latest dist-tag (fire-and-forget, never delays boot; silent offline) and shows a one-line notice when pins trail the registry. `/updates` opens a full-screen pager over the outdated packages (or `/updates <pkg>` directly): arrow keys scroll the full release notes between your installed version and latest (GitHub releases, npm publish dates as fallback), ←/→ switch packages, `u` upgrades — re-pinning settings.json to the exact new version (bump the install.sh pin to match) — and `q` closes. Named `/updates` because `/changelog` is a pi builtin. No unattended auto-install — upgrades stay explicit and pinned. Ecosystem alternatives vetted: pi-updater (117/wk) wraps pi's native update banner into an install prompt but has no changelogs and auto-installs latest, which fights the pin policy; @pi-unipi/updater (70/wk) is Unipi-only.
- **Local models via [llama.cpp](https://github.com/ggml-org/llama.cpp)**: pi 0.81+ ships native router-mode support — `/login llama.cpp` connects to the router, `/llama` loads/unloads models and downloads from Hugging Face (catalog persisted across restarts). The installer exports `LLAMA_BASE_URL=http://127.0.0.1:8010` to your shell profile (idempotent; override with `LLAMA_BASE_URL` or `/login`). Router mode only — a plain single-model `llama-server` needs router setup (the now-removed `pi-llama-cpp` package covered single-server mode).
- **Local models via [oMLX](https://github.com/jundot/omlx)**: the script installs `extensions/omlx.ts` into `~/.pi/agent/extensions/` — an async extension factory that fetches `/v1/models` from `$OMLX_URL` on every pi boot and registers the provider dynamically. It's driven by `OMLX_URL`, and **the installer sets this up for you**: if you already exported `OMLX_URL`, or an omlx server answers on the default `http://127.0.0.1:8090` during install, it appends `export OMLX_URL=…` to your shell profile (`~/.zshenv` for zsh — read by every shell — else `~/.bash_profile`/`~/.profile`), idempotently. Otherwise it prints the exact export line to add. Without `OMLX_URL` the extension does nothing (this silent no-op is the usual reason "no omlx models show up"), and it stays a no-op whenever the server is down — so the export is safe to leave in place. Point it elsewhere by exporting `OMLX_URL` before running install. New models appear in `/model` on the next boot with no config edits. Context windows come from `max_model_len`; non-chat utilities (OCR/embeddings) are filtered out. For small local models (e.g. Qwen 27B), the vendored little-coder extensions provide additional guardrails (`read-guard`, `context-watchdog`, `output-parser`, `quality-monitor`) — enable them with `PI_CRUST_LOCAL_HARDENING=1 ./install.sh` (off by default; see above). Notes: the dummy `apiKey: "omlx"` is required for keyless local servers to show in `/model`; compat is pinned to `system` role + `max_tokens` for MLX chat templates; flip `reasoning: false` in the extension if you serve a thinking model. Ecosystem alternative if you outgrow it: `@hypabolic/crossbar` (310/wk, pi-hypa's author) — generic Ollama/LM Studio/any-OpenAI-server connector with in-TUI onboarding.
- **Web search (pi-web-access config)** — `install.sh` writes defaults to `~/.pi/web-search.json` (merged idempotently; edit the file to override): `provider: "all"` fans every query across all eligible providers at once — Exa (keyless, zero-config MCP) plus any keyed providers you export (e.g. `TAVILY_API_KEY`), merged and deduped, so **Tavily quota exhaustion no longer kills search** and depth improves from multi-provider fan-out. `summaryModel: "opencode-go/deepseek-v4-flash"` makes the cheap flash tier (same as subagents) synthesize the merged answer the agent sees — search providers themselves return links+snippets; `summaryModel` reads them and writes the summary. `workflow: "auto-summary"` returns that synthesis directly to the agent — necessary because the package default `summary-review` opens a curator UI and, on timeout in agent-driven use, falls back to a deterministic summary that bypasses `summaryModel`. The curator is still available via `/websearch` or `/curator on` for interactive sessions. Keys stay in env, not the config file.
- **Web keys (shared env file)** — `install.sh` copies the tracked [`env.example`](env.example) to `~/.pi/agent/.env` on first run (never overwrites an existing one), best-effort fills in any keys already exported in your shell, `chmod 600`s it, and appends `set -a; . ~/.pi/agent/.env; set +a` to your shell profile so pi's process inherits the keys. Both pi-web-access and pi-web-providers read from it. Edit `~/.pi/agent/.env` to add/rotate keys (.gitignored; never committed). The template is named `env.example` (not `.env.example`) because pi-sandbox `denyWrite`s `.env`/`.env.*`.
- **Deep research (pi-web-providers, async)** — `pi-web-providers@3.5.1` is installed **only** for async deep research: `install.sh` writes `~/.pi/agent/web-providers.json` mapping just `tools.research` (→ `perplexity` / `sonar-deep-research` by default, key via `PERPLEXITY_API_KEY`). Its `web_search`/`web_contents` are left unmapped so they don't clash with pi-web-access's tools — pi-web-providers therefore registers **only** `web_research`, keeping the cold-start tool array minimal. Call `web_research` directly: it dispatches a background job, returns immediately, and saves a Markdown report to `.pi/artifacts/research/` + posts a completion message when done. Switch the backend by changing `tools.research` to `openai` (o4-mini-deep-research), `exa`, `gemini`, `linkup`, or `valyu` and exporting the matching key.
- **Token usage analysis** - Use `pi -e npm:pi-token-burden` to get a breakdown of token usage by package.
- **pi-lens LSP server discovery** - `pi-lens` relies on language servers to function. The script installs `typescript-language-server`, `vscode-json-language-server`, and `yaml-language-server` globally into the same Node environment that pi uses (`NVM_BIN`), so pi-lens can discover them automatically.
- **pi-memory search backend** - `pi-memory` relies on `qmd` for vector search. The script installs `@tobilu/qmd` globally alongside the LSPs.
- **pi-sandbox configuration** - The script widens `pi-sandbox`'s default `allowRead` config to cover `~/.nvm`, `~/.gitconfig`, `~/.pi`, and project directories. Without this, git subprocesses abort (due to blocked `.gitconfig` reads) and extensions fail to find node. In pi-sandbox 0.6+, writable paths are also readable, and project-local settings compose with the global settings instead of replacing them.

## Known overlaps

- **pi-zentui vs plan-mode statusline** — @narumitw/pi-plan-mode emits plan state to the statusline; verify zentui renders it.
- **plan-mode vs extension tools** — plan mode hides extension tools by default while active, including pi-goal, pi-xtodo, and pi-fff tools; use `/plan tools` to re-enable the tools needed for that session.
- **opencode-go-cache vs `PI_CACHE_RETENTION=long`** — the env var gets you `prompt_cache_retention` and `prompt_cache_key`, but not `cache_control` breakpoints (pi-ai only stamps those when `cacheControlFormat: "anthropic"` is set in model compat, and opencode-go models don't). pi-crust's vendored `opencode-go-cache` fork sets all three knobs for every opencode-go model, plus the `everyN` mid-conversation breakpoints. They're additive, not conflicting — keep both.
