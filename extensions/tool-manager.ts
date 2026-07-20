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
    description: 'Search and activate additional tools if the current ones cannot solve the task.',
    promptSnippet: 'If you need a tool that isn\'t currently available (like browser, figma, vision), use search_tools.',
    parameters: {
      type: 'object',
      properties: {
        query: { type: 'string', description: "Keywords describing the capability you need (e.g., 'browser', 'figma', 'vision')" }
      },
      required: ['query']
    },
    async execute(_id: string, params: { query: string }) {
      const allTools = pi.getAllTools();
      const activeTools = pi.getActiveTools();
      const query = params.query.toLowerCase();
      
      const added = allTools.filter(t => 
        !activeTools.includes(t) && t.toLowerCase().includes(query)
      );

      if (added.length === 0) {
        return {
          content: [{ type: 'text', text: 'No additional tools found matching the query.' }],
          details: { added: [] }
        };
      }

      pi.setActiveTools([...activeTools, ...added]);

      return {
        content: [{ type: 'text', text: `Success. Activated ${added.length} tool(s): ${added.join(', ')}` }],
        details: { added }
      };
    },
  });

  pi.on('session_start', () => {
    // These are typical base capabilities a coding agent relies on out of the box
    const coreTools = [
      'bash',
      'read',
      'write',
      'edit',
      'grep',
      'find',
      'ls',
      'ask_user',
      'web_search',
      'fetch_content',
      'subagent',
      'search_tools' // <-- Our loader
    ];
    
    // Everything else stays dormant until 'search_tools' is invoked.
    pi.setActiveTools(coreTools);
  });
}
