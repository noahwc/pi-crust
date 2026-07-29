// Cache Metrics — surfaces prompt-cache hit rate live so caching decisions are
// falsifiable. FUTURE.md §Phase 1 gate: without hit-rate numbers nothing in the
// caching section is decidable (cache-tool-churn, cache-compaction-policy).
//
// pi-ai's Usage carries cacheRead / cacheWrite / cacheWrite1h / input / output.
// The AssistantMessage on every turn_end carries that Usage. This extension
// accumulates per-session totals and:
//   - updates a statusline cell via ctx.ui.setStatus("pi-crust:cache", …) every
//     turn (readable in the pi-zentui statusline);
//   - logs a session-end summary via ctx.ui.notify when the agent settles.
//
// Self-contained, read-only, zero always-on tool schemas. Pairs with
// cache-prefix-audit.ts (which flags *why* the prefix moved); this one shows
// the *cost*.

// Structurally typed — no hard dependency on the (unresolvable-from-repo) pi
// type package, matching tool-manager.ts / cache-prefix-audit.ts here.
type ExtensionAPI = {
	on(event: "session_start", handler: () => void): void;
	on(
		event: "turn_end",
		handler: (event: unknown, ctx: EventCtx) => void | Promise<void>,
	): void;
	on(
		event: "agent_settled",
		handler: (event: unknown, ctx: EventCtx) => void | Promise<void>,
	): void;
};

type EventCtx = {
	ui: {
		notify(message: string, type?: "info" | "warning" | "error"): void;
		setStatus(key: string, text: string | undefined): void;
	};
};

interface Usage {
	cacheRead?: number;
	cacheWrite?: number;
	cacheWrite1h?: number;
	input?: number;
	output?: number;
}

interface Totals {
	turns: number;
	cacheRead: number;
	cacheWrite: number;
	cacheWrite1h: number;
	input: number;
	output: number;
}

const fmt = (n: number): string => {
	if (n >= 1_000_000) return `${(n / 1_000_000).toFixed(1)}M`;
	if (n >= 1_000) return `${(n / 1_000).toFixed(1)}k`;
	return String(n);
};

function statusline(t: Totals): string {
	// cache-covered input share = cacheRead / (cacheRead + input + cacheWrite)
	// — the fraction of the prompt billed at read rates rather than written/rerun.
	const billable = t.cacheRead + t.input + t.cacheWrite;
	const hitPct = billable > 0 ? Math.round((100 * t.cacheRead) / billable) : 0;
	return `cache ${hitPct}% (R ${fmt(t.cacheRead)} · W ${fmt(t.cacheWrite)})`;
}

function summary(t: Totals): string {
	const billable = t.cacheRead + t.input + t.cacheWrite;
	const hitPct =
		billable > 0 ? ((100 * t.cacheRead) / billable).toFixed(1) : "0.0";
	return (
		`cache session summary — ${t.turns} turns · ` +
		`hit ${hitPct}% · read ${fmt(t.cacheRead)} · write ${fmt(t.cacheWrite)} ` +
		`(1h ${fmt(t.cacheWrite1h)}) · base in ${fmt(t.input)} · out ${fmt(t.output)}`
	);
}

function readUsage(message: unknown): Usage | undefined {
	const m = message as { usage?: Usage } | undefined;
	return m?.usage;
}

export default function (pi: ExtensionAPI) {
	let totals: Totals = {
		turns: 0,
		cacheRead: 0,
		cacheWrite: 0,
		cacheWrite1h: 0,
		input: 0,
		output: 0,
	};

	pi.on("session_start", () => {
		totals = {
			turns: 0,
			cacheRead: 0,
			cacheWrite: 0,
			cacheWrite1h: 0,
			input: 0,
			output: 0,
		};
	});

	pi.on("turn_end", (event, ctx) => {
		const message = (event as { message?: unknown }).message;
		const u = readUsage(message);
		if (!u) return;
		totals.turns += 1;
		totals.cacheRead += u.cacheRead ?? 0;
		totals.cacheWrite += u.cacheWrite ?? 0;
		totals.cacheWrite1h += u.cacheWrite1h ?? 0;
		totals.input += u.input ?? 0;
		totals.output += u.output ?? 0;
		// Live statusline cell. pi-zentui renders ctx.ui.setStatus() entries.
		ctx.ui.setStatus("pi-crust:cache", statusline(totals));
	});

	pi.on("agent_settled", (_event, ctx) => {
		// Only notify when there was actually a turn — avoids a "0 turns" line
		// on a session that errored out before the first response.
		if (totals.turns === 0) return;
		ctx.ui.setStatus("pi-crust:cache", undefined);
		ctx.ui.notify(summary(totals), "info");
	});
}
