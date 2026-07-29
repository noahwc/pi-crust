# pi-crust → Claude Code

How to reproduce the pi-crust development experience in [Claude Code](https://code.claude.com/docs).

**Short version:** pi-crust was explicitly modeled on Claude Code, so the large majority of the stack is **native** — you install almost nothing. Claude Code ships subagents, checkpoint/rewind, memory, hooks, MCP, skills, plan mode, sandboxing, permissions, and automatic prompt caching in the box. What pi-crust adds on top of pi (which is YOLO-by-default and leaner) is mostly already Claude Code's default behavior.

The work here is **configuration + a small plugin/marketplace layer**, not assembling 25 packages. Distribute the config as a **plugin** (skills + agents + hooks + MCP in one `.claude-plugin/`) or a team **marketplace** so it's reproducible.

Driving goals: **Intelligence · Reliability · Caching · Efficiency**.

---

## Capability map

| pi-crust capability               | pi package                      | Claude Code equivalent                                                                                                      | Native?                   |
| --------------------------------- | ------------------------------- | --------------------------------------------------------------------------------------------------------------------------- | ------------------------- |
| MCP servers                       | pi-mcp-adapter                  | `.mcp.json` / `claude mcp add` / plugin `mcpServers`                                                                        | ✅ native                 |
| Web search + fetch                | pi-web-access                   | `WebSearch` + `WebFetch` built-in tools                                                                                     | ✅ native                 |
| Isolated subagents                | @tintinweb/pi-subagents         | `Agent` tool + `.claude/agents/*.md` (Explore, Plan, general-purpose + custom)                                              | ✅ native                 |
| OS-level sandboxing + approvals   | pi-sandbox                      | Sandboxing (`/docs/en/sandboxing`) + permission modes (`default`/`acceptEdits`/`plan`/`dontAsk`/`bypassPermissions`)        | ✅ native                 |
| Structured questions to user      | @xynogen/pix-ask                | `AskUserQuestion` built-in tool                                                                                             | ✅ native                 |
| Multi-step todo tracking          | @xaccefy/pi-xtodo               | `TodoWrite` + `/tasks`                                                                                                      | ✅ native                 |
| Persistent memory                 | pi-hermes-memory                | `CLAUDE.md` hierarchy + auto memory + per-subagent `memory:` scopes                                                         | ✅ native                 |
| Session search                    | pi-hermes-memory                | `/resume`, `--continue`, transcript files                                                                                   | ✅ native (see notes)     |
| Secret scanning                   | pi-hermes-memory                | Not built in → hook (see table below)                                                                                       | ⚠️ plugin/hook            |
| Human-reviewed habit learning     | pi-experiences                  | Subagent `memory:` + a `Stop`/`SessionEnd` hook, or a skill                                                                 | ⚠️ pattern, not a package |
| Checkpoint / rewind               | pi-chrono                       | `/rewind` (auto-checkpoints every prompt; restore code/convo/both)                                                          | ✅ native                 |
| Stop-loss on long/expensive tasks | pi-stop                         | `Stop` hook + `--max-turns` cap; no cost-based auto-abort                                                                   | ⚠️ hook                   |
| Read-only plan mode               | @narumitw/pi-plan-mode          | Plan mode (`permission-mode plan`, `EnterPlanMode`)                                                                         | ✅ native                 |
| Persistent goal tracking          | @narumitw/pi-goal               | `TodoWrite` + a `Stop` hook gate (don't stop until goal met)                                                                | ⚠️ pattern                |
| Diff review with annotations      | pi-slopchop                     | `/rewind` + native diff review; VS Code ext diffs                                                                           | ✅ native (different UX)  |
| LSP / type-check feedback         | pi-lens                         | LSP plugins (official marketplace: TS/Python/Rust) + `PostToolUse` lint hook                                                | ⚠️ plugin                 |
| Fuzzy file / @-mention            | @ff-labs/pi-fff                 | `@`-file references + `Glob`/`Grep`                                                                                         | ✅ native                 |
| Prompt caching                    | pi-opencode-go-cache + provider | **Automatic** on Anthropic API — no config; forks reuse parent cache                                                        | ✅ native                 |
| Token usage monitoring            | pi-token-burden                 | `/cost` built-in + statusline token display                                                                                 | ✅ native                 |
| Deferred / on-demand tool loading | tool-manager (extensions/)      | Scope tools per subagent (`tools:` frontmatter); no main-session lazy loading                                               | ⚠️ pattern                |
| Side questions                    | pi-btw                          | `/btw` built-in                                                                                                             | ✅ native                 |
| Statusline / TUI polish           | pi-zentui                       | `/statusline` (statusline-setup agent)                                                                                      | ✅ native                 |
| Metric-driven experiment loops    | pi-autoresearch                 | Skill + `/goal` Stop-hook loops; state in git                                                                               | ⚠️ skill                  |
| Update notifier / changelog       | pi-package-updater              | `/plugin` marketplace updates + `claude update`                                                                             | ✅ native (marketplace)   |
| Browser automation                | pi-agent-browser-native         | Playwright MCP (scope inline to a subagent)                                                                                 | ⚠️ MCP                    |
| Screenshot vision                 | atlas-vision-mcp                | Native image input + Playwright screenshots                                                                                 | ✅ native                 |
| Figma                             | @pi-stef/figma                  | Figma Dev Mode MCP (`127.0.0.1:3845`)                                                                                       | ⚠️ MCP                    |
| Small-model guardrails            | little-coder (vendored)         | Mostly moot — Claude Code targets frontier models. Use `Stop`/`PostToolUse` hooks if driving a weak local model via a proxy | ⚠️ hooks                  |

**Bottom line:** ~15 of 25 are native, ~7 collapse into hooks/patterns, ~3 are a single MCP server each.

---

## What you actually install

Package everything below into one **plugin** and (optionally) a team **marketplace** (`.claude-plugin/marketplace.json`) so a teammate gets the whole setup with `/plugin install`.

```
crust-plugin/
├── .claude-plugin/plugin.json
├── agents/
│   └── auditor.md              # read-only reviewer: tools: Read, Grep, Glob
├── hooks/hooks.json            # lint feedback, secret scan, stop/goal guard
├── skills/
│   ├── autoresearch/SKILL.md
│   └── habit-miner/SKILL.md
├── .mcp.json                   # playwright, figma, others
└── .lsp.json                   # or install official LSP plugins instead
```

### 1. Reliability hooks (`hooks/hooks.json`)

These replace pi-lens, hermes secret scanning, pi-stop, and the little-coder loop/quality guards:

| Need                            | Hook                                                                             | pi analogue                           |
| ------------------------------- | -------------------------------------------------------------------------------- | ------------------------------------- |
| Type/lint feedback after edits  | `PostToolUse` matcher `Edit\|Write` → run tsc/eslint, return `additionalContext` | pi-lens                               |
| Block secret reads/writes       | `PreToolUse` matcher `Read\|Edit` → deny on `.env`/key patterns                  | pi-hermes secret scan                 |
| Don't stop until goal/tests met | `Stop` prompt/agent hook returning `{ok:false}`                                  | @narumitw/pi-goal + autoresearch gate |
| Loop / stall detection          | `Stop` `stop_hook_active` + continuation cap (built in)                          | little-coder quality-monitor          |
| Abort runaway/expensive runs    | `Stop` hook + `--max-turns`                                                      | pi-stop                               |

### 2. LSP feedback — pick one

| Option                                                   | Pros                                                            | Cons                                                              |
| -------------------------------------------------------- | --------------------------------------------------------------- | ----------------------------------------------------------------- |
| **Official LSP plugins** (marketplace: TS, Python, Rust) | Zero-config real-time diagnostics; maintained by Anthropic      | Only common languages; needs the language server binary installed |
| **Custom `.lsp.json` in your plugin**                    | Any language with an LSP server                                 | You maintain it; users must install the server                    |
| **`PostToolUse` lint hook**                              | Deterministic, runs your exact CI command, works for any linter | Not real-time (fires after edits); no hover/go-to-def             |

Recommended: official LSP plugins for common langs **+** a `PostToolUse` hook for your project's actual lint/typecheck command (belt and suspenders, mirrors pi-lens).

### 3. MCP servers (`.mcp.json`)

- **Browser:** Playwright MCP — scope it _inline to a subagent_ (`mcpServers` in agent frontmatter) so its tool schemas don't sit in the main context. This is the efficiency lesson behind pi-crust's deferred tool loading.
- **Figma:** official Dev Mode server at `http://127.0.0.1:3845/mcp` (only reachable while the desktop app runs).

---

## Driving-goal notes

- **Intelligence** — Route models per task: `model:` frontmatter per subagent (`haiku` for Explore/routine, `opus`/`sonnet` for architecture). `effort:` per subagent overrides session effort. This is pi-crust's per-workload routing, native.
- **Reliability** — Hooks are Claude Code's biggest advantage over pi: deterministic `PreToolUse` guards (deny/ask/allow/defer), `Stop`/`PostToolBatch` verification gates, and prompt/agent hooks that _evaluate_ before allowing a stop. Covers pi-stop, pi-goal, secret scanning, and the little-coder guards in one mechanism.
- **Caching** — Nothing to install. Anthropic prompt caching is automatic; forks reuse the parent's cache. pi-crust needed `pi-opencode-go-provider` + `pi-opencode-go-cache` + `PI_CACHE_RETENTION=long` only because OpenCode-Go models don't stamp cache breakpoints; on Anthropic it's default. Tune `cleanupPeriodDays` for transcript retention.
- **Efficiency** — Subagents keep verbose output out of the main window and scope heavy MCP/tool schemas away from the top-level context — the native analogue of pi-crust's deferred tool loading. `Explore`/`Plan` skip CLAUDE.md + git status to stay cheap. Auto-compaction is on by default. Track spend with `/cost` (pi-token-burden).

## Notable gaps vs pi-crust

- **Session full-text search** — hermes indexes every past session for semantic search. Claude Code has `/resume` + transcript files but no built-in cross-session semantic index. Closest: a skill that greps `~/.claude/projects/**/**.jsonl`, or an MCP server over the transcript store.
- **Cost/time stop-loss** — pi-stop aborts on a cost or time threshold; Claude Code only offers `--max-turns` + a manual `Stop` hook, not a spend ceiling.
- **Main-session deferred tool loading** — pi-crust's tool-manager lazy-loads dormant tool schemas via `search_tools`. Claude Code only isolates tools per subagent; there's no on-demand loading into the primary session.
