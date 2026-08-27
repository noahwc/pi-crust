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
| 7 | capstone: kept config vs opencode vs dsh, ttt n=5 + cart/list n=3 | pi 35-55s | pi $0.0013-0.0016 | KEEPS (all PASS). pi now cheaper than opencode on all 3 tasks ($0.0013-16 vs $0.0020-27); opencode still 2-3× faster wall. |
| ref | attribution floor: --no-extensions + allowlist | 25s | $0.0010 | bare-pi floor ≈ opencode; the 30 npm packages (pi-xtodo/pix-ask/pi-experiences/plan-mode/goal/lens...) are the residual surface |

(Log one line per iteration; git history carries the code state — ci-crust commits only, user config leaks to ~/.pi backups.)
