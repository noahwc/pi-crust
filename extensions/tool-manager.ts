// Tool Manager: implements deferred tool loading for pi-crust.
// Automatically loads only a core set of tools on startup and registers a 
// search_tools capability to load heavy tools (e.g., browser, vision, figma) on demand.

type ToolLike = string | { name: string };

type ExtensionAPI = {
  registerTool(definition: Record<string, unknown>): void;
  getAllTools(): ToolLike[];
  getActiveTools(): string[];
  setActiveTools(tools: string[]): void;
  on(event: 'session_start', handler: () => void): void;
};

/** Extract the string name from whatever getAllTools() returns. */
const toolName = (t: ToolLike): string => typeof t === 'string' ? t : t.name;

const CORE_TOOLS = new Set([
  // filesystem
  'bash', 'read', 'write', 'edit', 'grep', 'find', 'ls',
  // fff (fuzzy search)
  'ffgrep', 'fffind', 'fff-multi-grep',
  // web
  'web_search', 'fetch_content',
  // subagents (core workflow)
  'Agent', 'get_subagent_result', 'steer_subagent',
  // memory (pi-memory)
  'memory_write', 'memory_read', 'memory_search', 'memory_status', 'scratchpad',
  // lens (lsp)
  'lsp_diagnostics', 'lsp_navigation',
  // ask / flow
  'ask_user', 'stop',
  // goal
  'goal_complete', 'goal_blocked',
  // always include ourselves
  'search_tools',
]);

export default function (pi: ExtensionAPI) {
  pi.registerTool({
    name: 'search_tools',
    label: 'Search Tools',
    description: [
      'Activate additional tools that are currently dormant. Use this when you need a capability not in your active tool set.',
      'Examples:',
      '  search_tools("browser")    → web browsing / screenshot tools',
      '  search_tools("figma")      → Figma design inspection tools',
      '  search_tools("vision")     → image/screenshot analysis',
      '  search_tools("lsp")        → LSP diagnostics and type-check',
      '  search_tools("memory")     → persistent memory tools',
      '  search_tools("plan")       → plan-mode read-only tools',
    ].join('\n'),
    promptSnippet: 'When you need a tool not currently active (browser, figma, vision, lsp, memory, plan), call search_tools first.',
    parameters: {
      type: 'object',
      properties: {
        query: { type: 'string', description: "Keyword for the capability you need (e.g. 'browser', 'figma', 'lsp', 'vision', 'memory')" }
      },
      required: ['query']
    },
    async execute(_id: string, params: { query: string }) {
      try {
        const allNames = pi.getAllTools().map(toolName);
        const activeNames = new Set(pi.getActiveTools());
        const query = params.query.toLowerCase();

        const matches = allNames.filter(name =>
          !activeNames.has(name) && name.toLowerCase().includes(query)
        );

        if (matches.length === 0) {
          const inactive = allNames.filter(name => !activeNames.has(name));
          return {
            content: [{ type: 'text', text: `No tools matched "${query}". Available dormant tools: ${inactive.join(', ')}` }],
            details: { added: [], available: inactive }
          };
        }

        // Preserve existing active tools and append matches
        pi.setActiveTools([...activeNames, ...matches]);

        return {
          content: [{ type: 'text', text: `Activated ${matches.length} tool(s): ${matches.join(', ')}` }],
          details: { added: matches }
        };
      } catch (err) {
        const msg = err instanceof Error ? err.message : String(err);
        return {
          content: [{ type: 'text', text: `search_tools error: ${msg}` }],
          details: { added: [], error: msg }
        };
      }
    },
  });

  pi.on('session_start', () => {
    // Opt-out for headless/task runs: deferred-loading + search_tools are
    // interactive conveniences; in batch mode they re-widen an explicit tool
    // allowlist (--tools) once other machinery has applied it, bloating the
    // request prefix. Set PI_CRUST_TOOL_MANAGER=0 to skip the CORE set
    // entirely (the --tools allowlist then rules deterministically).
    if (process.env.PI_CRUST_TOOL_MANAGER === '0') return;
    // Only narrow to the core set when the session actually starts with every
    // registered tool active (the default). If the active set is already a
    // strict restriction (e.g. the CLI `--tools` allowlist applied a custom
    // subset, or another extension trimmed it), respect that restriction and
    // do NOT clobber it — silently widening the surface back to CORE_TOOLS
    // re-bloats the request prefix (tokens + prefill latency) and defeats the
    // user's explicit intent.
    const allNames = pi.getAllTools().map(toolName);
    const activeNames = pi.getActiveTools();
    const userRestricted = allNames.length > activeNames.length;
    if (userRestricted) return;
    // Pass the full core set directly to setActiveTools rather than
    // intersecting with getAllTools(). Extension load order is not
    // guaranteed — if tool-manager's session_start fires before another
    // extension has registered its tools, the intersection silently drops
    // them (e.g. web_search from pi-web-access). pi ignores names that
    // aren't registered yet; they activate once their extension loads.
    // This matches pi-plan-mode's pattern (it passes raw name arrays).
    pi.setActiveTools([...CORE_TOOLS]);
  });
}
