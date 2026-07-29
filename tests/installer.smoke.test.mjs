// Smoke tests for install.sh — the load-bearing artifact of this repo.
//
// Scope is deliberately narrow (FUTURE.md `test-installer`): assert the script
// parses, passes shellcheck if the binary is available (skip otherwise), and
// that the extension files it copies actually exist on disk. We do NOT extract
// the inline `node -e` mutators into importable units — that's over-engineering
// for a bash installer; idempotency is exercised by re-running install, not by
// unit tests.

import { spawnSync } from "node:child_process";
import { existsSync } from "node:fs";
import { describe, test } from "node:test";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const repoRoot = join(dirname(fileURLToPath(import.meta.url)), "..");
const installSh = join(repoRoot, "install.sh");

function sh(cmd, args) {
	return spawnSync(cmd, args, { encoding: "utf8", cwd: repoRoot });
}

describe("install.sh", () => {
	test("parses — bash -n exits clean", () => {
		const r = sh("bash", ["-n", installSh]);
		if (r.error) throw r.error;
		if (r.status !== 0) throw new Error(`bash -n failed:\n${r.stderr}`);
	});

	test("declares a PI_CRUST_VERSION constant", () => {
		// Read the literal assignment from the header (don't source — the var
		// isn't exported and sourcing pulls in set -euo pitfalls). The pin line
		// is `PI_CRUST_VERSION="<x>"  # …` near the top.
		const r = sh("bash", [
			"-c",
			`sed -n '1,20p' "${installSh}" | grep -E '^PI_CRUST_VERSION="[^"]+"'`,
		]);
		if (r.status !== 0 || !r.stdout.trim())
			throw new Error("PI_CRUST_VERSION not assigned in the header");
	});

	test("every local extension it copies exists in extensions/", () => {
		// Mirror the cp lines: every `cp "$script_dir/extensions/<x>.ts"` must
		// point at a file present in the repo, so a rename in extensions/ can't
		// silently break the installer.
		const r = sh("bash", [
			"-c",
			`grep -oE 'cp "\\$script_dir/extensions/[A-Za-z0-9_.-]+\\.ts"' "${installSh}"`,
		]);
		if (r.status !== 0) throw new Error("no extension cp lines found");
		const names = [
			...r.stdout.matchAll(/extensions\/([A-Za-z0-9_.-]+\.ts)/g),
		].map((m) => m[1]);
		for (const name of names) {
			if (!existsSync(join(repoRoot, "extensions", name))) {
				throw new Error(
					`install.sh copies extensions/${name} but it is missing from the repo`,
				);
			}
		}
	});
});

describe("install.sh — shellcheck (skipped if absent)", () => {
	test("passes shellcheck if installed", () => {
		const probe = sh("command", ["-v", "shellcheck"]);
		if (probe.status !== 0) {
			// shellcheck not on this machine — skip, not fail. CI installs it.
			return;
		}
		const r = sh("shellcheck", ["-x", installSh]);
		if (r.status !== 0)
			throw new Error(`shellcheck failed:\n${r.stdout}\n${r.stderr}`);
	});
});
