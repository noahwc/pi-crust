// Cache Prefix Audit — observes (not acts on) the segments pi caches.
//
// pi-ai stamps cache_control on three breakpoints, in order: system prompt →
// tool definitions → conversation. An earlier segment changing invalidates
// everything after it, so a mid-session tool-array or system-prompt change is
// a silent full-prefix cache re-write. This extension hashes the first two
// segments every turn and surfaces a one-line notice on change, turning
// `cache-tool-churn` and `cache-mcp-timing` from theory into observation.
//
// Self-contained: no token data required, no output on stable sessions. Pairs
// with `cache-metrics` (which surfaces the actual re-write cost) — ship this
// first since it has no dependencies. See FUTURE.md §Phase 1.

// Structurally typed — no hard dependency on the (unresolvable-from-repo) pi
// type package, matching tool-manager.ts / loop-guard.ts in this repo.
type ExtensionAPI = {
	on(event: "session_start", handler: () => void): void;
	on(
		event: "turn_end",
		handler: (event: unknown, ctx: EventCtx) => void | Promise<void>,
	): void;
	getActiveTools(): string[];
};

type EventCtx = {
	ui: { notify(message: string, type?: "info" | "warning" | "error"): void };
	getSystemPrompt(): string;
};

function hash(s: string): string {
	// FNV-1a → hex. Stable per input; collisions only collapse two distinct
	// prefixes into one missed notice, which is the safe direction (we'd rather
	// under-report a change than fire a false alarm).
	let h = 0x811c9dc5;
	for (let i = 0; i < s.length; i++) {
		h ^= s.charCodeAt(i);
		h = Math.imul(h, 0x01000193);
	}
	return (h >>> 0).toString(16);
}

let sysPrev: string | null = null;
let toolsPrev: string | null = null;

export default function (pi: ExtensionAPI) {
	pi.on("session_start", () => {
		sysPrev = null;
		toolsPrev = null;
	});

	pi.on("turn_end", (_event, ctx) => {
		// getSystemPrompt is present on ExtensionContext; guard so a non-ctx
		// (e.g. headless) call can't crash the turn loop.
		const sys =
			typeof ctx.getSystemPrompt === "function" ? ctx.getSystemPrompt() : "";
		const tools = pi.getActiveTools().slice().sort().join(",");

		const sysHash = hash(sys);
		const toolsHash = hash(tools);

		if (sysPrev !== null && sysHash !== sysPrev) {
			ctx.ui.notify(
				`cache-prefix-audit: system prompt changed (hash ${sysPrev} → ${sysHash}) — full cached prefix invalidated.`,
				"warning",
			);
		}
		if (toolsPrev !== null && toolsHash !== toolsPrev) {
			ctx.ui.notify(
				`cache-prefix-audit: tool array changed (${toolsPrev} → ${toolsHash}) — downstream cache invalidated (search_tools / late MCP registration?).`,
				"warning",
			);
		}

		sysPrev = sysHash;
		toolsPrev = toolsHash;
	});
}
