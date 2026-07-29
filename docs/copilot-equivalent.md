# pi-crust → GitHub Copilot (VS Code)

How to reproduce the pi-crust development experience in [GitHub Copilot / VS Code agent mode](https://code.visualstudio.com/docs/copilot/customization/overview).

**Short version:** Copilot is a different paradigm — an IDE agent with a **managed backend**. That flips the trade-offs vs pi-crust:

- **Caching and model plumbing are handled server-side** by GitHub. You get little manual control (a limitation, not a feature you configure).
- **Customization is native and rich**: instructions files, custom agents (`.agent.md`), agent skills (`SKILL.md`), prompt files, MCP servers, checkpoints, **deferred tool loading (`tool_search`)**, and **hooks (Preview)** all ship in VS Code.
- The third-party "package ecosystem" is thin compared to pi/Claude; you extend mostly via **MCP servers** + **custom agents/instructions** + **agent plugins (Preview marketplace bundles)**.

Copilot also reads Claude-format assets (`.claude/agents`, `CLAUDE.md`), so pi-crust's Claude shim partly carries over.

Driving goals: **Intelligence · Reliability · Caching · Efficiency**.

---

## Capability map

| pi-crust capability               | pi package                      | Copilot / VS Code equivalent                                             | Native?                   |
| --------------------------------- | ------------------------------- | ------------------------------------------------------------------------ | ------------------------- |
| MCP servers                       | pi-mcp-adapter                  | `.vscode/mcp.json` / MCP gallery / user profile                          | ✅ native                 |
| Web search + fetch                | pi-web-access                   | `#fetch` tool + web search MCP (Exa/Brave/Tavily)                        | ⚠️ MCP                    |
| Isolated subagents                | @tintinweb/pi-subagents         | Custom agents (`.agent.md`) + subagents (experimental) + handoffs        | ✅ native                 |
| OS-level sandboxing + approvals   | pi-sandbox                      | Per-tool confirmation prompts + MCP `sandboxEnabled` (macOS/Linux)       | ✅ native (MCP sandbox)   |
| Structured questions to user      | @xynogen/pix-ask                | Agent asks in chat; no structured multi-choice tool                      | ⚠️ partial                |
| Todo tracking                     | @xaccefy/pi-xtodo               | Built-in todo list in agent mode                                         | ✅ native                 |
| Persistent memory                 | pi-hermes-memory                | `copilot-instructions.md`, `*.instructions.md`, `AGENTS.md`, `CLAUDE.md` | ✅ native (static)        |
| Session search                    | pi-hermes-memory                | Chat sessions history; no semantic index                                 | ⚠️ gap                    |
| Secret scanning                   | pi-hermes-memory                | Hooks (Preview) `PreToolUse`-style guard                                 | ⚠️ hook (Preview)         |
| Human-reviewed habit learning     | pi-experiences                  | Manually edit instructions; no auto-learn loop                           | ⚠️ gap                    |
| Checkpoint / rewind               | pi-chrono                       | **Native checkpoints** (auto snapshots, roll back)                       | ✅ native                 |
| Stop-loss on long/expensive tasks | pi-stop                         | Manual interrupt; hooks (Preview) `Stop`-style; no cost ceiling          | ⚠️ partial                |
| Read-only plan mode               | @narumitw/pi-plan-mode          | "Plan" custom agent (read-only tools) + planning docs                    | ✅ native pattern         |
| Persistent goal tracking          | @narumitw/pi-goal               | Todo list + prompt file; no dedicated goal state                         | ⚠️ pattern                |
| Diff review with annotations      | pi-slopchop                     | Inline diff review (Keep/Undo per edit)                                  | ✅ native                 |
| LSP / type-check feedback         | pi-lens                         | **The IDE itself** — live diagnostics feed the agent                     | ✅ native (best-in-class) |
| Fuzzy file / @-mention            | @ff-labs/pi-fff                 | `#file`, `#codebase`, `#`-mentions                                       | ✅ native                 |
| Prompt caching                    | pi-opencode-go-cache + provider | **Managed by GitHub backend** — not user-tunable                         | ⛔ no control             |
| Token usage monitoring            | pi-token-burden                 | Usage view in UI; no per-package breakdown                               | ⚠️ partial                |
| Deferred / on-demand tool loading | tool-manager (extensions/)      | **Native `tool_search` + deferred tools** + Configure Tools toggle       | ✅ native                 |
| Loop / hallucination guard        | little-coder (vendored)         | Hooks (Preview) `Stop`-style; backend also guards                        | ⚠️ hook (Preview)         |
| Side questions                    | pi-btw                          | Quick Chat / Inline Chat (⌘I) — separate, discardable                    | ✅ native pattern         |
| Statusline / TUI polish           | pi-zentui                       | The VS Code UI (native)                                                  | ✅ native                 |
| Metric-driven experiment loops    | pi-autoresearch                 | Prompt file / custom agent + git; no framework                           | ⚠️ prompt-file            |
| Update notifier / changelog       | pi-package-updater              | Extension + MCP marketplace auto-updates                                 | ✅ native                 |
| Browser automation                | pi-agent-browser-native         | Playwright MCP + integrated browser (element → context)                  | ✅ native + MCP           |
| Screenshot vision                 | atlas-vision-mcp                | Native vision (attach images) + integrated browser                       | ✅ native                 |
| Figma                             | @pi-stef/figma                  | Figma Dev Mode MCP / Figma VS Code extension                             | ⚠️ MCP/ext                |

**Bottom line:** ~13 native (the IDE gives LSP/UI/vision/deferred-tools for free), ~7 via Hooks-Preview or MCP, and **caching is the one real hard limit**.

---

## What you actually install / configure

Everything is files in your repo (shareable via git) plus MCP servers. There is no `install.sh` equivalent — commit these:

```
.github/
├── copilot-instructions.md      # always-on memory (≈ CLAUDE.md / hermes)
├── instructions/*.instructions.md  # applyTo-scoped rules
├── agents/
│   ├── plan.agent.md            # read-only planner (pi-plan-mode)
│   └── auditor.agent.md         # read-only reviewer (pi-crust auditor)
└── prompts/*.prompt.md          # slash commands (≈ pi skills/commands)
.vscode/
└── mcp.json                     # playwright, figma, web-search
.claude/agents/*.md              # optional: reuse Claude-format agents
```

### 1. Instructions — pick your layering (multiple solutions)

| Option                                 | Pros                                              | Cons                                                                 |
| -------------------------------------- | ------------------------------------------------- | -------------------------------------------------------------------- |
| **`copilot-instructions.md`**          | Always applied; one file; `/init` generates it    | Global only — no path scoping; costs tokens every request            |
| **`*.instructions.md` with `applyTo`** | Scoped to languages/folders; keeps prompts lean   | More files to manage                                                 |
| **`AGENTS.md` / `CLAUDE.md`**          | Portable across tools (pi-crust shim reuses them) | Same content risks duplication if you also keep copilot-instructions |

Recommended: a lean `copilot-instructions.md` for universal rules + `*.instructions.md` for per-area conventions (mirrors pi-crust's hermes MEMORY.md split).

### 2. Custom agents (`.agent.md`) — replace pi-subagents / plan-mode / goal / auditor

- **Plan agent:** `tools: [search, web]`, read-only → `@narumitw/pi-plan-mode`.
- **Auditor agent:** read-only reviewer → pi-crust's `auditor`.
- **Handoffs:** chain Plan → Implement → Review with pre-filled prompts (pi-crust's workflow, native). Goal tracking (`@narumitw/pi-goal`) approximates as a todo list carried across handoffs.
- Route models per agent via the `model` frontmatter (array = priority fallback) — this is your intelligence/cost routing.

### 3. Reliability — Hooks (Preview)

Enable `chat.useCustomAgentHooks`. Hooks scoped in `.agent.md` or global config replace:

| Need                    | Hook                              | pi analogue                                                       |
| ----------------------- | --------------------------------- | ----------------------------------------------------------------- |
| Lint/format after edits | post-edit hook → run tsc/eslint   | pi-lens (belt-and-suspenders; IDE already gives live diagnostics) |
| Block secret access     | pre-tool hook denying `.env`/keys | pi-hermes secret scan                                             |
| Block risky commands    | pre-tool hook on Bash patterns    | pi-sandbox approvals                                              |
| Loop guard / abort      | stop-style hook                   | little-coder quality-monitor / pi-stop                            |

> Hooks are Preview — treat as the moving piece. Where they're not ready, lean on native permission prompts + checkpoints.

### 4. MCP servers (`.vscode/mcp.json`)

- **Web search:** Exa / Brave / Tavily MCP (see table below) → `pi-web-access`.
- **Browser:** Playwright MCP → `pi-agent-browser-native`; the integrated browser lets you click an element to add HTML/CSS/screenshot context.
- **Figma:** Dev Mode MCP → `@pi-stef/figma`.
- Enable `sandboxEnabled: true` on local stdio servers (macOS/Linux) → `pi-sandbox` for tool execution. Sandboxed servers auto-approve since they're contained.

#### Web search MCP — multiple solutions

| Option                       | Pros                                     | Cons                                  |
| ---------------------------- | ---------------------------------------- | ------------------------------------- |
| **`#fetch` (built in) only** | No setup; good for known URLs            | No search                             |
| **Exa MCP**                  | High-quality semantic search + citations | API key; adds tool schemas to context |
| **Brave / Tavily MCP**       | Cheap/free tiers, broad web              | Key mgmt; schema cost                 |

Recommended: `#fetch` for URLs you already have + one search MCP, and use **Configure Tools** to toggle unused MCP tools off (efficiency — Copilot's native answer to pi-crust's deferred tool loading).

---

## Driving-goal notes

- **Intelligence** — Per-agent `model` frontmatter (array for fallback). Model choice is otherwise gated by your Copilot plan; you can't wire arbitrary providers/local models the way pi's `omlx.ts` does.
- **Reliability** — Native checkpoints (pi-chrono) + inline diff review (pi-slopchop) + permission prompts (pi-sandbox) cover the core. Hooks (Preview) add deterministic guards (loop guard, lint, secret-scan, abort). The **IDE's live LSP diagnostics** are a stronger, zero-config pi-lens than anything in the pi ecosystem.
- **Caching** — ⛔ The real gap. Prompt caching is fully managed by GitHub's backend and **not user-configurable**. There is no `PI_CACHE_RETENTION=long` / `cache_control` knob (the entire reason `pi-opencode-go-cache` exists in pi-crust). Optimize indirectly: keep instructions lean, toggle off unused MCP tools, use scoped `applyTo` so less context ships each request.
- **Efficiency** — Native `tool_search` + deferred tools mirror pi-crust's tool-manager exactly: heavy tool schemas stay dormant until needed. Toggle MCP tools off in **Configure Tools** (each schema costs tokens). Use `applyTo`-scoped instructions instead of one giant always-on file. Custom agents with minimal tool lists reduce the function-calling surface.

## Notable gaps vs pi-crust

- **Caching control** — none (managed backend). Biggest divergence from the pi-crust philosophy.
- **Autonomous habit learning** (pi-experiences) — no loop; edit instructions by hand, or use the habit-miner-style skill manually.
- **Semantic session search** (hermes) — chat history exists but isn't a searchable index.
- **Cost/time stop-loss** (pi-stop) — only manual interrupt; no budget ceiling.
- **Metric-driven autoresearch framework** — no equivalent; approximate with a prompt file that runs measure→change→compare and commits state to git.
- **Arbitrary model/provider routing** (omlx local models) — constrained to Copilot-supported models.
