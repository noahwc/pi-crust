# pi-crust

A curated [pi.dev](https://pi.dev) harness stack, loosely modeled on [LazyPi](https://lazypi.org/) but re-selected against three criteria (checked 2026-07-13):

- **>250 npm downloads/week** — widely used enough to trust
- **Actively maintained** — recent releases, multiple versions
- **Token-efficient and reliable** — Claude Code-like usability without the bloat

```bash
./install.sh
```

Re-run anytime; `pi install` skips what's already installed.

The script also applies token-efficiency config defaults:

- **atlas-vision-mcp disabled by default** (`extensions: ["!**"]` in `~/.pi/agent/settings.json`) — its 11 tools cost ~1.7k tokens per request and only help text-only models. Re-enable via `pi config`.
- **pi-subagents compact tool description** (`~/.pi/agent/extensions/subagent/config.json`) — halves its ~4.7k-char always-on tool description.
- **Official Figma MCP pinned to proxy-only** (`directTools: false` in `~/.pi/agent/mcp.json`) — @pi-stef/figma is the direct-tool path; the official Dev Mode server stays reachable through the `mcp` proxy tool without registering its ~10 tool schemas alongside.

It also shims your Claude Code assets into pi (each step skipped if the source doesn't exist):

- **Skills** — `~/.claude/skills` is added to pi's `skills` paths in `~/.pi/agent/settings.json`. Both use the same Agent Skills `SKILL.md` standard; pi ignores unknown frontmatter fields.
- **Agents** — `~/.claude/agents/*.md` are symlinked into `~/.pi/agent/agents/claude/` for pi-subagents (same `name`/`description`/`tools`/`model` frontmatter). Caveats: Claude tool names (`Read`, `Bash`) and model aliases (`sonnet`) may not resolve to pi equivalents — remove or adjust those fields if a shimmed agent misbehaves. Re-run the script to pick up new agents.
- **CLAUDE.md** — project-level `CLAUDE.md` files (cwd + parent dirs) already work natively. Globally, `~/.claude/CLAUDE.md` is symlinked as `~/.pi/agent/CLAUDE.md` unless an `AGENTS.md`/`CLAUDE.md` already exists there (`AGENTS.md` wins if both exist). Caveat: Claude's `@file.md` import syntax is not expanded by pi.

And it installs an **`auditor` subagent** (`~/.pi/agent/agents/pi-crust/auditor.md`) — a read-only reviewer with only `read, grep, find, ls` (no bash/edit/write), safe on untrusted diffs and lean per the Terminal-Bench lesson that fewer tools sharpen tool selection. Use it via `/run auditor "Review this diff"` or let pi-subagents dispatch it.

Recommended (manual, from the official pi docs):

- Install pi itself with `npm install -g --ignore-scripts @earendil-works/pi-coding-agent` — pi's supply-chain hardening guidance; it needs no lifecycle scripts.
- Add `export PI_CACHE_RETENTION=long` to your shell profile — extended prompt caching where the provider supports it, cheaper long sessions.
- Global conventions live in `~/.pi/agent/AGENTS.md` (pi also walks up parent dirs for `AGENTS.md`/`CLAUDE.md`).
- Read-only top-level sessions: `alias pi-review='pi --tools read,grep,find,ls'` — no write/edit/bash, safer and leaner for large PR review.
- Route models per workload: strong model + `--thinking high` for architecture/debugging, cheap model for routine edits (per-run: `/run worker[model=claude-haiku-4-5] "..."`, or pin `subagents.defaultModel` in settings). Compaction is already on by default (summarizes at the context limit, keeps the last ~20k tokens), so long cheap-model loops don't hit a quality cliff.

## The stack (21 packages)

### Core — Claude Code parity

| Package                            | dl/wk | Why                                                                                                                                                                                                                        |
| ---------------------------------- | ----- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| pi-mcp-adapter                     | 41k   | MCP server support                                                                                                                                                                                                         |
| pi-web-access                      | 29k   | Web search + URL fetch                                                                                                                                                                                                     |
| pi-subagents                       | 27.5k | Isolated subagents (Task-tool equivalent)                                                                                                                                                                                  |
| @gotgenes/pi-permission-system     | 7.9k  | Per-tool permission prompts (pi is YOLO by default)                                                                                                                                                                        |
| @juicesharp/rpiv-ask-user-question | 4.5k  | Structured questions to the user                                                                                                                                                                                           |
| pi-sandbox                         | 827   | OS-level sandboxing (Claude Code sandbox equivalent) — prompts alone don't contain an approved command; chosen over pi-landstrip (2.3k, Linux Landlock only)                                                               |
| @juicesharp/rpiv-todo              | 4k    | Live todo overlay (TodoWrite equivalent)                                                                                                                                                                                   |
| pi-hermes-memory                   | 2.4k  | Persistent memory + session search + secret scanning                                                                                                                                                                       |
| pi-experiences                     | ~700  | Human-reviewed habit learning — proposes "When → Do" habits from repeated corrections, nothing activates without approval. Complements hermes (facts) with behavior. Caveat: brand-new research package, single maintainer |

### Planning & review

| Package                | dl/wk | Why                                                                                                                                                                                                               |
| ---------------------- | ----- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| @narumitw/pi-plan-mode | 1.6k  | Read-only `/plan` mode; chosen over pi-plan (1 release ever, 103/wk), @juanibiapina/pi-plan (stale since March), and @plannotator/pi-extension (7.1k but open bugs: #922 drops base system prompt, #956 security) |
| pi-slopchop            | 721   | Terminal diff review with FIX/DISCUSS annotations — for large PR reviews                                                                                                                                          |

### Reliability & token efficiency

| Package            | dl/wk | Why                                                                       |
| ------------------ | ----- | ------------------------------------------------------------------------- |
| pi-lens            | 8.5k  | LSP/linter/type-check feedback loop; chosen over @narumitw/pi-lsp (3k)    |
| @ff-labs/pi-fff    | 5.1k  | Fuzzy file/content search — fills Claude Code's @-file-mention ergonomics |
| @hypabolic/pi-hypa | 4.2k  | Keeps noisy tool output out of context                                    |
| pi-rtk-optimizer   | 2.1k  | RTK command rewriting + tool output compression                           |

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

## Setup notes

- **Figma access is dual-path**: register Figma's official Dev Mode MCP server with pi-mcp-adapter for deep design context; use @pi-stef/figma for quick token-lean reads (needs a PAT in `~/.pi/sf/figma/config.json`, chmod 600).

## Known overlaps

- **pi-hypa vs pi-rtk-optimizer** — both touch tool-output size (hypa hides output from context; rtk-optimizer rewrites/compresses commands). Complementary in principle; if you see doubled behavior or conflicts, drop rtk-optimizer first.
- **pi-zentui vs plan-mode statusline** — @narumitw/pi-plan-mode emits plan state to the statusline; verify zentui renders it.
