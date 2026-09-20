# pi-crust → OpenCode

How to reproduce the pi-crust development experience in [OpenCode](https://opencode.ai/docs).

**Short version:** OpenCode is a natively agentic terminal client with a strong built-in feature set — primary agents (Build/Plan) + subagents (General/Explore/Scout), MCP, granular permissions, **native loop detection (`doom_loop`)**, LSP servers, Agent Skills, `/undo` + `/redo`, and native compaction. Much of pi-crust maps to config in `opencode.json` + `AGENTS.md`. The gaps are filled by **OpenCode plugins** (local or npm JS/TS with lifecycle hooks) and a few MCP servers.

Notably, pi-crust's caching stack (`pi-opencode-go-provider` + `pi-opencode-go-cache`) exists _to bring OpenCode Go's prompt caching into pi_ — so on OpenCode itself, that capability is inherent.

Config lives in `opencode.json` (project) or `~/.config/opencode/` (global). Plugins ship from [the ecosystem](https://opencode.ai/docs/ecosystem) or your own `plugin/` dir.

Driving goals: **Intelligence · Reliability · Caching · Efficiency**.

---

## Capability map

| pi-crust capability               | pi package                      | OpenCode equivalent                                                                          | Native?                    |
| --------------------------------- | ------------------------------- | -------------------------------------------------------------------------------------------- | -------------------------- |
| MCP servers                       | pi-mcp-adapter                  | `mcp` block in `opencode.json` (local + remote)                                              | ✅ native                  |
| Web search + fetch                | pi-web-access                   | Provider web tools / MCP (fetch, Exa, Brave)                                                 | ⚠️ MCP                     |
| Isolated subagents                | pi-subagents                    | Built-in `general`/`explore`/`scout` + custom agents in `agent/`                             | ✅ native                  |
| OS-level sandboxing + approvals   | pi-sandbox                      | `permission` block (`allow`/`ask`/`deny`, per-tool + Bash glob) + `external_directory` guard | ✅ native                  |
| Structured questions to user      | @xynogen/pix-ask                | Plugin custom tool, or agent asks in-band                                                    | ⚠️ plugin                  |
| Todo tracking                     | @xaccefy/pi-xtodo               | Built-in todo tool                                                                           | ✅ native                  |
| Persistent memory                 | pi-hermes-memory                | `AGENTS.md` rules (global + project)                                                         | ✅ native (static)         |
| Session search                    | pi-hermes-memory                | Session list/resume; no semantic index → plugin                                              | ⚠️ plugin                  |
| Secret scanning                   | pi-hermes-memory                | `tool.execute.before` plugin hook                                                            | ⚠️ plugin                  |
| Human-reviewed habit learning     | pi-experiences                  | Plugin writing to `AGENTS.md` on approval                                                    | ⚠️ plugin                  |
| Checkpoint / rewind               | pi-chrono                       | `/undo` + `/redo` (message + file snapshots)                                                 | ✅ native (session-scoped) |
| Stop-loss on long/expensive tasks | pi-stop                         | Plugin on session events; no native cost abort                                               | ⚠️ plugin                  |
| Read-only plan mode               | @narumitw/pi-plan-mode          | Built-in **Plan** agent (read-only)                                                          | ✅ native                  |
| Persistent goal tracking          | @narumitw/pi-goal               | Todo tool + `AGENTS.md`; no dedicated goal state                                             | ⚠️ pattern                 |
| Diff review                       | pi-slopchop                     | `/undo` + `permission: {edit: ask}` for pre-write review                                     | ✅ native pattern          |
| LSP / type-check feedback         | pi-lens                         | LSP servers config (native)                                                                  | ✅ native                  |
| Fuzzy file / @-mention            | @ff-labs/pi-fff                 | `@`-file mention + built-in fuzzy finder                                                     | ✅ native                  |
| Prompt caching                    | pi-opencode-go-cache + provider | Provider-level (Anthropic/Bedrock auto); OpenCode Go native here                             | ✅ native                  |
| Token usage monitoring            | pi-token-burden                 | Token/cost shown in TUI                                                                      | ✅ native                  |
| Deferred / on-demand tool loading | tool-manager (extensions/)      | Agent-scoped tools (`tools` per agent); no lazy loader                                       | ⚠️ pattern                 |
| Loop / hallucination guard        | little-coder (vendored)         | **`doom_loop` native** (blocks at N identical tool calls)                                    | ✅ native                  |
| Side questions                    | @narumitw/pi-btw                | New session/tab; no pollution-free `/btw` → plugin                                           | ⚠️ workaround              |
| Statusline / TUI polish           | pi-open-tui                     | Built-in TUI + themes                                                                        | ✅ native                  |
| Metric-driven experiment loops    | pi-autoresearch                 | Skill/agent + git-tracked state; plugin to orchestrate                                       | ⚠️ skill/plugin            |
| Update notifier / changelog       | — (dropped 2026-09-19)           | `opencode upgrade`                                                                           | ✅ native                  |
| Browser automation                | pi-agent-browser-native         | Playwright MCP                                                                               | ⚠️ MCP                     |
| Screenshot vision                 | atlas-vision-mcp                | Native image input + Playwright screenshots                                                  | ✅ native                  |
| Figma                             | @pi-stef/figma                  | Figma Dev Mode MCP                                                                           | ⚠️ MCP                     |

**Bottom line:** ~14 native (incl. loop detection + caching), ~7 plugin hooks/patterns, ~3 MCP servers.

---

## What you actually install

### 1. `opencode.json` — the core config

```jsonc
{
  "$schema": "https://opencode.ai/config.json",
  "permission": {
    "edit": "ask", // pre-write diff review (pi-slopchop)
    "bash": { "rm *": "ask", "git push*": "ask", "*": "allow" },
    "external_directory": "ask", // pi-sandbox-ish guard
  },
  "mcp": {
    "playwright": {
      "type": "local",
      "command": ["npx", "-y", "@playwright/mcp@latest"],
    },
    "fetch": { "type": "local", "command": ["npx", "-y", "mcp-server-fetch"] },
  },
  "lsp": {
    /* pi-lens: enable per-language servers */
  },
}
```

`doom_loop` (little-coder's loop/quality guard analogue) is on by default — tune its identical-call threshold rather than installing anything.

### 2. Plugins — pick per need

OpenCode plugins are JS/TS modules exporting lifecycle hooks: `tool.execute.before`, `tool.execute.after`, session events, and custom tools. This one mechanism covers most of pi-crust's reliability/efficiency layer.

| pi package              | Plugin hook           | What it does                                             |
| ----------------------- | --------------------- | -------------------------------------------------------- |
| pi-hermes (secret scan) | `tool.execute.before` | Reject `read`/`edit` on `.env`, key patterns             |
| pi-hypa-style trimming  | `tool.execute.after`  | Trim/compress large read output before it enters context |
| pi-stop                 | session events        | Abort when a cost/time threshold is hit                  |
| pi-experiences          | session-end event     | Append approved "habits" to `AGENTS.md`                  |
| pi-xtodo carryover      | session events        | Persist todos across sessions                            |
| pix-ask                 | custom tool           | Structured multiple-choice prompt                        |

### 3. Web search — pick one (multiple solutions)

| Option                                                   | Pros                                      | Cons                                                        |
| -------------------------------------------------------- | ----------------------------------------- | ----------------------------------------------------------- |
| **Provider-native web tool** (some models expose search) | Zero extra process; billed with the model | Only some providers; quality varies                         |
| **Exa / Brave / Tavily MCP**                             | High-quality results, citations           | API key + running MCP server; tool schemas add context cost |
| **`mcp-server-fetch` (fetch only)**                      | Lightweight; good for known URLs          | No search — agent must already have the URL                 |

Recommended: `mcp-server-fetch` for fetch + one search MCP (Exa or Brave) scoped to a research subagent to keep schemas out of the main context.

### 4. Browser / Figma — MCP

- Playwright MCP for `pi-agent-browser-native` + screenshot vision (covers `atlas-vision-mcp`).
- Figma Dev Mode MCP for `@pi-stef/figma`.

---

## Driving-goal notes

- **Intelligence** — Per-agent `model` in agent config (cheap model for Explore/Scout, strong model for Build/architecture). OpenCode Zen gives a curated, quality-ranked model list — use it instead of hand-maintaining a provider snapshot (pi-crust's omlx.ts discovery).
- **Reliability** — `doom_loop` is native loop protection (little-coder quality-monitor for free). Granular `permission` + `external_directory` replicate pi-sandbox's approvals. `tool.execute.before` hooks give deterministic pre-flight guards (deny bad Bash, block secrets) that pi needed extra packages for.
- **Caching** — Handled at the provider layer (Anthropic/Bedrock prompt caching is automatic). No `pi-opencode-go-cache` equivalent needed — that package exists _because_ pi's OpenCode-Go path didn't stamp `cache_control` breakpoints; native OpenCode does. Prefer OpenCode Zen / cache-friendly providers.
- **Efficiency** — Subagents (Explore/Scout) isolate high-volume search output and scope tool schemas — the native analogue of pi-crust's deferred tool loading. Add a `tool.execute.after` plugin to trim large Bash output. Native compaction keeps the window bounded; token/cost sits in the TUI (pi-token-burden).

## Notable gaps vs pi-crust

- **Content-addressed checkpoints across sessions** — `/undo` is session-scoped (like Claude Code's `/rewind`), not the durable `~/.pi/chrono` journal pi-chrono provides. Rely on git commits for anything longer-lived.
- **Semantic session search** — no hermes-style index; write a plugin over the session store if you need it.
- **Cost/time stop-loss** — no native pi-stop equivalent; a session-event plugin must enforce the budget.
- **`/btw` side questions** — no first-class "ask without polluting history"; spin a scratch session or a plugin custom tool (pi-crust uses @narumitw/pi-btw).
