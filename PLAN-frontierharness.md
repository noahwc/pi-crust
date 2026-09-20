# Plan — pi-crust improvements from FrontierHarness Eval (2026-09-19)

**Status: proposal for review.** Not yet in `FUTURE.md`. Accepted items move there
(with their why/what/where/done-when); rejected items get recorded in
`docs/architecture.md` §"Settled roadmap decisions" so they aren't relitigated.

Source: [frontier-harness-eval/eval](https://github.com/frontier-harness-eval/eval)
v1.0 (12 harness configurations, 30 tasks, model fixed at Kimi K3), the published
`results/eval-data.json`, and pi-crust's own run harness in `.eval/`.

---

## 0. Evidence base (what the numbers actually say)

| Harness (published) | pass | $/pass | median-cell cache | mean turns | mean $/success |
| --- | --- | --- | --- | --- | --- |
| Codex | 66.7% | 3.47 | 88.0% | 62.4 | 1.78 |
| DSH Creator | 63.3% | 3.28 | 84.3% | 35.7 | 0.94 |
| **Pi** | **60.0%** | **2.43** | 79.4% | **18.7** | **0.36** |
| Exo | 53.3% | **1.05** | 70.3% | 12.0 | 0.25 |
| Claude Code | 63.3% | 18.34 | 67.8% | 49.3 | 4.58 |

1. **Terminal-Bench is saturated; DeepSWE decides.** TB pass is 62–81% for *every*
   configuration. DeepSWE ranges 0–56%. Pi: 76% TB (16/21) vs 22% DeepSWE (2/9).
2. **Cost per pass is a failure-spend metric.** Pi spends $43.79 total, $37.35 (85%)
   on failures and $6.44 on its 18 successes ($0.36 each). Capping Pi's failures at
   its own median failure cost ($1.49) yields **$0.91/pass at the same 60%** — a 2.7x
   move on the published cost axis with no pass-rate risk.
3. **Failure cost concentrates in long-horizon cells.** Pi's four costliest failures
   ran 334 / 254 / 217 / 100 turns for $10.43 / $9.15 / $6.56 / $3.28; the first hit
   the 3600 s wall cap. Passing terminal-bench cells finish in 3–15 turns.
4. **Cache is not the lever.** Pi's token-weighted normalized cache is 97.2% (2nd of
   12) and every low-cache cell (regex-log 56%, log-summary 54%) is a short task where
   cache cannot pay for itself.

Consequences: the roadmap should target **failure economics and long-horizon
behavior**, not aggregate pass rate (noise floor: 1 task = 3.3 pp) and not cache.

---

## 1. P0 — make the eval track usable, then re-run it

**Why.** Run `2026-09-19-pi-crust` produced 30/30 `infra_invalid` cells: the recorded
`cmd_template` carried literal newlines (`--jobs-dir\n {jobs}`,
`--extra-docker-compose\n /work/runta-ca-overlay.yaml`) and `run-trials.sh`'s
`render()` shell-quotes substituted placeholders, so `if [ "{suite}" = "datacurve" ]`
rendered as `"'datacurve'" = "datacurve"` (always false → every DeepSWE task took the
Harbor branch). Both branches died in ~1 s with exit 126. Zero valid cells, 30 wasted
restores, and `run.json` now pins the broken template so the run id cannot be resumed.

**What.**

1. Already fixed in this session: template quoting + one-line rule in
   `.eval/run-smoke.sh` / `.eval/RUN.md`; `.eval/preflight-datacurve-images.sh`
   (validates all 9 corpus image refs on one throwaway restore);
   `run-trials.sh` `prepare_image()` local repair (reject unusable corpus refs, fall
   back to workspace metadata, log `IMAGE REF SUBSTITUTED`, `FH_IMAGE_FALLBACK=0`).
2. Re-run under a **new run id** (the old one is unresumable by design) and keep the
   failed run's `trials/` as the record of what happened.
3. Add the **matched control** the skill requires: stock `pi` (the published
   `pi-responses` shape) on the same OpenCode Go route, same checkpoint, same egress
   policy. Without it, a pi-crust delta is confounded with route/window differences.
4. Record the harness-side knobs in the run manifest (`PI_CRUST_CONTEXT_WINDOW`,
   `PI_CRUST_MAX_TOKENS`, thinking level, package pins) — the eval's comparability
   rules only hold if the harness configuration is auditable.

**Where.** `.eval/` (`RUN.md`, `run-smoke.sh`, new `run-eval.sh` that owns the
template + preflight + resume logic so no human ever pastes a `--cmd`).
**Done when** one 30-task run completes with 0 `infra_invalid` cells and the control
run exists beside it.
**Cost.** ~$40–60 in benchmark-priced tokens per full run at the published Pi rates.

---

## 2. P1 — long-horizon failure economics (the actual scoring lever)

**Why.** §0.2/§0.3: 85% of Pi's spend is failures, and the failures that hurt are
100–334-turn runs that end in a wall-clock timeout. pi-crust ships a stop-loss
(`pi-stop`) but nothing that notices *lack of progress*: a stalled agent keeps buying
tokens until the task's own timeout.

**What.** A `no-progress watchdog` extension:

- Track progress signals per turn: file mutations in the workspace, test/verifier exit
  codes changing, the instruction being re-read, distinct files touched.
- N consecutive stalled turns (tunable, start ~12) → inject one structured nudge:
  re-state the task's success condition, run the task's own tests, name the current
  hypothesis and the evidence for it.
- A second stalled window → stop with a structured handoff (what was tried, what the
  tests say, where the state lives) instead of burning to the wall.
- Must be inert on short tasks: a task that finishes in <15 turns never triggers it.

**Where.** `extensions/` (+ `install.sh` copy line, `tests/`), settings block for the
thresholds, `docs/architecture.md` entry.
**Done when** re-running the four costliest DeepSWE cells shows lower cost with no lost
passes — i.e. the cells that pass still pass. Cheapest experiment available: 4 cells,
~$30.
**Risk.** Early stop can convert a would-pass into a fail. Mitigation: nudge before
stop, and gate the change on "no pass lost" rather than on cost alone.

---

## 3. P1 — stop hand-declaring context windows; measure them

**Why.** The 2026-09-19 change made opencode-go `modelOverrides` opt-in, which removes
the self-inflicted 32K cap on cloud routes. What remains is that the *real* limit is
still a hand-tuned constant (`PI_CRUST_CONTEXT_WINDOW`), i.e. the same guess the eval
just exposed. The eval measures the harness on whatever route it is installed against,
so a wrong guess is a silent, route-specific handicap on exactly the long-horizon cells
that decide the score.

**What.** A boot-time probe: send one request that is deliberately larger than the
declared window (or read provider metadata when it is trustworthy), interpret the
provider error, and write the observed limit into the model override (or into a
`.pi/` cache that the next install reads). Inconclusive probe → keep registry values and
say so. Report the result in the install log, one line, so a wrong window is visible
instead of inferred.

**Where.** `extensions/` (probe + cache), `install.sh` (invoke/consume, keep the env
knobs as the manual override).
**Done when** a fresh install prints the measured window per opencode-go model, and the
probe's verdict matches the gateway's rejection threshold on a deliberately oversized
request.
**Risk.** A probe costs one request per model per change; cache it, probe lazily
(first use), never on boot for every model.

---

## 4. P2 — per-session cost/cache telemetry that matches the benchmark's accounting

**Why.** The published accounting is per-call: fresh input, cache read, cache write,
turns, wall time, priced with a frozen table. pi-crust can already produce this from
pi's JSONL (the eval adapter does), but only inside a Runta trial. Without a local
equivalent, every stack change needs a paid eval run to see its cost effect.

**What.** A session-summary extension writing one JSON record per session
(turns, fresh/cached input, output, cache-write, estimated cost at a pinned price
table, wall time) to `~/.pi/agent/telemetry/`, plus a tiny reporter that aggregates a
directory of records into the benchmark's field names. Then the local loop (little-coder
box + cloud route) can be checked for cost/cache regressions for free.

**Where.** `extensions/` + a script under `benchmarks/`.
**Done when** a local session's numbers reproduce the eval's `cost_first_cold_usd` /
`cache_hit_rate_normalized` for the same trial within rounding, and
`benchmarks/BENCH.md` documents the mapping.
**Not doing:** any cache-tuning work. §0.4 says pi-crust is already at/above the field.

---

## 5. P3 — housekeeping surfaced during this review

- **Release/version call.** `PI_CRUST_VERSION` is still `0.5.0` while the Unreleased
  section now carries behavior-affecting changes (opt-in overrides, a dropped package).
  Decide: bump to `0.6.0` and tag, or keep accruing.
- **Parity-doc drift.** `docs/{claude,opencode,copilot}-equivalent.md` still list
  `atlas-vision-mcp` (replaced by `pi-vision-handoff` 2026-08-27). The update-notifier
  rows were corrected in this session.
- **Smoke coverage for `models.json`.** The opencode-go mutator is the most
  config-destructive thing `install.sh` does (it deletes stale values), and
  `tests/installer.smoke.test.mjs` cannot see it. Add a fixture-driven test for the
  mutator's three cases: no knob (stale stripped, user values kept), knob (applied,
  legacy replaced, user value not overwritten), unmatched per-model knob (warns).
- **`.eval/` is untracked.** Decide: commit it (harness + evidence, ~2.7 MB of task
  metadata plus runs) or add it to `.gitignore` and keep only `RUN.md` in-tree.
- **`FUTURE.md` `benchmark-baseline` is superseded** by this track; fold it in rather
  than keeping two benchmark stories.

---

## 6. Explicitly not doing

| Item | Why not |
| --- | --- |
| Cache hit-rate work | Pi is 2nd of 12 (97.2% normalized); low-cache cells are short tasks where cache cannot pay. |
| Terminal-Bench optimization | 62–81% for every configuration — no harness differentiates there; passes take 3–15 turns. |
| Chasing aggregate pass rate | Noise floor is 3.3 pp per cell; the published gap Pi→Codex is 2 cells. Gate on task-level deltas + cost per pass. |
| Leaderboard placement | New runs are `methodology_comparable: false` by design (baseline egress policy unrecorded). Use the set as an internal A/B, not a rank. |

---

## 7. Decisions needed from you

1. **P0 scope**: full 30-task re-run plus a matched control run (≈$80–120 total), or a
   6-cell subset first (2 TB + 4 DeepSWE) to validate the plumbing for ~$25?
2. **P2 ordering**: is the long-horizon watchdog worth building before the eval track is
   proven end-to-end, or should telemetry (§4) come first so its effect is measurable
   locally?
3. **P3 release**: bump to 0.6.0 with the current Unreleased section, or keep it open?
