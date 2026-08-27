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
| baseline | current pi-crust (clean tree, thinking high) | - | - | - |

(Log one line per iteration; git history carries the code state — ci-crust commits only, user config leaks to ~/.pi backups.)
