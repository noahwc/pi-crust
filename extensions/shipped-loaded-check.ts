// Shipped = Loaded check — the surviving fragment of the old
// `fix-vendored-loading` item, now folded into `cold-start-budget`
// (FUTURE.md §Phase 7).
//
// pi auto-loads every .ts under ~/.pi/agent/extensions/ at boot, so a silent
// fetch failure or a stale leftover changes behavior with no signal. The
// prior "vendored extensions aren't loading" report turned out to be a
// misdiagnosis (the absence was the off-by-default gate, not a bug) — but the
// *thing worth keeping* from it is a boot assertion: the set pi actually
// loaded should match the set the installer intended, or the user hears about
// it immediately (not after an hour of "why isn't read-guard protecting
// anything?").
//
// This uses node:fs (built-in, zero deps) to check that every local extension
// the installer copies is present on disk. The vendored little-coder set is
// NOT checked here (off by default; advised by local-hardening-toggle.ts).
// Pure read-only; runs once at session_start.

/// <reference types="node" />

import { existsSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";

type ExtensionAPI = {
	on(
		event: "session_start",
		handler: (event: unknown, ctx: EventCtx) => void | Promise<void>,
	): void;
};

type EventCtx = {
	ui: { notify(message: string, type?: "info" | "warning" | "error"): void };
};

// Local extensions install.sh copies (extensions/*.ts in this repo). Keep in
// sync with the cp block; the smoke test asserts these exist in the repo, this
// asserts they made it into ~/.pi/agent/extensions/.
const EXPECTED = [
	"omlx.ts",
	"tool-manager.ts",
	"local-hardening-toggle.ts",
	"shipped-loaded-check.ts",
	"opencode-go-cache.ts",
] as const;

export default function (pi: ExtensionAPI) {
	pi.on("session_start", async (_event, ctx) => {
		const extDir = join(homedir(), ".pi", "agent", "extensions");
		const missing = EXPECTED.filter((name) => !existsSync(join(extDir, name)));
		if (missing.length > 0) {
			ctx.ui.notify(
				`shipped-loaded-check: missing pi-crust extensions in ${extDir}: ${missing.join(", ")}. Re-run ./install.sh.`,
				"warning",
			);
		}
		// Silent on success — the boot Extensions list already shows what loaded.
	});
}
