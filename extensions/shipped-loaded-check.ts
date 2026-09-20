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
// the installer copies is present on disk, plus the ALWAYS-ON vendored
// little-coder tier (see the two-tier split in install.sh). The opt-in tier
// (read-guard, context-watchdog) is still deliberately not checked — it is off
// unless asked for, and local-hardening-toggle.ts advises on it.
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
] as const;

// Always-on vendored little-coder tier: <dir>/<load-bearing file>. A dropped
// entry here means quality-monitor/output-parser/checkpoint silently stop
// working, which is exactly the failure class this extension exists to catch.
const EXPECTED_VENDORED = [
	"_shared/intervention.ts",
	"output-parser/index.ts",
	"quality-monitor/index.ts",
	"checkpoint/index.ts",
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
		const missingVendored = EXPECTED_VENDORED.filter(
			(rel) => !existsSync(join(extDir, ...rel.split("/"))),
		);
		if (missingVendored.length > 0) {
			ctx.ui.notify(
				`shipped-loaded-check: missing always-on vendored little-coder files in ${extDir}: ${missingVendored.join(", ")}. Re-run ./install.sh (a failed fetch or a stale prune leaves the tier silently inert).`,
				"warning",
			);
		}
		// Silent on success — the boot Extensions list already shows what loaded.
	});
}
