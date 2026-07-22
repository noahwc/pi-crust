// Tool Manager: implements deferred tool loading for pi-crust.
// Automatically loads only a core set of tools on startup and registers a 
// search_tools capability to load heavy tools (e.g., browser, vision, figma) on demand.

type ExtensionAPI = {
  registerTool(definition: Record<string, unknown>): void;
  getAllTools(): string[];
  getActiveTools(): string[];
  setActiveTools(tools: string[]): void;
  on(event: 'session_start', handler: () => void): void;
};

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
      '  search_tools("memory")     → hermes persistent memory tools',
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
      const allTools = pi.getAllTools();
      const activeTools = pi.getActiveTools();
      const query = params.query.toLowerCase();
      
      const getName = (t: any) => typeof t === 'string' ? t : t.name;
      const activeNames = new Set(activeTools.map(getName));

      const added = allTools.filter(t => {
        const name = getName(t);
        return !activeNames.has(name) && name.toLowerCase().includes(query);
      });

      if (added.length === 0) {
        // Return full list of inactive tools to help the caller pick the right query
        const inactive = allTools.filter(t => !activeNames.has(getName(t))).map(getName);
        return {
          content: [{ type: 'text', text: `No tools matched "${query}". Available dormant tools: ${inactive.join(', ')}` }],
          details: { added: [], available: inactive }
        };
      }

      pi.setActiveTools([...activeTools, ...added]);

      return {
        content: [{ type: 'text', text: `Activated ${added.length} tool(s): ${added.map(getName).join(', ')}` }],
        details: { added: added.map(getName) }
      };
    },
  });

  pi.on('session_start', () => {
    // Core tools active from the start. Intersect with getAllTools() so a
    // missing extension never silently breaks the active set — its tools
    // simply don't get added. All other extension tools (browser, figma,
    // vision, lsp diagnostics, etc.) start dormant — use search_tools.
    const desiredCore = new Set([
      // filesystem
      'bash',
      'read',
      'write',
      'edit',
      'grep',
      'find',
      'ls',
      // fff (fuzzy search)
      'ffgrep',
      'fffind',
      'fff-multi-grep',
      // web
      'web_search',
      'fetch_content',
      // subagents (core workflow)
      'Agent',
      'get_subagent_result',
      'steer_subagent',
      // memory (pi-memory)
      'memory_write',
      'memory_read',
      'memory_search',
      'memory_status',
      'scratchpad',
      // lens (lsp)
      'lsp_diagnostics',
      'lsp_navigation',
      // ask / flow
      'ask_user',
      'stop',
      // goal
      'goal_complete',
      'goal_blocked',
    ]);
    const allTools = pi.getAllTools();
    const getName = (t: any) => typeof t === 'string' ? t : t.name;
    const coreTools = allTools.filter(t => desiredCore.has(getName(t)));
    // search_tools (this extension) is always active.
    if (!coreTools.some(t => getName(t) === 'search_tools')) {
      const stTool = allTools.find(t => getName(t) === 'search_tools') || 'search_tools';
      coreTools.push(stTool);
    }
    pi.setActiveTools(coreTools);
  });
}
