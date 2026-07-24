# pi-crust

A curated [pi.dev](https://pi.dev) harness stack, loosely modeled on [LazyPi](https://lazypi.org/) but re-selected against three criteria (checked 2026-07-13):

- **>250 npm downloads/week** — widely used enough to trust
- **Actively maintained** — recent releases, multiple versions
- **Token-efficient and reliable** — Claude Code-like usability without the bloat

```bash
./install.sh
```

Re-run anytime; `pi install` skips what's already installed. Every package is **pinned to an exact version** — the last stack verified end-to-end (clean install + boot + model call). To upgrade, bump a pin, re-run, and re-verify.

## Prerequisites (manual)

The script checks these and exits if missing:

- **pi >= 0.80.8** — `npm install -g --ignore-scripts @earendil-works/pi-coding-agent` (`--ignore-scripts` per pi's supply-chain guidance). Older pi lacks required exports such as `pi-ai/compat` and `readStoredCredential`; the latter prevents `pi-llama-cpp` from loading. If you have pi under multiple node installs (nvm + homebrew), upgrade the one that wins on `PATH` — `head -1 $(which pi)` is `#!/usr/bin/env node`, so pi runs under your PATH node.
- **Node.js 22.19+** — pi-experiences' engine floor; the script's config steps also use `node`.
- **ripgrep** — `brew install ripgrep`. pi's builtin `grep` tool spawns `rg`, and pi-rtk-optimizer groups `rg` results.

Good to know before first run:

- **Supply-chain guard from this repo's [`.npmrc`](.npmrc)** — every `pi install` runs with `npm_config_userconfig` pointed at the repo's `.npmrc`, so its `min-release-age` is respected in preference to your global `~/.npmrc`. npm translates it into a `before` cutoff, so nothing published inside the window resolves into the agent (exact pins and transitive deps alike). Tune it by editing `.npmrc` (e.g. `min-release-age=7`). Needs npm ≥ 11.12; older npm warns `Unknown user config "min-release-age"` and ignores it. A pin younger than the window fails to resolve — widen the window or wait for it to age.
- **First boot is slow (~4 min)** — one-time indexing (memory index, fff cache, TS extension transpile). Subsequent boots take seconds.
- **Figma MCP connection errors at boot are harmless** — the official Dev Mode server (127.0.0.1:3845) is only up while the Figma desktop app runs.

The script also applies token-efficiency config defaults:

- **Heavy/Situational tools disabled by default** (`extensions: ["!**"]` in `~/.pi/agent/settings.json`) — `pi-agent-browser-native` (~4k tokens), `atlas-vision-mcp` (~1.7k tokens), `@pi-stef/figma`, and `pi-autoresearch` are disabled by default to save context window. Re-enable them via `pi config` mid-session when needed. *(Note: autonomous lazy-loading via tools like `pi-lazy-extensions` exists, but is currently too new for the pi-crust stack).*
- **pi-subagents compact tool description** (`~/.pi/agent/extensions/subagent/config.json`) — halves its ~4.7k-char always-on tool description.
- **Official Figma MCP pinned to proxy-only** (`directTools: false` in `~/.pi/agent/mcp.json`) — @pi-stef/figma is the direct-tool path; the official Dev Mode server stays reachable through the `mcp` proxy tool without registering its ~10 tool schemas alongside.
- **Native module rebuild** — `npm rebuild better-sqlite3` in `~/.pi/agent/npm` so sqlite bindings match the node ABI pi actually runs under (nvm/homebrew node mismatches otherwise break live session indexing at boot).

It also shims your Claude Code assets into pi (each step skipped if the source doesn't exist):

- **Skills** — `~/.claude/skills` is added to pi's `skills` paths in `~/.pi/agent/settings.json`. Both use the same Agent Skills `SKILL.md` standard; pi ignores unknown frontmatter fields.
- **Agents** — `~/.claude/agents/*.md` are symlinked into `~/.pi/agent/agents/claude/` for pi-subagents (same `name`/`description`/`tools`/`model` frontmatter). Caveats: Claude tool names (`Read`, `Bash`) and model aliases (`sonnet`) may not resolve to pi equivalents — remove or adjust those fields if a shimmed agent misbehaves. Re-run the script to pick up new agents.
- **CLAUDE.md** — project-level `CLAUDE.md` files (cwd + parent dirs) already work natively. Globally, `~/.claude/CLAUDE.md` is symlinked as `~/.pi/agent/CLAUDE.md` unless an `AGENTS.md`/`CLAUDE.md` already exists there (`AGENTS.md` wins if both exist). Caveat: Claude's `@file.md` import syntax is not expanded by pi.

And it installs an **`auditor` subagent** (`~/.pi/agent/agents/pi-crust/auditor.md`) — a read-only reviewer with only `read, grep, find, ls` (no bash/edit/write), safe on untrusted diffs and lean per the Terminal-Bench lesson that fewer tools sharpen tool selection. Use it via `/run auditor "Review this diff"` or let pi-subagents dispatch it.

Recommended (manual, from the official pi docs):

- Add `export PI_CACHE_RETENTION=long` to your shell profile — extended prompt caching where the provider supports it, cheaper long sessions.
- Global conventions live in `~/.pi/agent/AGENTS.md` (pi also walks up parent dirs for `AGENTS.md`/`CLAUDE.md`).
- Read-only top-level sessions: `alias pi-review='pi --tools read,grep,find,ls'` — no write/edit/bash, safer and leaner for large PR review.
- Route models per workload: strong model + `--thinking high` for architecture/debugging, cheap model for routine edits (per-run: `/run worker[model=claude-haiku-4-5] "..."`, or pin `subagents.defaultModel` in settings). Compaction is already on by default (summarizes at the context limit, keeps the last ~20k tokens), so long cheap-model loops don't hit a quality cliff.
- **OpenCode Go**: after `pi install`, run `/login` → **Use a subscription** → **OpenCode Go** and paste your API key. `pi-opencode-go-cache` then automatically stamps prompt caching on every request — no env vars or `models.json` overrides needed.

## The stack (25 packages)

### Core — Claude Code parity

| Package                            | dl/wk | Why                                                                                                                                                                                                                        |
| ---------------------------------- | ----- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| pi-mcp-adapter                     | 41k   | MCP server support                                                                                                                                                                                                         |
| pi-web-access                      | 29k   | Web search + URL fetch                                                                                                                                                                                                     |
| @tintinweb/pi-subagents            | 27.5k | Task-style isolated subagents (symlink-rejecting security policy; agent .md files are copied not linked)                                                                                                                   |
| @xynogen/pix-ask                   | 600   | Structured questions to the user                                                                                                                                                                                           |
| pi-sandbox                         | 827   | OS-level sandboxing (Claude Code sandbox equivalent) — prompts alone don't contain an approved command; chosen over pi-landstrip (2.3k, Linux Landlock only)                                                               |
| @xaccefy/pi-xtodo                  | 600   | Simplified multi-step todo tracking                                                                                                                                                                                        |
| pi-memory                          | —     | Persistent memory                                                                                                                                                                                                          |
| pi-experiences                     | ~700  | Human-reviewed habit learning — proposes "When → Do" habits from repeated corrections, nothing activates without approval. Complements memory (facts) with behavior. Caveat: brand-new research package, single maintainer |
| pi-stop                            | 432   | Stop-loss tool for long-running/expensive tasks — lets the model abort early when a cost or time threshold is hit                                                                                                          |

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
| pi-llama-cpp              | 3.2k  | Dynamic llama.cpp model discovery, loading, and switching; supports single-model servers, routers, multimodal models, and multiple servers                              |
| pi-opencode-go-provider   | —     | OpenCode Go gateway provider — registers opencode-go models in `/model`; required peer for pi-opencode-go-cache                                                         |
| pi-opencode-go-cache      | 112   | Prompt caching for OpenCode Go models (deepseek, mimo, kimi, qwen, minimax) — stamps `prompt_cache_key`, 24h retention, and `cache_control` breakpoints; 80–95% input savings on long sessions |
| pi-token-burden           | 460   | Token usage monitoring — breakdown by package, per-turn and cumulative                                                                                                  |

### Workflow & UI

| Package            | dl/wk | Why                                                                                                                         |
| ------------------ | ----- | --------------------------------------------------------------------------------------------------------------------------- |
| pi-btw             | 2.2k  | Side questions without polluting session history                                                                            |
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

These are fetched directly from the upstream GitHub repo at a pinned tag (`v1.11.0` by default; override with `LC_REF=main ./install.sh`) rather than installed as npm packages. They are tuned for small local models and add **zero always-on tool schemas**.

> **Opt-in — off by default.** These interceptors inject "harness intervention" messages and `context-watchdog` can wedge a live session on a mid-run compaction ([oh-my-pi#4786](https://github.com/oh-my-pi/oh-my-pi/issues/4786)) — behaviour that only pays off when driving small local models. Enable with `PI_CRUST_LOCAL_HARDENING=1 ./install.sh`. When it's off, the installer removes any previously-vendored copies (pi auto-loads every `extensions/` subdir at boot, so a stale interceptor would keep firing).

| Extension | What it does |
| --- | --- |
| read-guard | Trims oversized `read` results when the estimated token count would exceed the live context window. Window-relative, so it is inert on large windows. |
| output-parser | Detects fenced code blocks, `\`\`\`tool`, `<tool_call>`, and bare-JSON tool-call attempts in assistant text and nudges the model back to native tool calls. |
| quality-monitor | Catches empty responses, unknown/hallucinated tool names, malformed arguments, and repeated tool-call loops; steers the model with a correction message (capped at 2 consecutive corrections). |
| context-watchdog | Fires `ctx.compact()` at a configurable percentage of the live context window (default 80%, tunable via `LITTLE_CODER_COMPACT_AT_PERCENT`) to prevent small-window overflows. |

Tool-name strings in `quality-monitor` are sed-patched during fetch from little-coder conventions (`Read/Write/Edit/Bash/Glob/Grep/WebFetch/WebSearch`) to pi conventions (`read/write/edit/bash/find/grep/web_search/fetch_content`). They are **not tracked by `/updates`**; refresh by re-running install with `LC_REF=main` or by bumping the pinned tag in `install.sh`.

### Known gaps

- **Checkpoint/rewind without touching project git** — no current solution (pi-chrono removed).

## Setup notes

- **Figma access is dual-path**: register Figma's official Dev Mode MCP server with pi-mcp-adapter for deep design context; use @pi-stef/figma for quick token-lean reads (needs a PAT in `~/.pi/sf/figma/config.json`, chmod 600 — manual).
- **Update notifications + changelogs**: the script installs `extensions/updates.ts` into `~/.pi/agent/extensions/` — on startup it checks every installed package against npm's latest dist-tag (fire-and-forget, never delays boot; silent offline) and shows a one-line notice when pins trail the registry. `/updates` opens a full-screen pager over the outdated packages (or `/updates <pkg>` directly): arrow keys scroll the full release notes between your installed version and latest (GitHub releases, npm publish dates as fallback), ←/→ switch packages, `u` upgrades — re-pinning settings.json to the exact new version (bump the install.sh pin to match) — and `q` closes. Named `/updates` because `/changelog` is a pi builtin. No unattended auto-install — upgrades stay explicit and pinned. Ecosystem alternatives vetted: pi-updater (117/wk) wraps pi's native update banner into an install prompt but has no changelogs and auto-installs latest, which fights the pin policy; @pi-unipi/updater (70/wk) is Unipi-only.
- **Local models via [llama.cpp](https://github.com/ggml-org/llama.cpp)**: `pi-llama-cpp` discovers the models exposed by the server dynamically on every pi boot and supports single-model servers, multi-model routers, multimodal detection, and model loading/switching via `/models`. The installer adds `llamaServerUrl: "http://127.0.0.1:8010"` to `~/.pi/agent/settings.json` when no llama.cpp URL is already configured. Override it per project in `.pi/settings.json`, globally in `~/.pi/agent/settings.json`, or with `LLAMA_SERVER_URL`; semicolon-separated URLs enable multiple servers.
- **Local models via [oMLX](https://github.com/jundot/omlx)**: the script installs `extensions/omlx.ts` into `~/.pi/agent/extensions/` — an async extension factory that fetches `/v1/models` from `$OMLX_URL` on every pi boot and registers the provider dynamically. It's driven by `OMLX_URL`, and **the installer sets this up for you**: if you already exported `OMLX_URL`, or an omlx server answers on the default `http://127.0.0.1:8090` during install, it appends `export OMLX_URL=…` to your shell profile (`~/.zshenv` for zsh — read by every shell — else `~/.bash_profile`/`~/.profile`), idempotently. Otherwise it prints the exact export line to add. Without `OMLX_URL` the extension does nothing (this silent no-op is the usual reason "no omlx models show up"), and it stays a no-op whenever the server is down — so the export is safe to leave in place. Point it elsewhere by exporting `OMLX_URL` before running install. New models appear in `/model` on the next boot with no config edits. Context windows come from `max_model_len`; non-chat utilities (OCR/embeddings) are filtered out. For small local models (e.g. Qwen 27B), the vendored little-coder extensions provide additional guardrails (`read-guard`, `context-watchdog`, `output-parser`, `quality-monitor`) — enable them with `PI_CRUST_LOCAL_HARDENING=1 ./install.sh` (off by default; see above). Notes: the dummy `apiKey: "omlx"` is required for keyless local servers to show in `/model`; compat is pinned to `system` role + `max_tokens` for MLX chat templates; flip `reasoning: false` in the extension if you serve a thinking model. Ecosystem alternative if you outgrow it: `@hypabolic/crossbar` (310/wk, pi-hypa's author) — generic Ollama/LM Studio/any-OpenAI-server connector with in-TUI onboarding.
- **Token usage analysis** - Use `pi -e npm:pi-token-burden` to get a breakdown of token usage by package.
- **pi-lens LSP server discovery** - `pi-lens` relies on language servers to function. The script installs `typescript-language-server`, `vscode-json-language-server`, and `yaml-language-server` globally into the same Node environment that pi uses (`NVM_BIN`), so pi-lens can discover them automatically.
- **pi-memory search backend** - `pi-memory` relies on `qmd` for vector search. The script installs `@tobilu/qmd` globally alongside the LSPs.
- **pi-sandbox configuration** - The script widens `pi-sandbox`'s default `allowRead` config to cover `~/.nvm`, `~/.gitconfig`, `~/.pi`, and project directories. Without this, git subprocesses abort (due to blocked `.gitconfig` reads) and extensions fail to find node. In pi-sandbox 0.6+, writable paths are also readable, and project-local settings compose with the global settings instead of replacing them.

## Known overlaps

- **pi-zentui vs plan-mode statusline** — @narumitw/pi-plan-mode emits plan state to the statusline; verify zentui renders it.
- **plan-mode vs extension tools** — plan mode hides extension tools by default while active, including pi-goal, pi-xtodo, and pi-fff tools; use `/plan tools` to re-enable the tools needed for that session.
- **pi-opencode-go-cache vs `PI_CACHE_RETENTION=long`** — the env var gets you `prompt_cache_retention` and `prompt_cache_key`, but not `cache_control` breakpoints (pi-ai only stamps those when `cacheControlFormat: "anthropic"` is set in model compat, and opencode-go models don't). The extension sets all three knobs for every opencode-go model. They're additive, not conflicting — keep both.
