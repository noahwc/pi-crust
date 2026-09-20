# Future Work

Open items only. Settled decisions, obsolete items, resolved findings, and the
verified dist behavior live in `docs/architecture.md` (§"Settled roadmap
decisions", §"Caching shape", §"Benchmark harness") — recorded there so they
aren't relitigated. `docs/TRIALS.md` holds the live measurement logs.

Every item here carries **why / what / where / done-when** so it can be picked
up cold. Source tags: **[LC]** little-coder, **[OMP]** oh-my-pi, **[CACHE]** the
caching pass, **[Q]** quality guardrails (SlopCodeBench-derived).

## Open work

### `stale-package-monitoring` **[MAINT]** — replace when a stronger alternative lands

**Why.** The 0.5.0 stale review (npm publish + git activity + dl/wk) found two
stack packages with no public repo and below the 250 dl/wk selection bar, kept
only because every alternative is weaker still:

- `pi-stop@1.3.0` — 87 dl/wk, no repo URL, last publish 2026-06-08 (78d).
  Closest alternative `@agentoom/pi-spending-guard` (29 dl/wk) is less popular
  and a different function (proactive spend-pause vs kill switch).
- `pi-token-burden@0.6.5` — 64 dl/wk, no repo URL, last publish 2026-05-17
  (101d). `@mrclrchtr/supi-context` (328 dl/wk) is above the bar and closer in
  function but overlaps pine-of-glass contextimate; `token-stats-timer` (1.8k
  dl/wk) is a lighter statusline/timer that may lack the per-package breakdown.

**What.** Re-evaluate each quarterly (npm publish date + dl/wk + repo push).
Swap `pi-stop` when a stop-loss/cost-abort package clears 250 dl/wk with a
public repo. Swap `pi-token-burden` when a per-package token-breakdown package
clears 250 dl/wk without overlapping pine-of-glass, OR when pine-of-glass
absorbs the per-package breakdown (then drop pi-token-burden outright).
**Where.** `install.sh` packages + cleanup_paths + settings prune; README stack
table.
**Done when** neither package lingers >6 months without a publish or a swap.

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
rate**, not prefix size alone (`docs/architecture.md` §"Caching shape"). Note:
pi 0.81+ moved model-catalog refresh out of startup init into interactive/RPC
mode, and 0.82.1 made catalogs revalidate with If-None-Match (304) — re-measure
against that improved baseline, not pre-0.81 numbers.
**Where.** `benchmarks/` + `docs/architecture.md`.
**Done when** a cold-start token-budget table lands in `docs/architecture.md`.

### `quality-backpressure` **[Q]**

**Why.** SlopCodeBench benchmarking (humanlayer, 2026-08) found deterministic
quality metrics — cyclomatic-complexity max and duplication % above all —
separate models most sharply as checkpoints accumulate, and flags
"deterministic code-quality backpressure during the code loop" as an untested
lever likely to change outcomes: every tested model degraded without it
(verbosity 65%→80% of lines; duplication up to 16.8%). pi-lens already ships
the scanners (jscpd dup, knip dead-code, opengrep lint) as on-demand,
throttled clients — they just aren't fed back after large edits.
**What.** A small local extension (or pi-lens config preset) that runs jscpd +
knip after a big edit (file churn above a threshold) and surfaces the
delta-vs-before to the model as review input. Deliberately NOT a hard gate:
the benchmark's own rules over-flag (89–98% of lines trip ≥1 rule), so
findings stay advisory, agent/human-reviewed.
**Where.** `extensions/` (new local extension, copied by install.sh) or a
pi-lens config preset; docs on the milestone-review flow.
**Done when** a real large-edit session surfaces dup/dead-code deltas in the
review loop without adding gate noise.

### `milestone-adversarial-review` **[Q]**

**Why.** The same run flags an "adversarial review loop with a model judging
quality" as an untested variation that plausibly changes pass rates; the
benchmark's strict-pass mechanic (inherited tests must stay green) punishes
exactly the defects a review gate would catch early, and all three models
accumulated open defects as checkpoints progressed. pi-slopchop already
implements model-judged diff review (FIX/DISCUSS annotations) but nothing
wires it as a required per-milestone step.
**What.** Document + wire a milestone gate: before declaring a feature/
checkpoint done, run pi-slopchop over the diff (model-judged) paired with the
deterministic pass (pi-lens typecheck/lint) — both must be clean; verdicts
recorded in the session. Cheap because it reuses the already-default cheap
subagent model.
**Where.** README/architecture doc (process), optionally a skill.
**Done when** the milestone-gate flow is documented and exercised on a real
multi-checkpoint session.

### `opencode-go-breakpoint-density` **[CACHE]** — implementation shipped; measurement remaining

**Why.** `pi-opencode-go-cache` stamps the OpenCode Go gateway with up to 5
breakpoints (2 system, last 2 messages, last tool). A 40-turn session had no
breakpoint between turn 3 and turn 39: any mid-conversation mutation (tool
result update, compaction, context edit) invalidated the conversation cache all
the way back to the system breakpoint.
**What.** **Done:** vendored a patched fork as a local extension
(`extensions/opencode-go-cache.ts`, replacing the npm package — pruned on
re-run) with env-tunable `PI_OPENCODE_GO_CACHE_EVERY_N` (default 12; 0 reverts
to upstream last-2) and `PI_OPENCODE_GO_CACHE_MAX_CONV_BP` (default 5). It
stamps fixed mid-conversation breakpoints every N user/assistant messages plus
the last message; fixed breakpoints re-land at the same messages each turn so
the prefix up to the most recent one cache-hits across turns. **Remaining:**
measure real cache read/write per turn with pine-of-glass cachemire (`/cache`)
on a long opencode-go session — everyN=12 vs everyN=0 (upstream baseline) — and
tune the default from the data.
**Where.** `extensions/opencode-go-cache.ts` + `install.sh` (cp block,
cleanup_paths, settings.json prune + defaultExtensions migration).
**Done when** a long-session run shows bounded invalidation (a mid-session edit
no longer re-writes the full conversation) with no hit-rate regression, and the
default everyN is confirmed or adjusted from the measurement.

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

### `checkpoint-rewind` **[LC]** — half-shipped 2026-09-19, rewind still open

**Why.** Resolve the README "known gap" (no checkpoint since pi-chrono was
dropped).
**Shipped.** little-coder's `checkpoint` is vendored in the **always-on** tier: a
best-effort pre-edit backup net (`~/.little-coder/checkpoints/<session>/`, first
write wins, `.absent` sentinel for new files). It is a *recovery* net only — no
restore command, no conversation state, no pruning — so the README gap was
narrowed, not closed (now scoped explicitly to rewind).
**Still open.** Real rewind (restore code + conversation to an earlier turn).
Vetted, MIT, ranked by dl/wk: `pi-workspace-history` (522) `/undo`+`/redo`+
`/checkpoint` synced to `/tree` with a dirty guard; `pi-rewind` (320) `/rewind`
picker + `Esc+Esc` + diff preview + redo stack; `pi-undo-redo` (245) hybrid
git/non-git. Rejected: `@ayulab/pi-rewind` (GPL-3.0), `better-pi-rewind` (no
license).
**When picked up.** Make the cold-cache cost of rewinding explicit to the user
(rewinding prunes context → new prefix → cold cache), since the user is primed to
think in prefix × miss-rate terms now.
**Done when** a rewind mechanism is wired and its cache-cost documented in
README.

## Baseline

| | |
| --- | --- |
| pi | `0.86.0` target — `install.sh` enforces >= 0.85.1 (upgrade the global binary with `npm install -g --ignore-scripts @earendil-works/pi-coding-agent@0.86.0`; FUTURE tracks upstream directly) |
| pi-tui | resolved dynamically to match pi |
| Node | `22.19+` (pi-experiences engine floor) |
| Packages | 27, exact-pinned in `install.sh` (incl. `pi-web-providers@3.5.1` for async deep research; excludes the dynamically-resolved `pi-tui` peer; llama.cpp via pi 0.81+ native `/llama`, not a package; `pi-opencode-go-cache` is no longer an npm pin — it's a vendored local extension, see below) |
| Local extensions | 4 (`omlx`, `tool-manager`, `local-hardening-toggle`, `shipped-loaded-check`) — all in `extensions/` + copied by `install.sh` (cache observability is pine-of-glass cachemire, not a local extension; the vendored `opencode-go-cache` fork was removed 2026-08-28) |
| Web config | `~/.pi/web-search.json` (pi-web-access: provider=all, summaryModel=deepseek-v4-flash, auto-summary) + `~/.pi/agent/web-providers.json` (pi-web-providers: research-only) + shared `~/.pi/agent/.env` (keys; seeded from `env.example`) |
| Vendored little-coder | 5 + `_shared`, pinned `LC_REF=v1.20.0`. Always on: `quality-monitor`, `output-parser`, `checkpoint`. Opt-in (`PI_CRUST_LOCAL_HARDENING=1`): `read-guard`, `context-watchdog` |
| Tests | `extensions/tool-manager.test.mjs` + `tests/installer.smoke.test.mjs` (4/4) |
| CI | `.github/workflows/ci.yml` (shellcheck + node:test) |
| LICENSE | MIT; NOTICE credits itayinbarr/little-coder (Apache-2.0 derivative) |
| Versions | `PI_CRUST_VERSION="0.5.0"` in `install.sh`; see `CHANGELOG.md` |

## Explicit non-goals

Being a fork, not a stack: DAP debugger, collab relay, native Rust core, plugin
marketplace, Windows support, ACP editor integration, `pr://` URI schemes.
(Settled decision detail in `docs/architecture.md`.)
