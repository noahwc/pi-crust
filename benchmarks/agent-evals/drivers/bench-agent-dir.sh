#!/usr/bin/env bash
# bench-agent-dir.sh — materialise a bench-local pi config dir (passed to pi as
# PI_CODING_AGENT_DIR) that is the real ~/.pi/agent minus a list of packages.
#
# Why this exists: pi's extension runner keeps the LAST registered
# `session_before_compact` handler — `emit()` overwrites `result` with each
# handler's return value and only short-circuits on `cancel`
# (dist/core/extensions/runner.js). CLI `-e` paths load BEFORE settings
# `packages` (`mergePaths(cliEnabledExtensions, enabledExtensions)`), so a
# `-e pi-blackhole` arm would silently lose the hook to the registered
# pi-smart-compact. Dropping the engine from a symlinked copy of the agent dir
# isolates the arm without touching ~/.pi/agent (daily sessions stay clean).
#
# Layout: every entry of the real agent dir is symlinked through (auth.json,
# models.json, npm/, skills/, extensions/, sessions/ …); settings.json is
# materialised as a real file with the dropped packages filtered out, so the
# ONLY difference between arms is the dropped package.
#
# Env:
#   PI_CRUST_AGENT_DIR     source agent dir (default ~/.pi/agent)
#   PI_BENCH_AGENT_DIR     destination (default <agent-evals>/.bench-agent-dir)
#   PI_BENCH_DROP_PACKAGES comma-separated package prefixes to filter out of
#                          settings `packages` (default pi-smart-compact)
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="${PI_CRUST_AGENT_DIR:-$HOME/.pi/agent}"
DEST="${PI_BENCH_AGENT_DIR:-$ROOT/.bench-agent-dir}"
DROP="${PI_BENCH_DROP_PACKAGES:-pi-smart-compact}"

[ -f "$SRC/settings.json" ] || {
  echo "bench-agent-dir: no $SRC/settings.json" >&2
  exit 1
}

rm -rf "$DEST"
mkdir -p "$DEST"
for entry in "$SRC"/* "$SRC"/.[!.]*; do
  [ -e "$entry" ] || continue
  base="$(basename "$entry")"
  [ "$base" = "settings.json" ] && continue
  ln -s "$entry" "$DEST/$base"
done

PI_BENCH_DROP_PACKAGES="$DROP" node - "$SRC/settings.json" "$DEST/settings.json" <<'NODE'
const fs = require("node:fs");
const [src, dest] = process.argv.slice(2);
const drops = (process.env.PI_BENCH_DROP_PACKAGES || "")
  .split(",")
  .map((s) => s.trim())
  .filter(Boolean)
  .map((s) => (s.startsWith("npm:") ? s : `npm:${s}`));
const settings = JSON.parse(fs.readFileSync(src, "utf8"));
const before = Array.isArray(settings.packages) ? settings.packages.length : 0;
settings.packages = (settings.packages ?? []).filter((entry) => {
  const source = typeof entry === "string" ? entry : entry?.source;
  return typeof source !== "string" || !drops.some((drop) => source.startsWith(drop));
});
fs.writeFileSync(dest, `${JSON.stringify(settings, null, 2)}\n`);
console.log(
  `    bench agent dir: ${before} → ${settings.packages.length} packages (dropped ${drops.join(", ") || "nothing"})`,
);
NODE
echo "    bench agent dir ready: $DEST"
