# EXPERIMENTS.md — pi-crust perf iterations (bench/perf)

Experiment: **why is pi slower than opencode (v2: median 50s / $0.00262 vs 21s / $0.00231 on ttt), and can pi-crust be improved?**

- **Metric (primary)**: median wall-clock time (s) of pi on the `ttt` task, 5 fresh trials (`drivers/perf-measure.sh ttt pi`).
- **Metric (secondary)**: median billed cost ($) from metrics.json (deepseek rates: 0.14/0.28/0.0028 per M).
- **Measurement**: `TASK=ttt AGENT_EVALS_RESULTS=/tmp/pi-perf drivers/run-trial.sh pi <1..5>` then median time+cost; gate must stay PASS.
- **Stop criteria**: 10 iterations, or 3 consecutive no-improvements.
- **Reference target**: opencode ttt median 20s / $0.00231 (v2).
- **Instrumentation added**: per-trial phase accounting in metrics.json — pi: startupMs (session→first assistant), llmMs, toolMs, otherMs; opencode: toolMs from tool_use state.time, rest.

| # | change | median time (5 runs) | median cost | verdict |
|---|---|---|---|---|
| baseline | current pi-crust (clean tree, thinking high) | 70s | $0.0022 | PASS 5/5 |
| 1 | pi bench --tools allowlist (read,edit,write,bash,ls,glob,grep) | 45s | $0.0014 | KEEP (firstIn 10.2K→5.0K) |
| 2 | bisect extension boot (lens/omlx/tm/shipped/local/opencode-go-cache) | n/a | n/a | no lever — individual exts ≤1.1s, probes noise-bound |
| 3 | tool-manager: respect --tools restriction + PI_CRUST_TOOL_MANAGER=0 headless opt-out | 45s (deterministic) | $0.0015 | KEEP — fixes intermittent clobber (firstIn 4.97K↔8.8K bimodality) |
| 4 | --no-lens on bench | 56s | $0.0014 | discard — no win, bloat persists |
| 5 | tool-manager file removed (registration too) | 50s | $0.0014 | discard — bloat persists ⇒ extension-presence effect, not tm-specific |
| ref | --no-extensions + allowlist (chrome tax attribution) | 25s | $0.0010 | informational: pi floor with lean surface ≈ opencode |
| 6 | --no-skills | 85s | $0.0016 | discard — no win (gateway noise) |
| 7 | capstone: kept config (allowlist) vs opencode vs dsh | 35-55s | $0.0013-0.0016 | superseded by v2 of the change (see below) |
| 10 | before_agent_start step-efficiency directive (batch + verify-once) | 40s | \$0.0019 | discard — cost flat but steps unchanged (6), no time win; model already batching on these small tasks |
| 8 | BACKPORT: harness==product — removed --tools allowlist & PI_CRUST_TOOL_MANAGER=0 from run-pi.sh; tool-manager rebuilt on pi's native Dynamic Tool Loading (docs/extensions.md): CORE_ACTIVE workhorses + DORMANT_SEARCHABLE registered-but-parked, loaded via search_tools (verified: probe did search_tools→todo→created item). Curation rounds: 74→31 (34K→21K firstIn, $0.0034) → 20 (14K, $0.0029) → 12 (7.3K, $0.0019) → 12-stable (7.3K, $0.0018). | 35-50s | $0.0017-0.0020 | KEEP — pi cheaper than opencode on all 3 tasks ($0.0017-20 vs $0.0020-27), PASS everywhere, stable firstIn. Residual: mcp/subagent_supervisor/web_research forcibly re-added by their own packages; ls/find/grep don't re-activate on this pi build (search_tools restores); gateway LLM latency noise keeps time medians 30-50s. |
| ref | attribution floor: --no-extensions + allowlist | 25s | $0.0010 | bare-pi floor ≈ opencode; the 30 npm packages (pi-xtodo/pix-ask/pi-experiences/plan-mode/goal/lens...) are the residual surface |

(Log one line per iteration; git history carries the code state — ci-crust commits only, user config leaks to ~/.pi backups.)

## Wall-time round (2026-08-27, continuation) — anatomy + verdict

Goal: cut pi wall time without raising billed cost. All times are ttt medians (n=5).

| component | measured | lever | status |
|---|---|---|---|
| request prefix | 34.2K→7.3K firstIn | active-set curation (dynamic tool loading) | shipped (cost also −47%) |
| boot | ~2s | package factories | irreducible without dropping packages |
| LLM per-turn | 13–21s | gateway + thinking-level; ~2 extra turns vs opencode at same billed output = round-trip latency, not tokens | model-driven, no pi-crust lever |
| tools | 6–8s | agent-run npm test/build (prompt-instructed) | symmetric across harnesses |
| lens write-hooks (lint/tests-on-write) | INERT in -p (no children, no stderr) | — | confirmed no hidden cost |
| teardown/post-answer | ~0.1s (probe) — earlier 8–21s was the still-running final tool (measurement artifact, not harness) | — | resolved |
| step-efficiency directive (before_agent_start injection) | 40s / $0.0019, steps 6 | tested, no time win, cost flat | DISCARDED (I10) |

Decision (user): trim the task prompts' mandatory "run npm test and npm run build" to at-most-once verification — cuts ~10–15s of symmetric wall per trial from every harness (gates still enforce correctness). Applied to ttt/cart/list prompts.

Bottom line: pi's residual wall gap to opencode (~35–50s vs 20–30s) is the agent loop's turn structure (+~2 thinking-heavy turns × TTFT/latency at identical billed output), not recoverable prefix/boot/hidden-work waste — pi-crust's recoverable overheads were: the 34K tool surface (fixed), the tool-manager clobber (fixed), extension chrome (curated), and now the prompt-mandated double verification (removed).

## Gateway-speed verification + cache-extension round (2026-08-27)

Hypothesis (user): the gateway replies faster to opencode/dsh than to pi (request-shape effect). Controlled test: same prompt, interleaved direct-curl runs, pi's exact body (prompt_cache_key + prompt_cache_retention=24h + thinking:{type:'enabled'} + reasoning_effort:high + max_tokens:384000) vs opencode's body (reasoning_effort:high only). Results (n=4-8): TTFT 979-1321ms both; totals flipped direction between batches (pi 9.2s vs oc 19.9s in one, pi 19.0s vs oc 14.6s in earlier) — variance dominates, NO systematic gateway favoritism by shape. One real quirk: a custom prompt_cache_key misses the gateway auto-cache on first request (cold prefill once); benign within-run.

Checks that pi plugins could help wall time:

- PI_CACHE_RETENTION=long: 35s / $0.0018 — neutral (I11, discarded).
- **opencode-go-cache vendored extension ENABLED (was disabled top-level)**: 30/35s / $0.0017, LLM 10.8-15.0s, **firstIn tight (7.3-7.6K, ZERO bloat runs across both batches vs ~1-in-5 baseline)**, flat cost, PASS 5/5, no stamping errors (I12/I12b). KEPT — shipped as pi-crust default (install.sh reconciles settings; repo fork already carries the model allowlist).

## Turn-reduction round (2026-08-27)

Goal: cut pi's turn count (was 6 vs opencode 4; now 5 after verify-once prompt + cache default). Flow analysis (fresh runs): pi = explore(t1: bash+read) → explore again(t2: read+read) → write → bash verify → final; opencode = read×3 in one step → write → verify → final. The extra turn is a second exploration round.

Attempts to remove it:

- I13: targeted before_agent_start directive ("gather all files in first round; combine verification into one bash call; no review-only turns") — steps STILL 5, 35s / $0.0018, PASS 5/5. No effect (same as I10's generic directive). The model's exploration pattern is prompt-insensitive on these small tasks.
- System prompt dump (before_agent_start): 17,235 chars, generic tool guidance, no explicit explore-twice instruction — so nothing trivially removable there; a compact-customPrompt trim is a larger, riskier lever (would change quality).

Plugin assessment (installed set): pi-loop-police (loop SAFETY; no turn reduction), pi-stop (turn CAP — would truncate tasks, not finish them), pine-of-glass cachemire (cache observability — diagnostic), pi-token-burden (monitoring). Would ADD turns: pi-subagents delegation, slopchop review, plan-mode, experiences, pi-xtodo. Conclusion: no pi plugin reduces turn count for this task class without harming completion; the shipped wins (cache ext prefix stability, verify-once prompt) already cut steps 6→5 and stabilized prefixes.

## Package-surface prune (2026-08-27, user-directed)

Removed from the active package set (settings.json + install.sh pins commented/pruned):

- pi-xtodo (todo tool), plan-mode (plan tools) — user: rarely used; verified gone from request surface (firstIn ~6.6K, ~700 tok smaller registry).
- pix-ask — STALE duplicate (install.sh already pruned its node_modules; settings entry was drift; questionnaire tool lives in rpiv-ask-user-question). Settings prune added to install.sh.
- atlas-vision-mcp → swapped for pi-vision-handoff@0.10.0 (interactive vision-model picker, text hand-off; MIT, zero deps) per user. Prune added.

Audit of overlaps/non-useful (kept): rpiv-ask (the questionnaire), web-access + web-providers (intentional split), fff (frecency fuzzy search ≠ built-in grep), memory/lens/loop-police/subagents/autoresearch core. Flagged but kept pending user: pi-mcp-adapter (no servers configured; forces mcp tool re-add), pi-package-updater (startup notifier), pi-experiences (habits), pi-slopchop, pi-btw, pi-goal, extension-cd.

## pi-cache-optimizer A/B (2026-08-27, I15)

pi-cache-optimizer@2.8.6 (jiangge, MIT, zero deps, active: v2.8.6 4 days old, Pi 0.82+): stable system-prompt ordering, OpenAI-compatible cache-key fallback, proxy-compat warnings + /cache-optimizer fix (models.json only after approval), footer cache stats.

A/B on ttt n=5 (same window):

| config | time | cost | firstIn med | firstIn range | steps | LLM |
|---|---|---|---|---|---|---|
| pi-cache-optimizer only (vendored ext off) | 30s | $0.0016 | 7006 | 6944-7008 (ZERO variance) | 5 | 11.3s |
| both mechanisms | 30s | $0.0016 | 6996 | 6962-9074 | 5 | 10.7s |
| current shipped (vendored only) | 35s | $0.0018 | 7140 | 7100-11212 (bloat) | 6 | 15.3s |

Verdict: ADOPT pi-cache-optimizer; DISABLE the vendored opencode-go-cache fork by default (redundant when the optimizer is present; A ≈ B). Payload unchanged (key still pi-ai's 01a044xx shard; optimizer's fallback fires only without one). Note overlaps: footer stats duplicate pine-of-glass cachemire (opt-out via env); prompt rewrite + skill compression may be worth env-controlling if behavior shifts. install.sh pins/reconcile updated (commit pending).

## Full plugin inventory audit (2026-08-27) — user: KEEP ALL (no changes)

Weekly adoption × last publish for the installed set (data at /tmp/pkgdata.txt):

- Dead-ish/near-zero: pi-package-updater (24/wk, startup notifier w/ boot cost), extension-cd (26/wk), token-burden (58/wk), experiences (462/wk, all tools dormant), slopchop (537/wk, dormant)
- Dormant-weight (parked by tool-manager, keep if commands used): btw (8.7k/wk), goal (14.9k/wk /goal mode), figma (230/wk, parked), agent-browser-native (3.5k/wk, parked)
- Capability-vs-cost: pi-mcp-adapter (179k/wk — ZERO configured servers here; force-re-adds the mcp tool, +~500 tok/request). Re-evaluate when adding MCP servers.
- Verify-keep: lens, subagents, web-access, rpiv-ask, memory, fff, pine-of-glass, cache-optimizer, loop-police, render-cache, open-tui, sandbox, autoresearch, vision-handoff (user swap), pi-stop, web-providers (intentional split w/ web-access).
- Reference: pi.dev docs (extensions#dynamic-tool-loading) + pi list output are the canonical inventory surfaces; tool-manager parking makes most of this set request-inert already.

## Backport round: opencode-crust + dsh-crust (2026-08-27; I16-I17)

Translated pi learnings to the other two crusts:

**opencode-crust** (commit fdcb23a, product==harness):

- opencode-go/deepseek-v4-flash: added setCacheKey:true (the config had it for anthropic/openai/opencode/google/github but NOT opencode-go — our actual provider) + per-model reasoningEffort:high as PRODUCT defaults; bench overlay removed from run-opencode.sh (no bespoke mode).
- Fixed dead plugin: ~/code/.opencode/plugin/tokenizer-registry.d.ts was being loaded by opencode as a plugin ("Plugin export is not a function" every boot under ~/code) — renamed to .d.mts (still types for the .mjs; no load error).
- Post-backport ttt: 15s / $0.0020 / firstIn 10.85K (PASS 5/5 after gate fix; vs 20s/$0.0022 capstone earlier).

**dsh-crust** (commit aaafdee; new @noahclarke/dsh-crust-headless bundle wired into the headless profile):

- Park heavy/unused tool plugins for one-shot runs: tool-pwsh, tool-jobs, tool-schedule, tool-ralph, tool-web, tool-workflow, tool-bash-persistent (core: bash/fs/fs-search/str-replace-editor/todo/subagent/skill remain).
- ttt n=5: 25s → 20s, $0.0023 → $0.0019, firstIn 8.15K → 6.24K (stable, zero bloat) — same lever as pi's curation.
- Not applied: llm-pi-ai profile cacheRetention (adapter supports it, but dsh cacheRead already ~53K/trial via gateway auto-cache; CACHE_RESEARCH.md already decided against cache_control staging — deferred).

**Gate hardening** (both browser gates, all harnesses): waitUntil networkidle → domcontentloaded + waitForSelector timeout 5s→10s — eliminated the intermittent browser-gate flakes (2 of 10 earlier runs failed only at the gate; reruns PASS).

## Context-continuation round (2026-08-28) — small-window survival

**Hypothesis to falsify** (HN item 49289654): on a ~32K window, a long single-prompt
tool run hits mid-turn compaction/overflow and dies; "extensions that try to solve
this — none actually work". Question: do pi-vigilant / pi-continue / pi-context-prune
beat baseline on the pi-crust stack after the config-layer fix (window caps +
overflow-pattern patch + reserve 10000/keep 6000)?

- **Method**: `benchmarks/agent-evals` TASK=continuity (4 modules, 36KB reference)
  and `continuity-hard` (8 modules, 55KB reference). Arms baseline | vigilant |
  continue | prune, `-e`-loaded, n=3, model `opencode-go/deepseek-v4-flash` (32K
  declared) and llama box `llama.cpp/kat-coder` (n_ctx 32768 confirmed via
  `--ctx-size`; meta lacks n_ctx so a 128000 fallback would have broken the window —
  fixed by per-model modelOverrides).
- **Cohort 1 (flash, continuity, n=3)**: ALL arms pass 3/3 with ≥1 compaction/run.
  The config-layer fix alone (overflow-pattern patch → compact-and-retry +
  queued-tool continuation) already survives the exact "Context size has been
  exceeded" failure; plugins add nothing at this difficulty. pi-continue **0/3
  (abort)**: its proof-verified resume races the harness overflow-retry. pi-vigilant
  fired redundant premature-stop continuations; pi-context-prune kept the tail lean.
- **Cohort 2 (flash, continuity-hard, first run — gate defect)**: generated
  gamma test used `.toBe([…])` (reference equality) → unpassable; scaffold lacked
  tsconfig.json. RefPos signal only: vigilant/prune 3/3, baseline 1/3, continue 0/3
  (all arms tests 0/3 due to the defect). Defect fixed; cohort rerunning.
- **Cohort 3 (kat-coder, continuity, n=1→3)**: n=1 all arms pass; **pi-continue
  works on llama.cpp** (threshold-driven compaction, its designed path) where it
  aborts on flash (overflow-driven) — the overflow-vs-threshold path is the
  differentiator. Full n=3 running.
- **Bench fixes along the way**: `set -u` + empty `EXT_ARGS` was fatal on macOS
  bash 3.2 (`${EXT_ARGS[@]+...}`); arms need run-dir scoping
  (`run<N>-<arm>`); gate journal glob is `.pi-session/*.jsonl`; pi-continue writes
  continuation artifacts to the git root (`.pi/continue/`) — bench hygiene: rm.
- **Verdict (pending n=3 confirms)**: no-plugin baseline wins where the window is
  correctly declared + overflow errors are recognized; pi-continue only viable on
  threshold-driven backends until its overflow-recovery collision is fixed
  upstream; vigilant/prune add no measurable win at n=3 on these tasks.

## Llama-hard + gateway perf (2026-08-29, follow-up)

- **kat-coder · continuity-hard (8 mod, 55KB ref), n=3**: baseline **2/3**,
  vigilant 0/3, continue 0/3, prune 1/3. The harder tier on the llama box finally
  separated the arms — *against* every plugin: baseline is the only arm ≥2/3 on
  all four cohorts (totals baseline 11/12, vigilant 9/12, continue 2/12, prune
  10/12). vigilant's redundant continuations (llama.cpp's truncation-prone
  outputs trip its premature-stop heuristics) burned the window and lost ref-pos;
  pi-continue's synthesis brief lost task scope (listed only alpha–delta).
- **Gateway perf A/B (kat-coder, continuity, baseline arm, n=2)**: reserve
  10000/maxTokens 12288 → 6000/8192 cut compactions 2.5→1.0/run and elapsed
  ~549→430s (−22%), pass intact. Full playbook: `benchmarks/agent-evals/LLAMA-PERF.md`
  (KV-reuse invalidation table, levers: stable tool surface on the box — llama.cpp
  lacks supportsToolSearch so late tool adds re-prefill — single alias, reserve/
  maxTokens caps, /resume over /fresh).
