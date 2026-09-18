// Tool Manager: deferred tool loading for pi-crust, following pi's native
// "Dynamic Tool Loading" pattern (see docs/extensions.md — register many
// tools, keep a small active set, load the rest on demand via a search_tools
// loader). pi applies purely additive `setActiveTools()` changes after the
// loader's tool result, so the newly added definitions reach the model on the
// next request (native deferred loading on capable models, plain list
// otherwise).
//
// Semantics:
//   - The DORMANT_SEARCHABLE set below is REGISTERED but parked: it never
//     appears in the request prefix unless search_tools (or an explicit
//     activation) loads it. This keeps the per-request prefix small — the
//     dominant efficiency lever for both cost (input + cache-read billing)
//     and latency (prefill) — while preserving on-demand capability.
//   - The current active set is PRESERVED, never replaced: user tool
//     restrictions (--tools), built-ins, and other extensions' tools keep
//     whatever state the session started with. Only DORMANT_SEARCHABLE tools
//     are parked, and search_tools (the loader) is guaranteed active.
//   - opt-outs: PI_CRUST_TOOL_MANAGER=0 disables this extension's activeset
//     curation entirely (registration of search_tools still happens; pi
//     auto-activates registered tools by default).

type ToolLike = string | { name: string };

type ExtensionAPI = {
  registerTool(definition: Record<string, unknown>): void;
  getAllTools(): ToolLike[];
  getActiveTools(): string[];
  setActiveTools(tools: string[]): void;
  on(event: "session_start" | "session_shutdown", handler: () => void): void;
};

/** Extract the string name from whatever getAllTools() returns. */
const toolName = (t: ToolLike): string => (typeof t === "string" ? t : t.name);

/**
 * Debt: tools kept ACTIVE in the default request prefix. Everything else is
 * parked as DORMANT_SEARCHABLE and loaded on demand via search_tools.
 * Rationale: ~500 tokens of schema per tool ≈ proportional to prefix size,
 * which bills input + cache-read on every turn AND slows prefills. Keep only
 * universal workhorses here; domain/niche capability (design, experiences,
 * structural search, plan-mode, browser/MCP, memory housekeeping) rides
 * dormant until needed.
 */
const CORE_ACTIVE = new Set([
  // filesystem workhorses
  "bash",
  "edit",
  "write",
  "read",
  "ls",
  "find",
  "grep",
  "fffind",
  "ffgrep",
  // the human channel + our loader
  "ask_user",
  "search_tools",
]);

/**
 * Heavy / domain-specific tools kept registered-but-dormant. Kept OUT of the
 * request prefix; loaded via search_tools on demand. Curated from the default
 * pi install's tool inventory: large-schema suites (figma), niche workflows
 * (experiences, experiments bookkeeping), structural scanners, and heavy
 * integrations (browser/MCP automation, Windows-only shells).
 */
const DORMANT_SEARCHABLE = new Set([
  // figma design-inspection suite (large schemas)
  "figma_auth_status",
  "figma_context",
  "figma_extract_assets",
  "figma_extract_text",
  "figma_find_nodes_by_name",
  "figma_find_nodes_by_text",
  "figma_get_comments",
  "figma_get_component_sets",
  "figma_get_components",
  "figma_get_design_context",
  "figma_get_file_raw",
  "figma_get_image_fills",
  "figma_get_implementation_context",
  "figma_get_node_summary",
  "figma_get_nodes_raw",
  "figma_get_styles",
  "figma_get_variables",
  "figma_parse_url",
  "figma_render_nodes",
  "figma_search_components",
  // agent-experience suite (habits / reviews)
  "agent_experience_apply_experience_review",
  "agent_experience_apply_review",
  "agent_experience_confirm_habit",
  "agent_experience_draft_habit",
  "agent_experience_list_experiences",
  "agent_experience_list_review",
  // ast-grep structural search (lens)
  "ast_grep_dump",
  "ast_grep_outline",
  "ast_grep_replace",
  "ast_grep_search",
  // plan-mode
  "plan_mode_complete",
  "plan_mode_question",
  // experiment / project bookkeeping
  "init_experiment",
  "log_experiment",
  "run_experiment",
  "module_report",
  "project_report",
  "source_check",
  // heavy integrations
  "agent_browser",
  "powershell",
  // lens extras (lsp diagnostics/navigation are parked here too — loaded via
  // search_tools when a type-check/symbol task needs them)
  "lens_diagnostic_mark",
  "lens_diagnostics",
  "pi_lens_activate_tools",
  "lsp_diagnostics",
  "lsp_navigation",
  // supi-context's context_report tool (TUI footer still updates regardless;
  // the agent tool loads on demand so it costs no base prefix)
  "context_report",
  "read_enclosing",
  "read_symbol",
  "symbol_search",
  // workflow / question / goal tools (available on demand)
  "ask_user_question",
  "todo",
  "goal_complete",
  "goal_blocked",
  "goal_wait",
  "web_research",
  "subagent_supervisor",
  "subagent",
  "subagent_wait",
  // web + search beyond the core fff pair (fetch/search engines stay active
  // only via search_tools)
  "fetch_content",
  "web_search",
  "get_search_content",
  // memory tools + scratchpad — parked; pi-memory's startup injection is
  // unaffected (it reads memory files directly), and memory ops load on demand
  "memory_write",
  "memory_read",
  "memory_search",
  "memory_forget",
  "memory_status",
  "memory_restore",
  "scratchpad",
]);

export default function (pi: ExtensionAPI) {
  // Register ourselves first so the loader can never be dormant.
  pi.registerTool({
    name: "search_tools",
    label: "Search Tools",
    description: [
      "Activate additional tools that are currently dormant. Use this when you need a capability not in your active tool set.",
      "Examples:",
      '  search_tools("figma")           → Figma design inspection tools',
      '  search_tools("lsp")             → LSP diagnostics, symbol navigation, ast-grep structural search',
      '  search_tools("experiences")     → habit / expert-review tools',
      '  search_tools("plan")            → plan-mode read-only tools',
      '  search_tools("ask")             → ask_user_question, todo, goal tools',
      '  search_tools("browser")         → browser automation / MCP scripting',
    ].join("\n"),
    promptSnippet:
      "When a task needs a capability not in your active tool set (figma, lsp/ast-grep, experiences, plan-mode, ask/todo/goal, browser/MCP), call search_tools first.",
    parameters: {
      type: "object",
      properties: {
        query: {
          type: "string",
          description:
            "Keyword for the capability you need (e.g. 'figma', 'lsp', 'experiences', 'plan', 'browser')",
        },
      },
      required: ["query"],
    },
    async execute(_id: string, params: { query: string }) {
      try {
        const allNames = pi.getAllTools().map(toolName);
        const activeNames = new Set(pi.getActiveTools());
        const query = params.query.toLowerCase();

        const matches = allNames.filter(
          (name) =>
            !activeNames.has(name) && name.toLowerCase().includes(query),
        );

        if (matches.length === 0) {
          const inactive = allNames.filter((name) => !activeNames.has(name));
          return {
            content: [
              {
                type: "text",
                text: `No tools matched "${query}". Available dormant tools: ${inactive.join(", ")}`,
              },
            ],
            details: { added: [], available: inactive },
          };
        }

        // Purely additive activation — pi records `added` on this tool result
        // and exposes the definitions on the following request (native
        // deferred loading when the model supports it, plain list otherwise).
        pi.setActiveTools([...activeNames, ...matches]);

        return {
          content: [
            {
              type: "text",
              text: `Loaded tool(s): ${matches.join(", ")}. They are now available to call.`,
            },
          ],
          details: { added: matches },
        };
      } catch (err) {
        const msg = err instanceof Error ? err.message : String(err);
        return {
          content: [{ type: "text", text: `search_tools error: ${msg}` }],
          details: { added: [], error: msg },
        };
      }
    },
  });

  pi.on("session_start", () => {
    // Full bypass for headless/batch debugging.
    if (process.env.PI_CRUST_TOOL_MANAGER === "0") return;

    // Park everything outside the curated core and guarantee the loader is
    // active. Build from the REGISTERED inventory (getAllTools), not just the
    // currently-active subset: some built-ins (ls/find/grep) register after
    // this handler runs, and passing their names to setActiveTools works — pi
    // activates them once their extension loads.
    const allNames = pi.getAllTools().map(toolName);
    const activeNames = pi.getActiveTools();
    const userRestricted = allNames.length > activeNames.length;
    // Tools owned by OTHER extensions (not ours to park or force): preserve
    // whatever is active that we didn't park.
    const preserved = activeNames.filter(
      (name) => !DORMANT_SEARCHABLE.has(name),
    );
    const curated = userRestricted
      ? preserved // honor the restriction: keep their choice, just park dormant
      : [...new Set([...preserved, ...CORE_ACTIVE])]; // default: lean workhorses + others
    pi.setActiveTools([...curated, "search_tools"]);
  });
}
