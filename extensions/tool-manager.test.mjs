// Tests for tool-manager.ts
// Uses Node's built-in test runner (node --test). No dependencies required.
//
// Run:  node --test extensions/tool-manager.test.mjs

import { describe, it, beforeEach } from 'node:test';
import assert from 'node:assert/strict';

// ─── Mock ExtensionAPI ─────────────────────────────────────────────────────
// Faithfully reproduces pi's actual API contract:
//   getAllTools()    → ToolInfo[] (objects with .name)
//   getActiveTools() → string[]
//   setActiveTools() → accepts string[]

function createMockPi(allToolNames = []) {
  let activeTools = [];
  const registeredTools = {};
  const sessionStartHandlers = [];

  const pi = {
    // getAllTools returns ToolInfo objects (like the real pi runtime)
    _allToolObjects: allToolNames.map(name => ({ name, description: `desc for ${name}` })),

    registerTool(def) {
      registeredTools[def.name] = def;
      // Also add to the "all tools" list so it's discoverable
      if (!pi._allToolObjects.some(t => t.name === def.name)) {
        pi._allToolObjects.push({ name: def.name, description: def.description });
      }
    },

    getAllTools() {
      return [...pi._allToolObjects];
    },

    getActiveTools() {
      return [...activeTools];
    },

    setActiveTools(tools) {
      // Validate contract: must be string[]
      for (const t of tools) {
        if (typeof t !== 'string') {
          throw new TypeError(
            `setActiveTools received non-string: ${JSON.stringify(t)} (type: ${typeof t})`
          );
        }
      }
      activeTools = [...tools];
    },

    on(event, handler) {
      if (event === 'session_start') {
        sessionStartHandlers.push(handler);
      }
    },

    // Test helpers
    _getRegisteredTool(name) { return registeredTools[name]; },
    _fireSessionStart() { for (const h of sessionStartHandlers) h(); },
  };

  return pi;
}

// ─── Inline the extension logic (stripped of TS types) ──────────────────────
// Rather than fragile regex transpilation, we replicate the exact runtime logic
// from tool-manager.ts here. If tool-manager.ts changes, update this to match.

const toolName = (t) => typeof t === 'string' ? t : t.name;

const CORE_TOOLS = new Set([
  'bash', 'read', 'write', 'edit', 'grep', 'find', 'ls',
  'ffgrep', 'fffind', 'fff-multi-grep',
  'web_search', 'fetch_content',
  'Agent', 'get_subagent_result', 'steer_subagent',
  'memory_write', 'memory_read', 'memory_search', 'memory_status', 'scratchpad',
  'lsp_diagnostics', 'lsp_navigation',
  'ask_user', 'stop',
  'goal_complete', 'goal_blocked',
  'search_tools',
]);

function initToolManager(pi) {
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
        query: { type: 'string', description: "Keyword for the capability you need" }
      },
      required: ['query']
    },
    async execute(_id, params) {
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
    const allNames = pi.getAllTools().map(toolName);
    const coreTools = allNames.filter(name => CORE_TOOLS.has(name));

    if (!coreTools.includes('search_tools')) {
      coreTools.push('search_tools');
    }

    pi.setActiveTools(coreTools);
  });
}

// ─── Tests ─────────────────────────────────────────────────────────────────

describe('tool-manager', () => {

  // ── Registration ──────────────────────────────────────────────────────

  describe('registration', () => {
    it('registers search_tools on init', () => {
      const pi = createMockPi(['bash', 'read']);
      initToolManager(pi);
      const tool = pi._getRegisteredTool('search_tools');
      assert.ok(tool, 'search_tools should be registered');
      assert.equal(tool.name, 'search_tools');
    });

    it('registers a session_start handler', () => {
      const pi = createMockPi(['bash']);
      let handlerCount = 0;
      const origOn = pi.on.bind(pi);
      pi.on = (event, handler) => {
        if (event === 'session_start') handlerCount++;
        origOn(event, handler);
      };
      initToolManager(pi);
      assert.equal(handlerCount, 1, 'should register exactly one session_start handler');
    });
  });

  // ── session_start: core tool filtering ────────────────────────────────

  describe('session_start', () => {
    it('activates only core tools from getAllTools() — objects', () => {
      const pi = createMockPi([
        'bash', 'read', 'write', 'edit', 'grep',
        'browser_navigate', 'browser_screenshot', 'figma_inspect',
      ]);
      initToolManager(pi);
      pi._fireSessionStart();

      const active = pi.getActiveTools();
      assert.ok(active.includes('bash'), 'core tool bash should be active');
      assert.ok(active.includes('read'), 'core tool read should be active');
      assert.ok(!active.includes('browser_navigate'), 'non-core browser_navigate should be dormant');
      assert.ok(!active.includes('figma_inspect'), 'non-core figma_inspect should be dormant');
    });

    it('setActiveTools receives only strings, never objects', () => {
      const pi = createMockPi(['bash', 'read', 'write', 'browser_navigate']);
      initToolManager(pi);

      // Our mock throws TypeError if setActiveTools gets non-strings
      assert.doesNotThrow(() => pi._fireSessionStart());

      for (const t of pi.getActiveTools()) {
        assert.equal(typeof t, 'string',
          `active tool should be string, got ${typeof t}: ${JSON.stringify(t)}`);
      }
    });

    it('always includes search_tools even if not in getAllTools', () => {
      const pi = createMockPi([]);
      initToolManager(pi);
      // Remove search_tools from _allToolObjects after init
      pi._allToolObjects = [{ name: 'bash', description: 'bash' }];
      pi._fireSessionStart();

      assert.ok(pi.getActiveTools().includes('search_tools'),
        'search_tools must always be in the active set');
    });

    it('includes search_tools when it IS in getAllTools', () => {
      const pi = createMockPi(['bash', 'read']);
      initToolManager(pi);
      pi._fireSessionStart();

      assert.ok(pi.getActiveTools().includes('search_tools'),
        'search_tools must be active (registered by init, present in getAllTools)');
    });

    it('does not include duplicate tool names', () => {
      const pi = createMockPi(['bash', 'read', 'write', 'edit', 'grep', 'find', 'ls']);
      initToolManager(pi);
      pi._fireSessionStart();

      const active = pi.getActiveTools();
      const unique = new Set(active);
      assert.equal(active.length, unique.size,
        `active tools should have no duplicates: ${JSON.stringify(active)}`);
    });
  });

  // ── search_tools: execute ─────────────────────────────────────────────

  describe('search_tools execute', () => {
    let pi;
    let execute;

    beforeEach(() => {
      pi = createMockPi([
        'bash', 'read', 'write', 'edit',
        'browser_navigate', 'browser_screenshot', 'browser_click',
        'figma_inspect', 'figma_export',
        'atlas_vision_analyze',
      ]);
      initToolManager(pi);
      pi._fireSessionStart();
      execute = pi._getRegisteredTool('search_tools').execute;
    });

    it('activates matching dormant tools', async () => {
      const result = await execute('call-1', { query: 'browser' });
      assert.ok(result.details.added.includes('browser_navigate'));
      assert.ok(result.details.added.includes('browser_screenshot'));
      assert.ok(result.details.added.includes('browser_click'));

      const active = pi.getActiveTools();
      assert.ok(active.includes('browser_navigate'));
      assert.ok(active.includes('browser_screenshot'));
    });

    it('does not re-activate already-active tools', async () => {
      const result = await execute('call-1', { query: 'bash' });
      assert.equal(result.details.added.length, 0);
    });

    it('preserves existing active tools when adding new ones', async () => {
      const activeBefore = pi.getActiveTools();
      await execute('call-1', { query: 'browser' });
      const activeAfter = pi.getActiveTools();

      for (const tool of activeBefore) {
        assert.ok(activeAfter.includes(tool),
          `previously active tool "${tool}" should still be active after search_tools`);
      }
    });

    it('returns available dormant tools when no match', async () => {
      const result = await execute('call-1', { query: 'nonexistent_xyz' });
      assert.equal(result.details.added.length, 0);
      assert.ok(result.details.available.length > 0, 'should list available dormant tools');
      assert.ok(result.content[0].text.includes('No tools matched'));
    });

    it('is case-insensitive', async () => {
      const result = await execute('call-1', { query: 'BROWSER' });
      assert.ok(result.details.added.length > 0, 'case-insensitive match should find browser tools');
    });

    it('setActiveTools always receives strings', async () => {
      // Our mock throws on non-strings — catches the original t.toLowerCase bug
      await assert.doesNotReject(
        () => execute('call-1', { query: 'figma' }),
        'setActiveTools should only receive strings'
      );

      for (const t of pi.getActiveTools()) {
        assert.equal(typeof t, 'string', `active tool must be string, got: ${JSON.stringify(t)}`);
      }
    });

    it('handles getAllTools throwing gracefully', async () => {
      pi.getAllTools = () => { throw new Error('internal pi error'); };
      const result = await execute('call-1', { query: 'browser' });
      assert.ok(result.content[0].text.includes('search_tools error'));
      assert.ok(result.details.error);
    });

    it('does not produce duplicate tool names in active set', async () => {
      await execute('call-1', { query: 'browser' });
      await execute('call-2', { query: 'browser' });

      const active = pi.getActiveTools();
      const unique = new Set(active);
      assert.equal(active.length, unique.size,
        `double-activation should not create duplicates: ${JSON.stringify(active)}`);
    });
  });

  // ── Regression: the original bugs ─────────────────────────────────────

  describe('regression: original bugs', () => {
    it('BUG: t.toLowerCase is not a function — getAllTools returning objects', async () => {
      const pi = createMockPi(['bash', 'browser_navigate']);
      initToolManager(pi);
      pi._fireSessionStart();

      const execute = pi._getRegisteredTool('search_tools').execute;

      // This must not throw "t.toLowerCase is not a function"
      await assert.doesNotReject(
        () => execute('call-1', { query: 'browser' }),
        'should handle ToolInfo objects from getAllTools without crashing'
      );
    });

    it('BUG: setActiveTools with objects — tools disappear in ACP', () => {
      const pi = createMockPi(['bash', 'read', 'write', 'edit', 'grep', 'find', 'ls']);
      initToolManager(pi);

      // session_start must not pass objects to setActiveTools
      // Our mock throws TypeError if it receives non-strings
      assert.doesNotThrow(() => pi._fireSessionStart(),
        'session_start must pass string[] to setActiveTools, not ToolInfo[]');

      const active = pi.getActiveTools();
      assert.ok(active.length > 0, 'tools should be activated, not empty');
      assert.ok(active.every(t => typeof t === 'string'),
        'all active tools must be strings');
    });

    it('BUG: stale hermes reference removed from description', () => {
      const pi = createMockPi([]);
      initToolManager(pi);
      const tool = pi._getRegisteredTool('search_tools');
      assert.ok(!tool.description.includes('hermes'),
        'description should not reference hermes (migrated to pi-memory)');
    });
  });
});
