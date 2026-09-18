# agent-evals RUNCARD — pi-crust vs opencode-crust vs dsh-crust benchmark

**Goal (user request, 2026-08-26):** benchmark the efficiency of the three harnesses on
identical tasks — with **billed tokens/cost as the primary axis** (deepseek-v4-flash via
opencode-go, cloud-billed: input $0.14/M, output $0.28/M, cacheRead $0.0028/M) — measuring
time and tokens to a working result, with **reasoning pinned HIGH across all harnesses**
(parity per the efficiency-benchmark methodology at nqawhc.github.io/articles/harness-efficiency-not-quality/;
its core lessons: hold model+task+grading fixed, only the wrapper moves; sample size matters —
<10 runs/harness "mostly measures the weather"; count subagent/child-session tokens; separate
the fixed-overhead from the work). Each harness sees the same skills (pi/opencode) and the same
(inert) MCP surface. Trials stored in `~/code/agent-evals/runs/`.

**Design (v2, 2026-08-27):** 3 tasks × 3 harnesses × 10 runs (90 trials):

- `ttt` — tic-tac-toe (React+Tailwind+Vitest): implement game logic; gate = build + fixed 7-test
  suite + headless-Chrome playability.
- `cart` — checkout pricing (pure TS): implement `computeOrder` per README (integer cents, tier
  discounts with half-up rounding, 5000¢ free-shipping boundary, heavy surcharge); gate = build +
  fixed 10-test suite (no browser) in `tasks/cart/`.
- `list` — shopping list (React+Vitest): implement list logic + wire App data-testids; gate = build
  - fixed 8-test suite + browser (add/toggle/clear/blank-ignore) in `tasks/list/`.
Each scaffold ships a STUB that compiles but fails the fixed suite (gate restores the spec and
checks specIntact). Shared token instrumentation per trial → `metrics.json`:
input/output/cacheRead/reasoning tokens, total billed cost (catalog rates), firstRequestInput
(overhead+task-prompt proxy), steps, toolCalls, subagentSessions, source, reasoning-evidence note.

**Thinking pins (v2):** pi `--thinking high`; opencode `OPENCODE_CONFIG=opencode-overlay.jsonc`
(per-model options.reasoningEffort=high — schema-verified); dsh `reasoningEffort: high` on the
`agent-default-model` patch. Residual: effective wire effort not directly observable for opencode
(the built-in provider ignores endpoint overrides); the `reasoning` column + evidence notes expose
any mismatch.

**Open questions/limitations:** dsh does not load `~/.claude/skills`; thinking-level equality is
pinned by mechanism, verified by outcome columns (pi thinking blocks / dsh reasoning-chunks /
opencode tokens_reasoning), not by wire capture.

## STATUS: COMPLETE (2026-08-26/27) — 18/18 PASS

- **Result**: all 18 trials PASS (6 per harness). Median time: **opencode 25s**, **dsh 31s**, **pi 75s**.
  Median tokens: **opencode 53.3K**, **pi 79.3K**, **dsh 146.9K** (accounting sources differ — see
  REPORT.md notes; dsh's per-chunk counting inflates its totals). Median tok/s: opencode 2173, pi 1045, dsh 5236.
- Final artifacts: `~/code/agent-evals/` (REPORT.md, results.csv, RUNCARD.md, runs/{pi,opencode,dsh}/run0-5)
  plus `REPORT.md` notes. Driver source stays at `benchmarks/agent-evals/`.
- Sandbox restored (`enabled: true`) + pi-lens config restored; OpenCode desktop app un-quarantined.

### Environment fixes made during the run (all outside harnesses)

1. `run-pi.sh`: dropped invalid `--no-startup` flag.
2. opencode-crust `opencode.jsonc`: removed `subagent_depth` (rejected by 1.15.7).
3. `~/.dsh/cordis.patch.yml`: patch id `llm` → `llm-pi-ai` (name-mismatch skip); run-dsh.sh sets
   `DSH_PERMISSION_MODE=danger-full-access`.
4. **Observer interference**: this pi session's write-time format/autofix (pi-lens) corrupts minified JS written
   in the observed tree (first pi smoke's dist broke with `Unexpected token 'else'`). Trial execution moved to
   `/tmp/agent-evals-runs` via `AGENT_EVALS_RESULTS` (see run-trial.sh/collect.sh). Plain copies into the
   observed tree are safe.
5. opencode backend: OpenCode **Desktop app** sharing `~/.local/share/opencode/opencode.db` (its gpt-5.6-luna
   session) broke CLI runs (`NOT NULL constraint failed: session_message.seq`). Fixed: quarantine app for the
   window + reset DB (backups `opencode.db.bak-bench`, `opencode.db.wedged-bench` in
   `~/.local/share/opencode/`). App restored afterwards.

### Follow-ups for next time

- dsh skills parity (`~/.claude/skills` not loaded by dsh) and thinking-level parity across harnesses were
  recorded, not equalized.
- Re-run: `AGENT_EVALS_RESULTS=/tmp/agent-evals-runs TRIAL_TIMEOUT=1800 drivers/run-all.sh` then
  `drivers/collect.sh`; copy `REPORT.md` + `results.csv` + `runs/` to `~/code/agent-evals/`.

## Layout

```
benchmarks/agent-evals/
├── scaffold/          golden Vite+React+TS+Tailwind v4+Vitest app (task spec in README.md)
│   ├── src/game.ts        STUB — agent implements createGame/makeMove
│   ├── src/game.test.ts   FIXED logic suite (gate restores it before scoring)
│   ├── src/App.tsx        UI shell wired to game.ts with data-testids
│   └── package.json       pinned deps; node_modules installed once (setup step 7), copied per trial
├── prompts/task.md    verbatim task prompt (identical for every harness/run)
├── gate/
│   └── gate-browser.mjs   headless-Chrome acceptance (X win, draw, O win, reset, post-game inert)
├── drivers/
│   ├── setup.sh           versions+installs+provider config+gold installs+smoke runs
│   ├── run-trial.sh <h> <n>  fresh dir → time(s) harness → gate → trial.json
│   ├── run-{pi,opencode,dsh}.sh   per-harness headless invocation
│   ├── gate.sh               build + vitest + browser gate → gate.json
│   ├── extract-tokens.sh <h> <trial>  usage → metrics.json (SHAPE TBD post-smoke)
│   ├── run-all.sh            15 trials sequential + collect
│   └── collect.sh            results/REPORT.md + results.csv
└── RUNCARD.md           this file
```

## Checklist (all done 2026-08-26/27)

1. ✓ Sandbox off confirmed (write test to ~/code/agent-evals).
2. ✓ `drivers/setup.sh` run (versions OK: pi 0.84.3, dsh 0.1.1-rc.2, opencode 1.15.7; pulls no-op;
   installs idempotent; dsh patch applied; gold installs; smoke triage).
3. ✓ `extract-tokens.sh` finalized to real shapes: pi `message.usage` (jsonl), opencode
   `step_finish.part.tokens`, dsh `data.chunk.usage` in zstd session (exact cwd-encoded dir name).
4. ✓ Full run: `AGENT_EVALS_RESULTS=/tmp/agent-evals-runs TRIAL_TIMEOUT=1800 drivers/run-all.sh`
   (18/18 PASS; opencode runs 1-5 re-run after DB fix).
5. ✓ `drivers/collect.sh` → REPORT.md + results.csv.
6. ✓ Results copied to `~/code/agent-evals/`.
7. ✓ Sandbox restored (`enabled: true`) + pi-lens config restored + OpenCode desktop app restored.

## Recon facts (verified pre-restart)

| item | value |
|---|---|
| model | `deepseek-v4-flash` via provider `opencode-go`, baseURL `https://opencode.ai/zen/go/v1` |
| pi token | `~/.pi/agent/auth.json` → `opencode-go.key` (sk-PFk…) |
| pi stack | pi-codeing-agent 0.84.3 global; settings.json: `defaultProvider opencode-go`, `defaultModel glm-5.2`, `defaultThinkingLevel high`, skills `["~/.claude/skills"]`, extensions incl. tool-manager/omlx, opencode-go-cache DISABLED top-level |
| benchmark flags | pi: `--model opencode-go/deepseek-v4-flash` (NOT the glm default); pin thinking the same across harnesses if possible (pi `--thinking`, opencode `--variant`, dsh `reasoningEffort`); record whatever each harness used |
| opencode | 1.15.7 (brew), config `~/.config/opencode/` (opencode-crust applied; baks exist), auth has its OWN opencode-go key (sk-4Xw…) → setup.sh replaces with pi token; `opencode models` currently errors (stale server/db) |
| dsh | 0.1.1-rc.2 global; profiles under `~/.dsh/profiles` (DSH_HOME unset → `~/.dsh`); headless = one-shot task runner with code-runtime; provider mechanics: `dsh-llm-pi-ai` adapter (pi-ai catalog; opencode-go is a catalog route) + `dsh-agent-default-model {provider, model}`; skills exist in dsh (dsh-skill-filesystem) but ~/.claude/skills parity is not yet wired — task doesn't need skills; MCP parity: pi MCP = figma only (<http://127.0.0.1:3845/mcp>, directTools:false, likely dead) — not needed for this task |
| skills parity | opencode: `skills.paths: ["~/.claude/skills"]` in opencode-crust config ✓; pi: `skills: ["~/.claude/skills"]` ✓; dsh: not wired (document, don't block) |
| CLI headless | pi `-p/--print`; opencode `run --format json`; dsh `--profile headless "<task>"` |
| env | `pi --help` warns "No models match pattern opencode-go/hy3-preview" — harmless stale enabledModels entry |

## Measurement spec (fairness)

- Fresh scaffold per trial (rsync from gold; node_modules copied) → no cross-trial contamination.
- Wall time = process start→exit from `run-trial.sh` (not gate time).
- Per-trial gate (identical for all): build+tsc green, restored vitest suite green, browser check green.
- Timeout 1800 s/trial → marked `timedOut`, scored FAIL.
- Token metric: per-harness built-in usage accounting (consistent source within a harness across its 5
  runs; cross-harness comparability best-effort — documented in `metrics.json.source`).
- Runs strictly sequential to avoid rate-limit/cache interference between harnesses.

## Loose ends

- dsh skills parity + thinking-level parity: decide post-smoke, record in REPORT notes.
- If opencode-go/deepseek-v4-flash is unavailable in any harness catalog after setup, list
  `opencode models` / dsh `--dump-config` / pi `--list-models` and adapt (custom provider block with
  the zen baseURL is the documented fallback for opencode).
- The scaffold `game.test.ts` `tsc -b` build excludes tests (tsconfig.app includes `src`, tests typecheck
  via vitest only) — verify build doesn't choke on the vitest import after install.
