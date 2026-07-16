// oMLX (jundot/omlx) dynamic model discovery — installed by pi-crust.
// Async factory: pi awaits this before startup, so discovered models appear
// in /model and --list-models. Runs fresh on every boot; new models show up
// without any config edits. Silent no-op when the server is down.
//
// Typed structurally on purpose: `import type { ExtensionAPI } from
// "@earendil-works/pi-coding-agent"` would need a package.json + npm install
// in this repo just for editor types. pi injects the real API at runtime
// (extensions load via jiti), and type-only imports are erased anyway.
type ExtensionAPI = {
  registerProvider(name: string, config: Record<string, unknown>): void;
};

declare const process: { env: Record<string, string | undefined> };

const BASE = process.env.OMLX_URL;

export default async function (pi: ExtensionAPI) {
  if (!BASE) return;
  let data: Array<{ id: string; max_model_len: number | null }>;
  try {
    const res = await fetch(`${BASE}/v1/models`, {
      signal: AbortSignal.timeout(1500),
    });
    if (!res.ok) return;
    data = (await res.json()).data;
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
