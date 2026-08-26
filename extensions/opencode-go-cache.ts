// opencode-go-cache — Pi extension for OpenCode Go prompt caching.
//
// pi-crust fork of pi-opencode-go-cache@0.3.1 (MIT, nnocte) with one addition:
// periodic FIXED mid-conversation breakpoints (env-tunable `everyN`) so a
// mid-session mutation no longer invalidates the conversation cache all the way
// back to the system breakpoint. Upstream stamps only 2 system + last 2
// conversation messages + last tool (≤5 breakpoints); the "last 2" are
// re-stripped and re-stamped every turn, so they MOVE and never form a stable
// cached conversation prefix — the whole conversation is re-read at full price
// every turn. This fork stamps every Nth user/assistant message (fixed
// positions, re-stamped at the same place each turn → byte-stable cached
// prefix) plus the last message, bounding re-read to the last ≤N messages.
//
// Env knobs (read once at load):
//   PI_OPENCODE_GO_CACHE_EVERY_N   default 12. 0 disables mid-conversation
//                                  breakpoints and reverts to upstream's
//                                  "last 2" scheme.
//   PI_OPENCODE_GO_CACHE_MAX_CONV_BP  default 5. Cap on conversation
//                                  breakpoints; when exceeded the OLDEST are
//                                  dropped (keeps the most-recent breakpoints
//                                  → longest cached prefix). Total breakpoints
//                                  ≤ 2 system + cap + 1 tool.
//
// Extra cache_control markers are harmless for non-GLM models: the gateway
// ignores ones it can't place and they add zero tokens (verified upstream).
// GLM/Zhipu models reject cache_control outright and are skipped via
// UNSUPPORTED_CACHE_MODEL_PATTERNS.
//
// Typed structurally on purpose: pi injects the real API at runtime (extensions
// load via jiti) and the file stays zero-dependency — no hard import of the pi
// package, so it survives pi's own type churn. Editor types come from
// @types/node (root package.json).
/// <reference types="node" />

type Model = {
	provider?: string;
	baseUrl?: string;
	api?: string;
	id?: string;
};

type EventCtx = {
	hasUI?: boolean;
	model?: Model;
	sessionManager: { getSessionId(): string };
	ui: {
		setStatus(key: string, value: string): void;
		notify(message: string, type?: "info" | "warning" | "error"): void;
	};
};

type ExtensionAPI = {
	on(
		event: "model_select",
		handler: (event: { model?: Model }, ctx: EventCtx) => void,
	): void;
	on(
		event: "before_provider_request",
		handler: (
			event: { payload?: unknown },
			ctx: EventCtx,
		) => Record<string, unknown> | undefined | void,
	): void;
	on(
		event: "session_shutdown",
		handler: (event: unknown, ctx: EventCtx) => void,
	): void;
};

const PROVIDER_ID = "opencode-go";
const MAX_PROMPT_CACHE_KEY_LEN = 64;

const rawEveryN = Number.parseInt(
	process.env.PI_OPENCODE_GO_CACHE_EVERY_N ?? "12",
	10,
);
const EVERY_N = Number.isFinite(rawEveryN) ? rawEveryN : 12;

const rawMaxConvBp = Number.parseInt(
	process.env.PI_OPENCODE_GO_CACHE_MAX_CONV_BP ?? "5",
	10,
);
const MAX_CONV_BP = Number.isFinite(rawMaxConvBp) && rawMaxConvBp > 0 ? rawMaxConvBp : 5;

// Anthropic-style cache breakpoint marker. `ttl: "1h"` is the Anthropic-native
// max and keeps the cache hot across long Pi sessions.
const CACHE_CONTROL_EPHEMERAL = Object.freeze({ type: "ephemeral", ttl: "1h" });

// Clamp the prompt cache key to the gateway's documented max length. The Pi
// session id is a uuidv7 (36 chars) so this is a no-op in practice.
function clampPromptCacheKey(key: string | undefined): string | undefined {
	if (!key) return undefined;
	if (key.length <= MAX_PROMPT_CACHE_KEY_LEN) return key;
	return Array.from(key).slice(0, MAX_PROMPT_CACHE_KEY_LEN).join("");
}

function isOpencodeGoModel(model: Model | undefined): boolean {
	if (!model) return false;
	return model.provider === PROVIDER_ID;
}

// Models for which the gateway does NOT strip Anthropic-style cache_control
// markers and the downstream API rejects them outright. Substring match
// against the model id. Add others here as they're discovered.
const UNSUPPORTED_CACHE_MODEL_PATTERNS: readonly string[] = ["glm", "zhipu"];

function isUnsupportedForCache(model: Model | undefined): boolean {
	if (!model) return false;
	const id = (model.id ?? "").toLowerCase();
	return UNSUPPORTED_CACHE_MODEL_PATTERNS.some((p) => id.includes(p));
}

// Add an Anthropic-style cache breakpoint to a message. Handles both the
// string-content form and the array form. Mutates in place; returns true iff a
// marker was placed.
function stampCacheControlOnMessage(
	message: Record<string, unknown>,
	marker: Record<string, unknown>,
): boolean {
	const content = message.content;
	if (typeof content === "string") {
		if (content.length === 0) return false;
		message.content = [{ type: "text", text: content, cache_control: marker }];
		return true;
	}
	if (Array.isArray(content) && content.length > 0) {
		// Walk backwards and stamp the last text/image/tool part. Don't double-stamp.
		for (let i = content.length - 1; i >= 0; i--) {
			const part = content[i] as Record<string, unknown>;
			if (!part || typeof part !== "object") continue;
			if (part.cache_control) return true;
			if (
				part.type === "text" ||
				part.type === "image" ||
				part.type === "image_url" ||
				part.type === "tool_use" ||
				part.type === "tool_result"
			) {
				part.cache_control = marker;
				return true;
			}
		}
	}
	return false;
}

// Apply the caching strategy to the conversation message array: 2 system
// breakpoints at the front + fixed mid-conversation breakpoints every N
// user/assistant messages + the last user/assistant message. The mid-
// conversation breakpoints land at STABLE positions (the same messages get
// re-stamped each turn), so the prefix up to the most recent one cache-hits
// across turns instead of being re-read at full price every turn.
function applyConversationCacheBreakpoints(
	messages: Array<Record<string, unknown>>,
	marker: Record<string, unknown>,
): void {
	// Normalize every system/user/assistant message to array content form FIRST,
	// so the representation never depends on whether the message is inside the
	// stamping window this turn. Without this, a message stamped as
	// [{type:"text",...}] in one request reverts to a plain string in the next
	// once the stamping window slides past it — a byte-level prefix change that
	// breaks the provider cache (and cachemire's fingerprint) at that position
	// every few turns. Tool messages are never stamped, so their string form is
	// already stable.
	for (const msg of messages) {
		const role = msg.role;
		if (
			role !== "system" &&
			role !== "developer" &&
			role !== "user" &&
			role !== "assistant"
		) {
			continue;
		}
		if (typeof msg.content === "string" && msg.content.length > 0) {
			msg.content = [{ type: "text", text: msg.content }];
		}
	}

	// Up to 2 system/developer messages from the front.
	let systemStamped = 0;
	for (const msg of messages) {
		const role = msg.role;
		if (role === "system" || role === "developer") {
			if (stampCacheControlOnMessage(msg, marker)) {
				systemStamped += 1;
				if (systemStamped >= 2) break;
			}
		} else {
			break;
		}
	}

	// Plan conversation breakpoints over user/assistant messages only.
	const convIndices: number[] = [];
	for (let i = 0; i < messages.length; i++) {
		const role = messages[i].role;
		if (role === "user" || role === "assistant") convIndices.push(i);
	}

	let plan: number[];
	if (convIndices.length === 0) {
		plan = [];
	} else if (EVERY_N > 0) {
		// Every Nth user/assistant message (1-indexed) + always the last. Fixed
		// positions → stable cached prefix across turns.
		const set = new Set<number>();
		for (let k = EVERY_N; k <= convIndices.length; k += EVERY_N) {
			set.add(convIndices[k - 1]);
		}
		set.add(convIndices[convIndices.length - 1]);
		plan = [...set].sort((a, b) => a - b);
	} else {
		// everyN disabled: upstream "last 2" behaviour.
		plan = convIndices.slice(-2);
	}

	// Cap at MAX_CONV_BP, keeping the most-recent breakpoints (drop oldest) so
	// the longest possible prefix stays cached.
	if (plan.length > MAX_CONV_BP) {
		plan = plan.slice(plan.length - MAX_CONV_BP);
	}

	for (const i of plan) {
		stampCacheControlOnMessage(messages[i], marker);
	}
}

function applyOpenAICompletionsCacheControl(
	payload: Record<string, unknown>,
	marker: Record<string, unknown>,
): void {
	const messages = payload.messages;
	if (Array.isArray(messages) && messages.length > 0) {
		applyConversationCacheBreakpoints(
			messages as Array<Record<string, unknown>>,
			marker,
		);
	}
	// Stamp the last tool so the tool schema is cached too.
	const tools = payload.tools;
	if (Array.isArray(tools) && tools.length > 0) {
		const lastTool = tools[tools.length - 1] as Record<string, unknown>;
		if (lastTool && typeof lastTool === "object") {
			lastTool.cache_control = marker;
		}
	}
}

function applyAnthropicCacheControl(
	payload: Record<string, unknown>,
	marker: Record<string, unknown>,
): void {
	// System prompt: string or array of text blocks.
	const system = payload.system;
	if (typeof system === "string") {
		if (system.length > 0) {
			payload.system = [{ type: "text", text: system, cache_control: marker }];
		}
	} else if (Array.isArray(system) && system.length > 0) {
		// Mirror the 2-block budget used for conversation messages.
		let stamped = 0;
		for (let i = 0; i < system.length && stamped < 2; i++) {
			const part = system[i] as Record<string, unknown>;
			if (part && part.type === "text") {
				part.cache_control = marker;
				stamped += 1;
			}
		}
	}
	const messages = payload.messages;
	if (Array.isArray(messages) && messages.length > 0) {
		applyConversationCacheBreakpoints(
			messages as Array<Record<string, unknown>>,
			marker,
		);
	}
	const tools = payload.tools;
	if (Array.isArray(tools) && tools.length > 0) {
		const lastTool = tools[tools.length - 1] as Record<string, unknown>;
		if (lastTool && typeof lastTool === "object") {
			lastTool.cache_control = marker;
		}
	}
}

// Strip stale cache_control so we can re-stamp exactly where we want this turn.
function stripStaleCacheControl(payload: Record<string, unknown>): void {
	const visit = (node: unknown): void => {
		if (!node || typeof node !== "object") return;
		if (Array.isArray(node)) {
			for (const item of node) visit(item);
			return;
		}
		const obj = node as Record<string, unknown>;
		if (obj.cache_control && typeof obj.cache_control === "object") {
			const cc = obj.cache_control as Record<string, unknown>;
			if (cc.type === "ephemeral") {
				delete obj.cache_control;
			}
		}
		for (const key of Object.keys(obj)) {
			if (key === "cache_control") continue;
			const val = obj[key];
			if (val && typeof val === "object") visit(val);
		}
	};
	if ("messages" in payload) visit(payload.messages);
	if ("system" in payload) visit(payload.system);
	if ("tools" in payload) visit(payload.tools);
}

export default function (pi: ExtensionAPI): void {
	let lastStatusKey: string | undefined;
	const setStatus = (
		ctx: EventCtx,
		key: string,
		value: string,
	): void => {
		if (lastStatusKey && lastStatusKey !== key) {
			ctx.ui.setStatus(lastStatusKey, "");
		}
		lastStatusKey = key;
		ctx.ui.setStatus(key, value);
	};

	pi.on("model_select", (event, ctx) => {
		if (!ctx.hasUI) return;
		const model = event.model;
		if (!isOpencodeGoModel(model)) {
			if (lastStatusKey) {
				ctx.ui.setStatus(lastStatusKey, "");
				lastStatusKey = undefined;
			}
			return;
		}
		setStatus(ctx, "opencode-go-cache", "opencode-go-cache: enabled");
	});

	pi.on("before_provider_request", (event, ctx) => {
		// Whole body is try/catch-wrapped so a bug here can never break the LLM
		// call — worst case the request goes out unchanged (caching skipped).
		try {
			const model = ctx.model;
			if (!isOpencodeGoModel(model)) {
				if (lastStatusKey && ctx.hasUI) {
					ctx.ui.setStatus(lastStatusKey, "");
					lastStatusKey = undefined;
				}
				return undefined;
			}
			if (isUnsupportedForCache(model)) {
				if (lastStatusKey && ctx.hasUI) {
					ctx.ui.setStatus(lastStatusKey, "");
					lastStatusKey = undefined;
				}
				if (ctx.hasUI) {
					ctx.ui.setStatus("opencode-go-cache", "opencode-go-cache: unsupported");
					lastStatusKey = "opencode-go-cache";
				}
				return undefined;
			}

			const payload = event.payload;
			if (!payload || typeof payload !== "object") return undefined;
			const payloadObj = payload as Record<string, unknown>;
			const api = model?.api;

			const sessionId = ctx.sessionManager.getSessionId();
			const cacheKey = clampPromptCacheKey(sessionId);
			if (cacheKey) {
				payloadObj.prompt_cache_key = cacheKey;
				// 24h retention keeps the cache alive across long Pi sessions.
				payloadObj.prompt_cache_retention = "24h";
			}

			stripStaleCacheControl(payloadObj);

			if (api === "openai-completions") {
				applyOpenAICompletionsCacheControl(payloadObj, CACHE_CONTROL_EPHEMERAL);
			} else if (api === "anthropic-messages") {
				applyAnthropicCacheControl(payloadObj, CACHE_CONTROL_EPHEMERAL);
			}
			// Unknown api: leave the payload as-is (still gets cache_key + 24h).

			if (ctx.hasUI) {
				setStatus(ctx, "opencode-go-cache", "opencode-go-cache: enabled");
			}

			return payloadObj;
		} catch (err) {
			const msg = err instanceof Error ? err.message : String(err);
			if (ctx.hasUI) {
				ctx.ui.notify(
					`opencode-go-cache: ${msg} (request sent without caching)`,
					"warning",
				);
			}
			return undefined;
		}
	});

	pi.on("session_shutdown", (_event, ctx) => {
		if (lastStatusKey && ctx.hasUI) {
			ctx.ui.setStatus(lastStatusKey, "");
			lastStatusKey = undefined;
		}
	});
}
