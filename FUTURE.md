# Future Work

Open items only. Settled decisions, obsolete items, resolved findings, and the
verified dist behavior live in `docs/architecture.md` (§"Settled roadmap
decisions", §"Caching shape", §"Benchmark harness") — recorded there so they
aren't relitigated. `docs/TRIALS.md` holds the live measurement logs.

Every item here carries **why / what / where / done-when** so it can be picked
up cold. Source tags: **[LC]** little-coder, **[OMP]** oh-my-pi, **[CACHE]** the
caching pass.

## Open work

### `headless-rpc-sandbox` **[CACHE]** — do first (real install bug)

**Why.** Surfaced 2026-07-28 while benchmarking: headless `pi --mode rpc`
subprocesses intermittently die in sandbox setup before the model gets a turn
(`Sandbox initialization failed: listen EPERM /tmp/claude/srt-mux-*.sock` plus
`EPERM ~/.pi-lens/sessionstart.log`). The kimi edit-format runs produced no data
for this reason. Affects **any** headless run, not just benchmarks — silent
because the failure looks like a no-op model response unless you read
notifications/stderr.
**What.** (1) Widen `~/.pi/agent/sandbox.json` `allowWrite` to include
`~/.pi-lens` (pi-lens writes its log there; currently only `~/.pi` is allowed).
(2) Route pi-sandbox's IPC socket to a project-writable dir instead of
`/tmp/claude` — that path looks like a Claude Code default pi-sandbox should
override; confirm whether it's a pi-sandbox setting or a pi core setting.
**Where.** `install.sh` (sandbox.json block, ~lines 263–310); possibly a pi/
pi-sandbox upstream fix.
**Done when** a `pi --mode rpc` probe loop survives N runs with zero
`Sandbox initialization failed` notifications.

### `benchmark-baseline` **[LC+OMP]**

**Why.** Turn `benchmarks/` into a repeatable baseline for the *cloud* config;
gate package upgrades on it.
**What.** Polyglot subset first (`tau_bench.py` / `mcp_atlas.py` are stubs per
`benchmarks/BENCH.md`); wire a real benchmark dataset to the shared
`rpc_client.py` harness already used by `measure_edit_format`. Reuses the
per-turn `TurnRecord` accounting.
**Where.** `benchmarks/` (new driver alongside `measure_edit_format.py`).
**Done when** a baseline number per cloud config lands and a re-run reproduces
it within tolerance.

### `cold-start-budget` (measurement half) **[LC+OMP]**

**Why.** The shipped=loaded assertion is done (`shipped-loaded-check.ts`); what's
missing is the actual token-footprint measurement + doc.
**What.** Measure and document the cold-start context footprint the loaded
extension set imposes. Reframe governing it: optimise **prefix size × cache miss
rate**, not prefix size alone (`docs/architecture.md` §"Caching shape").
**Where.** `benchmarks/` + `docs/architecture.md`.
**Done when** a cold-start token-budget table lands in `docs/architecture.md`.

### `opencode-go-breakpoint-density` **[CACHE]** — measure before/after with cachemire

**Why.** `pi-opencode-go-cache` stamps the OpenCode Go gateway with up to 5
breakpoints (2 system, last 2 messages, last tool). A 40-turn session has no
breakpoint between turn 3 and turn 39: any mid-conversation mutation (tool
result update, compaction, context edit) invalidates the conversation cache all
the way back to the system breakpoint. Periodic mid-conversation breakpoints
(every ~8–16 messages) would bound the damage to a small tail.
**What.** Vendor a patched copy of the cache-stamper (fetch + checksum, like the
little-coder block) with an env-tunable `everyN` breakpoint density, then
measure real cache read/write per turn with pine-of-glass cachemire (`/cache`)
against the current scheme on a long opencode-go session.
**Where.** `extensions/` + `install.sh` (vendored cache-stamper replacing the
package, or a settings-driven override).
**Done when** a long-session run shows bounded invalidation (a mid-session edit
no longer re-writes the full conversation) with no hit-rate regression.

### `opencode-go-forked-child-key` **[CACHE]** — low priority

**Why.** Forked-context children (planner/worker/oracle/advisor) start with the
parent's conversation but stamp their own session `prompt_cache_key`, so their
first turn pays a full write that the parent's warm cache could have served.
**What.** Have pi-subagents forward the parent session id to children that fork
context (env or launch arg) so the child's first-turn prefix can hit the
parent's cache namespace.
**Where.** pi-subagents (upstream) or a small extension.
**Done when** a forked child's first-turn cacheRead > 0 in cachemire.

### `evidence-ledger` **[LC]** — deferred by choice

**Why / What.** Vendor little-coder's `evidence` + `evidence-compact` +
`evidence_add` tool directly as an extension (not via a skill-inject selector —
`ship-skills` is dropped), paired with a standalone cite-before-answer skill.
It's the biggest Phase 6 item and the most speculative (a cite-before-answer
ledger is a behavioral change, not just plumbing).
**Done when** decided after using the simpler Phase 6 hardening (harden-
vendoring + runtime-hardening-toggle, both shipped). Revisit only if the user
asks.

### `checkpoint-rewind` **[LC]**

**Why.** Resolve the README "known gap" (no checkpoint since pi-chrono was
dropped).
**What.** Evaluate little-coder's `checkpoint` vs. an ecosystem package. Make
the cold-cache cost of rewinding explicit to the user (rewinding prunes context
→ new prefix → cold cache), since the user is primed to think in
prefix × miss-rate terms now.
**Where.** A new local extension or a pinned npm package, chosen here.
**Done when** a rewind mechanism is wired and its cache-cost documented in
README.

## Baseline

| | |
| --- | --- |
| pi | `0.80.10` installed (minimum `0.80.8` enforced in `install.sh`; FUTURE tracks upstream directly) |
| pi-tui | resolved dynamically to match pi |
| Node | `22.19+` (pi-experiences engine floor) |
| Packages | 28, exact-pinned in `install.sh` (incl. `pi-web-providers@3.5.1` for async deep research; excludes the dynamically-resolved `pi-tui` peer) |
| Local extensions | 4 (`omlx`, `tool-manager`, `local-hardening-toggle`, `shipped-loaded-check`) — all in `extensions/` + copied by `install.sh` (cache observability is pine-of-glass cachemire, not a local extension) |
| Web config | `~/.pi/web-search.json` (pi-web-access: provider=all, summaryModel=deepseek-v4-flash, auto-summary) + `~/.pi/agent/web-providers.json` (pi-web-providers: research-only) + shared `~/.pi/agent/.env` (keys; seeded from `env.example`) |
| Vendored little-coder | 4, pinned `LC_REF=v1.12.0`, off by default (`PI_CRUST_LOCAL_HARDENING=1`) |
| Tests | `extensions/tool-manager.test.mjs` + `tests/installer.smoke.test.mjs` (4/4) |
| CI | `.github/workflows/ci.yml` (shellcheck + node:test) |
| LICENSE | MIT; NOTICE credits itayinbarr/little-coder (Apache-2.0 derivative) |
| Versions | `PI_CRUST_VERSION="0.2.0"` in `install.sh`; see `CHANGELOG.md` |

## Explicit non-goals

Being a fork, not a stack: DAP debugger, collab relay, native Rust core, plugin
marketplace, Windows support, ACP editor integration, `pr://` URI schemes.
(Settled decision detail in `docs/architecture.md`.)
