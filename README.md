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

- **pi >= 0.80** — `npm install -g --ignore-scripts @earendil-works/pi-coding-agent` (`--ignore-scripts` per pi's supply-chain guidance). Older pi lacks the `pi-ai/compat` export that pi-web-access, pi-hermes-memory, and pi-experiences import. If you have pi under multiple node installs (nvm + homebrew), upgrade the one that wins on `PATH` — `head -1 $(which pi)` is `#!/usr/bin/env node`, so pi runs under your PATH node.
- **Node.js 22.19+** — pi-experiences' engine floor; the script's config steps also use `node`.
- **ripgrep** — `brew install ripgrep`. pi's builtin `grep` tool spawns `rg`, and pi-rtk-optimizer groups `rg` results.

Good to know before first run:

- **The script installs a `min-release-age=7` guard** — it copies the repo's [.npmrc](.npmrc) to `~/.pi/agent/npm/.npmrc`, so nothing published in the last 7 days resolves into the agent. Needs npm ≥ 11.12 to enforce; older npm prints `Unknown project config "min-release-age"` and ignores it (harmless). The gate also blocks exact pins younger than 7 days (`ETARGET … with a date before …`), so the install loop retries a blocked pin once with `npm_config_min_release_age=0` — the pin itself is the verified control — while the guard stays active for floating transitive deps and everything else.
- **First boot is slow (~4 min)** — one-time indexing (hermes session index, fff cache, TS extension transpile). Subsequent boots take seconds.
- **Figma MCP connection errors at boot are harmless** — the official Dev Mode server (127.0.0.1:3845) is only up while the Figma desktop app runs.

The script also applies token-efficiency config defaults:

- **Heavy/Situational tools disabled by default** (`extensions: ["!**"]` in `~/.pi/agent/settings.json`) — `pi-agent-browser-native` (~4k tokens), `atlas-vision-mcp` (~1.7k tokens), `@pi-stef/figma`, and `pi-autoresearch` are disabled by default to save context window. Re-enable them via `pi config` mid-session when needed. *(Note: autonomous lazy-loading via tools like `pi-lazy-extensions` exists, but is currently too new for the pi-crust stack).*
- **pi-subagents compact tool description** (`~/.pi/agent/extensions/subagent/config.json`) — halves its ~4.7k-char always-on tool description.
- **Official Figma MCP pinned to proxy-only** (`directTools: false` in `~/.pi/agent/mcp.json`) — @pi-stef/figma is the direct-tool path; the official Dev Mode server stays reachable through the `mcp` proxy tool without registering its ~10 tool schemas alongside.
- **Native module rebuild** — `npm rebuild better-sqlite3` in `~/.pi/agent/npm` so hermes' sqlite binding matches the node ABI pi actually runs under (nvm/homebrew node mismatches otherwise break live session indexing at boot).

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

## The stack (24 packages)

### Core — Claude Code parity

| Package                            | dl/wk | Why                                                                                                                                                                                                                        |
| ---------------------------------- | ----- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| pi-mcp-adapter                     | 41k   | MCP server support                                                                                                                                                                                                         |
| pi-web-access                      | 29k   | Web search + URL fetch                                                                                                                                                                                                     |
| pi-subagents                       | 27.5k | Isolated subagents (Task-tool equivalent)                                                                                                                                                                                  |
| @gotgenes/pi-permission-system     | 7.9k  | Per-tool permission prompts (pi is YOLO by default)                                                                                                                                                                        |
| @xynogen/pix-ask                   | 600   | Structured questions to the user                                                                                                                                                                                           |
| pi-sandbox                         | 827   | OS-level sandboxing (Claude Code sandbox equivalent) — prompts alone don't contain an approved command; chosen over pi-landstrip (2.3k, Linux Landlock only)                                                               |
| @xaccefy/pi-xtodo                  | 600   | Simplified multi-step todo tracking                                                                                                                                                                                        |
| pi-hermes-memory                   | 2.4k  | Persistent memory + session search + secret scanning                                                                                                                                                                       |
| pi-experiences                     | ~700  | Human-reviewed habit learning — proposes "When → Do" habits from repeated corrections, nothing activates without approval. Complements hermes (facts) with behavior. Caveat: brand-new research package, single maintainer |
| pi-chrono                          | 175   | Checkpoint/rewind (Claude Code `/rewind` equivalent) — captures file state before every turn, `/chrono` rolls back files + forks the session, with diff preview. Stores journals + content-addressed blobs in `~/.pi/chrono/` and ignores `.git` entirely — no project-git pollution. Below the download threshold but the only rewind option that doesn't write into the project `.git`; chosen over pi-rewind (349/wk, stores checkpoints as git refs in the project repo) |

### Planning & review

| Package                | dl/wk | Why                                                                                                                                                                                                               |
| ---------------------- | ----- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| @narumitw/pi-plan-mode | 1.6k  | Read-only `/plan` mode; chosen over pi-plan (1 release ever, 103/wk), @juanibiapina/pi-plan (stale since March), and @plannotator/pi-extension (7.1k but open bugs: #922 drops base system prompt, #956 security) |
| pi-slopchop            | 721   | Terminal diff review with FIX/DISCUSS annotations — for large PR reviews                                                                                                                                          |

### Reliability & token efficiency

| Package                   | dl/wk | Why                                                                                                                                                                     |
| ------------------------- | ----- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| pi-lens                   | 8.5k  | LSP/linter/type-check feedback loop; chosen over @narumitw/pi-lsp (3k)                                                                                                  |
| @ff-labs/pi-fff           | 5.1k  | Fuzzy file/content search — fills Claude Code's @-file-mention ergonomics                                                                                               |
| @hypabolic/pi-hypa        | 4.2k  | Keeps noisy tool output out of context                                                                                                                                  |
| pi-rtk-optimizer          | 2.1k  | RTK command rewriting + tool output compression                                                                                                                         |
| @isr4el-silv4/loop-guard  | 37    | Detects repeated/empty/hallucinated turns on weak local models; below the pi-crust download threshold but chosen explicitly for small-model reliability                 |
| pi-opencode-go-cache      | 112   | Prompt caching for OpenCode Go models (deepseek, mimo, kimi, qwen, minimax) — stamps `prompt_cache_key`, 24h retention, and `cache_control` breakpoints; 80–95% input savings on long sessions |

### Workflow & UI

| Package         | dl/wk | Why                                                                                                                         |
| --------------- | ----- | --------------------------------------------------------------------------------------------------------------------------- |
| pi-btw          | 2.2k  | Side questions without polluting session history                                                                            |
| pi-zentui       | 1.5k  | Starship-style statusline + TUI polish; chosen over pi-powerbar (396), @narumitw/pi-statusline (1k), @zigai/pi-footer (494) |
| pi-autoresearch | 1k    | Metric-driven experiment loops (run → measure → keep/discard); state lives in git, not context                              |

### Frontend & design (Figma Config 2026 additions)

| Package                 | dl/wk | Why                                                                                                                                                                       |
| ----------------------- | ----- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| pi-agent-browser-native | 2.1k  | Browser automation for UI/prototype verification; chosen over pire-browser (2.5k, Firefox-only), pi-chrome (1.4k, acts as your profile), pi-chrome-devtools (1k, raw CDP) |
| atlas-vision-mcp        | 774   | Screenshot vision bridge so text-only cheap models can verify UI — pairs with autoresearch loops                                                                          |
| @pi-stef/figma          | 466   | Figma REST tools with compact design context + Jira-linked summaries; complements the official Figma MCP server (via pi-mcp-adapter) for quick, token-lean reads          |

### Vendored from [little-coder](https://github.com/itayinbarr/little-coder) (Apache-2.0)

These are fetched directly from the upstream GitHub repo at a pinned tag (`v1.11.0` by default; override with `LC_REF=main ./install.sh`) rather than installed as npm packages. They are tuned for small local models and add **zero always-on tool schemas**.

| Extension | What it does |
| --- | --- |
| read-guard | Trims oversized `read` results when the estimated token count would exceed the live context window. Window-relative, so it is inert on large windows and safe to leave always-on. |
| output-parser | Detects fenced code blocks, `\`\`\`tool`, `<tool_call>`, and bare-JSON tool-call attempts in assistant text and nudges the model back to native tool calls. |
| quality-monitor | Catches empty responses, unknown/hallucinated tool names, malformed arguments, and repeated tool-call loops; steers the model with a correction message (capped at 2 consecutive corrections). |
| context-watchdog | Fires `ctx.compact()` at a configurable percentage of the live context window (default 80%, tunable via `LITTLE_CODER_COMPACT_AT_PERCENT`) to prevent small-window overflows. |

Tool-name strings in `quality-monitor` are sed-patched during fetch from little-coder conventions (`Read/Write/Edit/Bash/Glob/Grep/WebFetch/WebSearch`) to pi conventions (`read/write/edit/bash/find/grep/web_search/fetch_content`). They are **not tracked by `/updates`**; refresh by re-running install with `LC_REF=main` or by bumping the pinned tag in `install.sh`.

### Known gaps

- ~~Checkpoint/rewind without touching project git~~ — closed by `pi-chrono` (journals + blobs live in `~/.pi/chrono/`, never in the project).

## Setup notes

- **Figma access is dual-path**: register Figma's official Dev Mode MCP server with pi-mcp-adapter for deep design context; use @pi-stef/figma for quick token-lean reads (needs a PAT in `~/.pi/sf/figma/config.json`, chmod 600 — manual).
- **Update notifications + changelogs**: the script installs `extensions/updates.ts` into `~/.pi/agent/extensions/` — on startup it checks every installed package against npm's latest dist-tag (fire-and-forget, never delays boot; silent offline) and shows a one-line notice when pins trail the registry. `/updates` opens a full-screen pager over the outdated packages (or `/updates <pkg>` directly): arrow keys scroll the full release notes between your installed version and latest (GitHub releases, npm publish dates as fallback), ←/→ switch packages, `u` upgrades — re-pinning settings.json to the exact new version (bump the install.sh pin to match) — and `q` closes. Named `/updates` because `/changelog` is a pi builtin. No unattended auto-install — upgrades stay explicit and pinned. Ecosystem alternatives vetted: pi-updater (117/wk) wraps pi's native update banner into an install prompt but has no changelogs and auto-installs latest, which fights the pin policy; @pi-unipi/updater (70/wk) is Unipi-only.
- **Local models via [oMLX](https://github.com/jundot/omlx)**: the script installs `extensions/omlx.ts` into `~/.pi/agent/extensions/` — an async extension factory that fetches `/v1/models` from `$OMLX_URL` on every pi boot and registers the provider dynamically. Opt-in: add `export OMLX_URL=http://127.0.0.1:8090` (or wherever your server runs) to your shell profile; without it the extension does nothing. New models appear in `/model` on the next boot with no config edits; when the server is down it's a silent no-op. Context windows come from `max_model_len`; non-chat utilities (OCR/embeddings) are filtered out. For small local models (e.g. Qwen 27B), the vendored little-coder extensions provide additional guardrails: `read-guard` trims oversized reads, `context-watchdog` compacts at a percentage of the live window, `output-parser` recovers from malformed tool-call syntax, and `quality-monitor` + `loop-guard` catch repeated/hallucinated turns. Notes: the dummy `apiKey: "omlx"` is required for keyless local servers to show in `/model`; compat is pinned to `system` role + `max_tokens` for MLX chat templates; flip `reasoning: false` in the extension if you serve a thinking model. Ecosystem alternative if you outgrow it: `@hypabolic/crossbar` (310/wk, pi-hypa's author) — generic Ollama/LM Studio/any-OpenAI-server connector with in-TUI onboarding.
- **Token usage analysis** - Use `pi -e npm:pi-token-burden` to get a breakdown of token usage by package.
- **pi-lens LSP server discovery** - `pi-lens` relies on language servers to function. The script installs `typescript-language-server`, `vscode-json-language-server`, and `yaml-language-server` globally into the same Node environment that pi uses (`NVM_BIN`), so pi-lens can discover them automatically.
- **pi-sandbox configuration** - The script widens `pi-sandbox`'s default `allowRead` config to cover `~/.nvm`, `~/.gitconfig`, `~/.pi`, and project directories. Without this, git subprocesses abort (due to blocked `.gitconfig` reads) and extensions fail to find node.

## Known overlaps

- **pi-hypa vs pi-rtk-optimizer** — both touch tool-output size (hypa hides output from context; rtk-optimizer rewrites/compresses commands). Complementary in principle; if you see doubled behavior or conflicts, drop rtk-optimizer first.
- **loop-guard vs quality-monitor** — both catch repeated tool calls, but smoke-tested (forced 7 identical `read` calls with both loaded): they stagger cleanly with no same-turn double-correction. quality-monitor steers a correction message on the 2nd identical call and backs off after 2; loop-guard is silent until the 5th (exactRepeatThreshold 4), then escalates through system-prompt hints → tool-call block → terminate. Coverage is otherwise disjoint (qm: empty responses, hallucinated tool names, malformed args; lg: fuzzy/cycle loops, thinking loops, result stagnation). Keep both.
- **pi-zentui vs plan-mode statusline** — @narumitw/pi-plan-mode emits plan state to the statusline; verify zentui renders it.
- **pi-opencode-go-cache vs `PI_CACHE_RETENTION=long`** — the env var gets you `prompt_cache_retention` and `prompt_cache_key`, but not `cache_control` breakpoints (pi-ai only stamps those when `cacheControlFormat: "anthropic"` is set in model compat, and opencode-go models don't). The extension sets all three knobs for every opencode-go model. They're additive, not conflicting — keep both.
- **pi-chrono vs pi-btw / session forking** — pi-chrono hooks `session_before_fork` to restore file state on `/tree` navigation and `/chrono` rollback. pi-btw also forks sessions for side questions. Untested interaction: if a btw side-session fork ever triggers a file restore, drop a note upstream and use `/chrono` explicitly instead.
