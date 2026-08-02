// Local Hardening Toggle — runtime companion to the off-by-default vendored
// little-coder interceptors (FUTURE.md `runtime-hardening-toggle`).
//
// The interceptors (read-guard, output-parser, quality-monitor, context-watchdog)
// are FROZEN files pi auto-loads at boot — an extension can't retroactively
// unload them mid-session. So this toggle can't *disable* loaded interceptors.
// What it CAN do, and does:
//   1. Auto-detect when a *local* model is active (low contextWindow, or a
//      provider in the known-local set) and surface a status hint so the user
//      knows hardening is relevant — prompting them to enable it at install time.
//   2. Warn when a *cloud* model is active AND interceptors are loaded (the
//      "installed for local, then switched to cloud" case): the interceptors
//      inject harness-intervention messages tuned for weak models, which is
//      noise on a frontier model. The fix is reinstalling without the flag; this
//      just tells the user.
//
// Toggle at session start only (cache-safe — never moves the prefix mid-session).

/// <reference types="node" />

type ExtensionAPI = {
	on(
		event: "session_start",
		handler: (event: unknown, ctx: EventCtx) => void | Promise<void>,
	): void;
	on(
		event: "model_select",
		handler: (event: unknown, ctx: EventCtx) => void | Promise<void>,
	): void;
};

type Model = {
	provider?: string;
	id?: string;
	contextWindow?: number;
};

type EventCtx = {
	ui: {
		notify(message: string, type?: "info" | "warning" | "error"): void;
		setStatus(key: string, text: string | undefined): void;
	};
	model?: Model;
};

// Providers that are unambiguously local (oMLX, llama.cpp-served, typical local gateways).
// Conservative — a provider not in this set is treated by the contextWindow heuristic.
const LOCAL_PROVIDERS = new Set([
	"omlx",
	"llama-cpp",
	"llamacpp",
	"local",
	"ollama",
	"lm-studio",
	"lmstudio",
]);
// Cloud providers where the vendored interceptors are counterproductive noise.
const CLOUD_PROVIDERS = new Set([
	"anthropic",
	"openai",
	"google",
	"gemini",
	"bedrock",
	"mistral",
	"deepseek",
	"openrouter",
	"xai",
	"grok",
	"together",
	"fireworks",
	"groq",
	"hyperbolic",
	"pianalyst",
	"pi-analyst",
]);
// A model at or below this contextWindow is likely local (oMLX max_model_len, llama.cpp n_ctx).
// All frontier cloud models are >= 128k; 64k is a safe separator.
const LOCAL_CONTEXT_CEILING = 64_000;

function classify(m: Model | undefined): "local" | "cloud" | "unknown" {
	if (!m) return "unknown";
	const p = String(m.provider ?? "").toLowerCase();
	if (LOCAL_PROVIDERS.has(p)) return "local";
	if (CLOUD_PROVIDERS.has(p)) return "cloud";
	// Context-window heuristic for custom/local gateways not in either set.
	if (typeof m.contextWindow === "number" && m.contextWindow > 0) {
		return m.contextWindow <= LOCAL_CONTEXT_CEILING ? "local" : "cloud";
	}
	return "unknown";
}

// The interceptors live in well-known dirs. Their presence means the user ran
// install with PI_CRUST_LOCAL_HARDENING=1 (or a stale copy survived — the
// installer removes them when the flag is off, so presence ≈ enabled).
function interceptorsLoaded(): boolean {
	// We can't fs-read from a structurally-typed extension without node deps,
	// so infer from an env hint the installer writes when it fetches them.
	// PI_CRUST_LOCAL_HARDENING_ACTIVE=1 is set by the installer into the user's
	// shell profile alongside the fetch (see install.sh hardening block).
	return (
		(globalThis as { process?: { env?: Record<string, string | undefined> } })
			.process?.env?.PI_CRUST_LOCAL_HARDENING_ACTIVE === "1"
	);
}

function advise(ctx: EventCtx, kind: "local" | "cloud" | "unknown"): void {
	const loaded = interceptorsLoaded();
	if (kind === "local" && !loaded) {
		ctx.ui.setStatus(
			"pi-crust:hardening",
			"off (local model — consider PI_CRUST_LOCAL_HARDENING=1)",
		);
		return;
	}
	if (kind === "cloud" && loaded) {
		ctx.ui.setStatus(
			"pi-crust:hardening",
			"on (cloud model — interceptors are noise; reinstall without the flag)",
		);
		ctx.ui.notify(
			"local-hardening: vendored interceptors are loaded but a cloud model is active — they inject weak-model corrections that are noise here. Re-run install without PI_CRUST_LOCAL_HARDENING=1 to remove them.",
			"warning",
		);
		return;
	}
	ctx.ui.setStatus("pi-crust:hardening", undefined);
}

export default function (pi: ExtensionAPI) {
	pi.on("session_start", (_event, ctx) => advise(ctx, classify(ctx.model)));
	pi.on("model_select", (_event, ctx) => advise(ctx, classify(ctx.model)));
}
