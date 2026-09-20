# Small-context continuation bench (pi)

Compares how the pi-crust stack survives a mid-turn threshold compaction inside a
long, single-prompt tool run — the failure mode behind
`Context size has been exceeded` / "compaction stopped my loop" on ~32–64K
windows (llama.cpp boxes, constrained zen/go models).

## Arms

| `PI_BENCH_ARM` | Stack | Expected behavior at mid-turn threshold compaction |
| --- | --- | --- |
| `baseline` | pi-crust stock (native threshold compact, no resume) | Turn ends; task stalls unless the user re-prompts → gate fails on long tasks |
| `vigilant` | + pi-vigilant | Continue after **length / premature stops**; per source review, its compaction continuation is gated on `lastResponseConclusive`, and any assistant message carrying tool calls is treated as conclusive → likely **skips** mid-tool-loop compactions |
| `continue` | + pi-continue | Proactive **mid-run guard** on the `context` event (fires before the next provider request when `estimate > contextWindow − reserveTokens`), handoff compaction with proof, then resume → loop survives, task completes |
| `prune` | + pi-context-prune | Summarizes each completed tool batch at `turn_end`, prunes raw outputs from the next request's context (originals retrievable via `context_tree_query`). Expected: context stays small → fewer/no compactions, gate passes without a resume plugin; costs a summarize call per batch and a conversation-tail rewrite (cache re-write from the prune point) |

Sources: `pi-vigilant` `index.ts` (`agent_end` sets `lastResponseConclusive=true`
for any tool-call stop; `session_compact` handler returns early when conclusive);
`pi-continue` `extensions/continue/src/mid-run-guard.ts`
(`decideMidRunGuardTrigger` uses the effective `compaction.reserveTokens` from
settings.json) + `index.ts` (`session_before_compact` synthesis +
`session_compact` proof-verified resume).

## Task

`tasks/continuity/` — one prompt asks for **four independent modules**
(alpha/beta/gamma/delta) built in a single uninterrupted run. The scaffold's
`src/reference.txt` (~37 KB ≈ 9K tokens) is to be read first, so the 32K window
is nearly full before any module work and a threshold compaction is guaranteed
mid-run. Gold test suites pin each module; the gate also requires the
`// ref-pos: N` markers (reads must survive compaction). Gate output adds
`compactions` / `continuations` counters parsed from the pi session journal.

## Run

Bench rule: **always `opencode-go/deepseek-v4-flash`** for harness trials;
llama.cpp/kat-coder only as an explicit override for local-box checks of the same
cohort.

Two commands, after `./install.sh` has applied the project config:

```sh
cd benchmarks/agent-evals
./drivers/setup-context-arms.sh        # plugins into agent npm (no-save, bench-only);
                                       # verifies the backend + window; writes the
                                       # llama.cpp modelOverrides when
                                       # PI_CRUST_LLAMA_CONTEXT_WINDOW is set
./run-context-bench.sh 3               # baseline/vigilant/continue × 3, collated table
```

Preconditions:

- The model (`PI_BENCH_MODEL`, default `llama.cpp/kat-coder`) is loaded and pi
  shows its **real context window** (`/supi-context` or `/model`). If the server
  meta lacks `n_ctx`, pi assumes 128000 and the trial never compacts — declare
  `PI_CRUST_LLAMA_CONTEXT_WINDOW=32768` + `PI_CRUST_LLAMA_MODEL_IDS=kat-coder`
  in the setup step.
- The plugins are installed but NOT registered (setup does `--no-save`), so the
  baseline arm and your daily sessions are untouched until the data decides.

Policy: one stack, one decision — choices from these trials apply to every
backend (llama.cpp, opencode-go, whatever is next). This bench is deliberately
NOT llama-gated.

Falsification target: the HN thread on pi compaction
(news.ycombinator.com/item?id=49289654) includes a user report that "there's a
few extensions that all try to solve this problem, but I've found none actually
work" for mid-loop compaction. 3 runs per arm is the minimum to take that
anecdote seriously: watch `gate.pass` stability (0/3 vs 3/3), `continuations > 0`
on the plugin arms, and no `timedOut` wedges.

Results: `results/continuity/pi/run<N>/{trial.json,gate.json,harness.log}`.

## Readout

| Metric | Meaning |
| --- | --- |
| `gate.pass` (+ `build/tests/specIntact/refPos`) | Did the single run finish all four modules, tests green, markers correct? |
| `gate.compactions` | Compactions fired mid-run (expect ≥1 in every arm). |
| `gate.continuations` | Custom continuation entries (vigilant `auto-continue-*`, pi-continue resume markers). |
| `trial.timedOut` / exit code | Wedge detection (compaction deadlock = time out). |
| `elapsedSeconds` + `extract-tokens.sh` | Overshoot cost of each mechanism. |

## Known interactions (verify per-version)

- pi's `session_before_compact` runs **all** handlers and the **last non-cancel
  result wins** (verified in dist: `ExtensionRunner.emit` keeps the final
  `handlerResult`, returns early only on `cancel`). pi-smart-compact (installed)
  and pi-continue both return custom compaction results → whichever loads last
  wins the summary. For an isolated comparison, temporarily drop pi-smart-compact
  from `settings.json#packages` for the `continue` arm; for a "realistic stack"
  reading keep it and record `session_compact.fromExtension`.
- Pi-continue reads pi's *effective* `compaction.*` settings — our
  reserve/keep tuning feeds its guard threshold directly.
- Both plugins hook `agent_end`/`context`/`session_compact`; running **both at
  once is not supported** (double continuation risk) — the bench arms keep them
  exclusive.

## Results (2026-08-28 — first cohort)

Cohort: `opencode-go/deepseek-v4-flash`, window 32K (`models.json` override),
`compaction` reserve 10000 / keepRecent 6000, overflow-pattern patch applied.
n=3 per arm, 12 trials (~11 min total).

| arm | pass | compactions | continuations | notes |
| --- | --- | --- | --- | --- |
| baseline | **3/3** | 1/run | 0 | Survives via pi's native compact-and-retry + queued-tool continuation — the old hard-fail does **not** reproduce with the config-layer fix |
| vigilant | 3/3 | 1/run | 0–2 (premature-stop) | Parity with baseline; its continuations fired redundantly, no measurable gain at n=3 |
| continue | **0/3** | 1/run | 0 | Consistent **abort**: pi-continue's proof-verified resume collides with the harness's overflow-recovery retry (`stop=error` → compact → resume dispatch races `willRetry` continue → "This operation was aborted"). Needs an upstream fix |
| prune | 3/3 | 1/run | 0 | Parity with baseline; pruning kept the tail lean so the overflow never burned context — no measurable win at this task size |

Verdict: **no plugin — the config-layer fix alone wins, on every backend and difficulty.** The
overflow-pattern patch + window caps + tuned reserve/keep are the mechanism and are default-on from
`install.sh`. pi-continue is the only arm that separates — negatively (see table).

### Final cohort table (2026-08-28 → 08-29, n=3/arm each)

Pass rates, model → task:

| model/task | baseline | vigilant | continue | prune |
| --- | --- | --- | --- | --- |
| flash · continuity (4 mod) | **3/3** | 3/3 | **0/3** (abort) | 3/3 |
| flash · continuity-hard (8 mod, 55KB ref) | **3/3** | 3/3 | **0/3** (abort) | 3/3 |
| kat-coder (llama.cpp) · continuity | **3/3** | 3/3 | 2/3 | 3/3 |
| kat-coder · continuity-hard | **2/3** | **0/3** | **0/3** | 1/3 |
| **totals** | **11/12** | 9/12 | 2/12 | 10/12 |

- Compactions: 1–2/run. The harder tier on llama.cpp FINALLY separated the arms — in baseline's
  favor: baseline 2/3 vs vigilant 0/3 (its redundant continuations on llama.cpp's truncation-prone
  outputs burned the window and lost ref-pos), prune 1/3, continue 0/3 (scope loss: its synthesis
  brief listed only alpha–delta). Baseline is the only arm ≥2/3 on every cohort.
- pi-continue is **0/6 on flash** (consistent abort: proof-verified resume races the harness
  overflow-recovery retry after a `stop=error` "Context size has been exceeded") and **2/3 on
  kat-coder** (its threshold-path design), with a third failure that had zero compactions — a
  separate non-compaction failure mode. Not adoptable as shipped.
- pi-vigilant continuations fired redundantly (0–2/run); pi-context-prune kept the tail lean;
  neither changed outcomes at n=3.

Bench hygiene: pi-continue writes continuation artifacts to the *git root* `.pi/continue/` during
`continue`-arm trials — `rm -rf <repo>/.pi/continue` after any such run (done after each cohort).

## Ecosystem sweep (2026-08-29) — popular/maintained context-family extras

Method: npm registry keyword sweep (343 pi packages) → context/compact/cache/token
family → weekly-downloads ranking → pi.dev README read for the leaders. What's
**already** covered in pi-crust: monitoring/visualization (supi-context +
pine-of-glass), cache forensics + stability (cachemire + pi-cache-optimizer),
side-tangents (btw), context-isolated subagents (pi-subagents), window correction
(models.json overrides — this killed the `pi-context-cap` family, now 14–67/wk),
summary fidelity (pi-smart-compact).

| package | wk | license | mechanism | read |
| --- | --- | --- | --- | --- |
| pi-cc-extensions | 4.1k | MIT | UI/theme + `/context` inspector + **@session reference injection** | context inspection is redundant; @session cross-session continuity is novel but not small-window |
| **@henryqw/pi-auto-compact** | 1.6k | MIT | compact at configurable threshold **with a dedicated fast model**, then **resume the interrupted task**; replaces pi's built-in trigger | the *popular* compact-and-resume — never benched (our arms were young/niche) |
| @pi-unipi/compactor | 1.6k | MIT | **zero-LLM** deterministic compaction + session continuity (goals/files/commits/blockers) + percent trigger + **recall** of the append-only branch + clamped tool display | compaction-with-no-model-call + artifact-style recall — directly targets the box's "compaction pauses for minutes" |
| @hypabolic/pi-hypa | 1.7k | **FSL-1.1-ALv2** | deterministic bash-rewrite compression (output compressed in place), context-aware file reads (outline/signatures/pruned), capped recoverable outputs | deterministic noise suppression; license off-brand for pi-crust |
| **pi-observational-memory** | 1.1k | MIT | cache-friendly **tiered** compaction: observations/reflections fight summary-of-summary drift | the kat-hard baseline 2/3 drift is exactly this problem class |
| pi-blackhole | 1.1k | — | unified compaction + observational memory | overlaps the above; V=x churn (v3 renames) |
| **pi-fovea** | 0.9k | MIT | **token-budgeted repo map** (heat diffusion, progressive disclosure) | the third pillar: navigate-with-less instead of prune/compact; author = monotykamary (reliable) |
| pi-caveman | 1.8k | — | output-token discipline (~75% fewer output tokens) | wall-clock lever on decode-bound llama box; quality unmeasured |
| pi-context-view / -analyzer / -inspector family | 0.3–1.2k | — | context visualization | redundant with supi-context |
| @spences10/pi-context | 0.3k | MIT | **SQLite sidecar**: oversized outputs → compact receipts, searchable; claims −68% tokens/cache-read | pi-native artifact-retention pruning (the cache-friendly prune variant we wanted) |

## Notable gaps (candidate next benches)

1. **Popular compact-and-resume is unbenched** — add `@henryqw/pi-auto-compact` as an
   arm (it replaces pi's trigger + resumes mid-task; beware interplay with
   pi-smart-compact/pine on `session_before_compact`, and it demands
   `compaction.enabled=false`).
2. **Zero-LLM / fast compaction for the box** — `@pi-unipi/compactor` (+
   observational-memory as the drift-fighter): the llama.cpp compaction pause is a
   model rewrite; deterministic local compaction is the perf play. Bench on
   kat-coder: compactions should stop costing minutes. *Partially closed
   2026-09-19 — `pi-blackhole` is benched on flash (Engine A/B below): 0 summary
   LLM tokens, parity on pass rate; the kat-coder wall-clock half is still open.*
3. **Artifact-retention pruning** — `@spences10/pi-context` (SQLite receipts) is the
   cache-friendly prune variant; our earlier prune arm (pi-context-prune) was the
   delete-after-summarize flavor. Bench both pruning flavors on flash + kat.
4. **Token-budgeted navigation** — `pi-fovea` (repo map under budget): the
   "read less" pillar; budget map vs fff-exploration A/B on continuity-hard.
5. **Config-level (no plugin): skills catalog** is still fully injected on 32K —
   tool-manager curates tools; nothing curates skills. Trim/park `~/.claude/skills`
   per window before reaching for a skills-router package.
6. **Watchlist** — `pi-hypa` (license + young), `pi-caveman` (quality risk),
   `pi-context-tree` (native /tree covers), `pi-midrun-compact` (57/wk — the exact
   user-scenario plugin is *not* popular; skip).

## Engine A/B (2026-09-19) — pi-smart-compact vs pi-native vs pi-blackhole

**Question.** Which compaction engine should the stack ship for a single config that
has to serve both a 1M-context cloud model and a 32–64K local box?

**Arms** (all on the pi-crust config layer: `reserveTokens=10000`,
`keepRecentTokens=6000`, overflow-pattern patch, flash declared at 32K via
`PI_BENCH_CONTEXT_WINDOW=32768`):

| `PI_BENCH_ARM` | stack |
| --- | --- |
| `baseline` | as shipped: pi native + `pi-smart-compact` (LLM summary, fail-closed verification) |
| `pi-native` | same stack with `pi-smart-compact` dropped from a bench agent dir (`drivers/bench-agent-dir.sh`) → pi's own summarizer |
| `blackhole` | `pi-native` + `pi-blackhole@0.5.5` loaded via `-e`, engine `blackhole`, `memory:false`, window preset curve |

**Method.** `AGENT_EVALS_RESULTS=$PWD/results-engine-ab PI_BENCH_ARMS="baseline pi-native blackhole" ./run-context-bench.sh 3`,
twice (`TASK=continuity`, `TASK=continuity-hard`). 18 trials, ~25 min.

**Why a bench agent dir.** pi's runner keeps the **last** non-cancel
`session_before_compact` result and CLI `-e` paths load **before** settings
`packages` (`mergePaths(cliEnabledExtensions, enabledExtensions)`), so a `-e`
blackhole would silently lose the hook to the registered smart-compact. The arm
runs against a symlink farm of `~/.pi/agent` whose `settings.json` drops
smart-compact — the only difference between arms. Verified live: blackhole's
`debug.ndjson` reports `threshold: 29491` = `floor(32768 × 0.90)`, i.e. its
window curve resolves against the declared 32K window.

**Results** (flash, 32K, n=3/arm/tier):

| model/task | baseline | pi-native | blackhole |
| --- | --- | --- | --- |
| flash · continuity | **3/3** | 3/3 | **3/3** |
| flash · continuity-hard | **3/3** | 2/3 | **3/3** |
| **totals** | **6/6** | 5/6 | **6/6** |
| compactions/run | 1 | 1 | 1–3 |
| **summary LLM tokens** (in/out, whole cohort) | 11,023 / 9,160 | 10,535 / 8,367 | **0 / 0** |

**Verdict.** Parity on pass rate at n=3 (the single `pi-native` failure is noise —
the same tier separated arms at 0/3 vs 3/3 in the 2026-08-28 cohort, so this is a
weak-tier reading, not a weak-engine reading). The separating axis is **cost, not
correctness**: every blackhole compaction is `fromHook=true`,
`details.compactor="blackhole"`, `usage=null` — the summary is free and
instantaneous, while both LLM engines spend ~1.7k in + ~1.5k out per compaction on
the same transcripts. On the llama.cpp box that is the difference between a
compaction pause and none.

**Config that ran** (`<trial>/.pi/pi-blackhole-config.json`):
`{memory:false, compaction:"auto", compactionEngine:"blackhole", debugLog:true}`
with the **shipped** `default` preset curve. The shipped pi-crust config differs in
three ways the A/B did not measure: `memory:true` (worker calls are *additional*
background traffic — the 0-token result is the compaction itself), the hand-tuned
`pi-crust` curve (`0.65 @32K → 0.70 @1M`), and `midRunCompaction:"off"` pinned
explicitly. Two defaults worth knowing before shipping: `midRunCompaction` scaffolds
to `"off"` (threshold compaction is evaluated at `agent_end` only — mid-turn
pressure is answered by pi's overflow path, which still routes through the hook),
and the shipped `default` curve fires at `0.90 × window` on 32K (29,491), i.e.
*after* pi's own `window − reserveTokens` trigger (22,768), so a local model with a
large `maxTokens` can overflow before the threshold is reached.

**Reproduce** (results land in `benchmarks/agent-evals/results-engine-ab/`):

```sh
PI_BENCH_CONTEXT_WINDOW=32768 ./drivers/setup-context-arms.sh
AGENT_EVALS_RESULTS="$PWD/results-engine-ab" TASK=continuity \
  PI_BENCH_ARMS="baseline pi-native blackhole" ./run-context-bench.sh 3
```

**Not yet run:** kat-coder (the box was down), `midRunCompaction: "resume"`, and
the `memory:true` worker path.
