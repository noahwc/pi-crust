// oMLX (jundot/omlx) dynamic model discovery — installed by pi-crust.
// Async factory: pi awaits this before startup, so discovered models appear
// in /model and --list-models. Runs fresh on every boot; new models show up
// without any config edits. Silent no-op when the server is down.
//
// Typed structurally on purpose: pi injects the real API at runtime
// (extensions load via jiti) and the files stay zero-dependency — no hard
// import of the pi package, so loading survives pi's own type churn. Editor
// types come from @types/node (root package.json); these files need no pi
// types.
/// <reference types="node" />

type ExtensionAPI = {
	registerProvider(name: string, config: Record<string, unknown>): void;
};

const BASE = process.env.OMLX_URL;

export default async function (pi: ExtensionAPI) {
	if (!BASE) return;
	let data: Array<{ id: string; max_model_len: number | null }>;
	try {
		const res = await fetch(`${BASE}/v1/models`, {
			signal: AbortSignal.timeout(1500),
		});
		if (!res.ok) return;
		const body = (await res.json()) as {
			data?: Array<{ id: string; max_model_len: number | null }>;
		};
		if (!Array.isArray(body.data)) return;
		data = body.data;
	} catch {
		return; // omlx not running
	}

	pi.registerProvider("omlx", {
		name: "oMLX (local)",
		baseUrl: `${BASE}/v1`,
		// Dummy key: the server is keyless, but pi hides models without auth.
		apiKey: "omlx",
		api: "openai-completions",
		models: data
			.filter((m) => m.max_model_len) // null = non-chat utility (OCR/embeddings)
			.map((m) => ({
				id: m.id,
				name: m.id,
				reasoning: false,
				input: ["text"],
				cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0 },
				contextWindow: m.max_model_len as number,
				maxTokens: 16384,
				compat: {
					supportsDeveloperRole: false,
					supportsReasoningEffort: false,
					maxTokensField: "max_tokens",
				},
			})),
	});
}
