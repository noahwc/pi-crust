# pi-crust trials — 2026-07-28

Record of the live measurement sessions that closed the caching and edit-format
passes, and the headless-RPC sandbox gap surfaced along the way. Raw numbers in
`benchmarks/results/`; methodology in `docs/architecture.md` §"Benchmark harness".

## Phase 5 — measure-edit-format: run, verdict clears

`benchmarks/measure_edit_format.py` ran 3 small edit-heavy exercises per model
across the opencode-go gateway set; it reports `retry_output_share` against the
>20% reorder threshold (the level above which edit format would be a bottleneck
worth omp-style hashline edits).

| model | pass | edit errors | retry-output share | verdict |
| --- | --- | --- | --- | --- |
| opencode-go/glm-5.2 | 100% | 0/3 | 0.0% | clears |
| opencode-go/mimo-v2.5-pro | 100% | 0/3 | 0.0% | clears |
| opencode-go/kimi-2.7-code | 0% | 0/0 | — | not informative (0 edit calls — died in sandbox setup; see below) |
| opencode-go/kimi-k2.7-code | 0% | 0/0 | — | same |

Where the model used `edit`, it succeeded first-try with zero retries — 0%
retry-output share, far under the >20% threshold. **No edit-format bottleneck →
omp-style hashline edits would buy nothing on this stack.** The two gateway
models that used `edit` extend the original "clears on cloud" expectation to the
opencode-go set.

### kimi follow-up → traced to a real sandbox bug

The kimi runs scored 0% with 0 `edit` calls. Added a `--tools` passthrough to
the harness and re-ran kimi constrained to `edit,read` so it couldn't fall back
to `bash`/`write` — still 0 edits, 1 turn, then silence. A one-off probe
(printed `assistant_text` + notifications + stderr) found the cause is **not a
kimi behavior** — the RPC subprocess died in sandbox setup before kimi got a
turn:

- `Sandbox initialization failed: listen EPERM: operation not permitted
  /tmp/claude/srt-mux-*.sock`
- `EPERM $HOME/.pi-lens/sessionstart.log`

Intermittent — glm-5.2 and mimo-v2.5-pro ran 5 turns and edited fine; kimi hit
the collision on both attempts. So kimi's edit rate is **still unknown** (the
runs died in setup, not in the model), which is moot for the Phase 5 verdict.
The sandbox bug itself is the real finding — tracked as `headless-rpc-sandbox`
in FUTURE.md and documented in `docs/architecture.md` §"Headless RPC sandbox
gap".

### Harness bugs fixed during the run

- **drain until `agent_settled`** — `prompt_and_collect` was draining until the
  *first* of `agent_end`/`agent_settled`; `agent_end` can fire while compaction
  retry re-streams, so the next prompt hit "Agent is already processing." Now
  drains until `agent_settled` (the true idle signal) and sends follow-ups with
  `streamingBehavior:"followUp"`.
- **per-exercise `try/except`** — a hung/non-settling exercise used to abort the
  whole run; now records as a non-pass and continues.

## Phase 3 — cache-tool-churn: resolved by measurement, keep tool-manager

The original framing ("`search_tools` → `setActiveTools()` rewrites the cached
tool segment, so drop tool-manager") was **wrong**. Two facts, verified in the
pi 0.80.10 dist + Anthropic's tool-use-caching docs:

1. pi's `wrapRegisteredTool` (`core/extensions/wrapper.js`) is cache-preserving:
   after a tool executes it diffs `activeBefore`/`activeAfter` and attaches any
   *added* names as `addedToolNames: [...]` on the tool *result* — Anthropic's
   `tool_reference`-in-conversation-history mechanism ("adding tools through tool
   search does not break your cache"; the prefix is untouched).
2. `tool-manager.ts`'s `search_tools` only *adds*
   (`setActiveTools([...activeNames, ...matches])`), never removes → it feeds the
   cache-preserving path, not a tools-array rewrite.

(Only honors on models with `supportsToolSearch: true`; pi-ai ships the flag,
Anthropic models support it per pi PR #6474. Models without it fall back to a
tools-array rewrite — but those are the weak/local models the vendored
little-coder path targets, not pi-crust's cloud-primary target.)

**Decision: keep tool-manager.** Confirmed by live cache-hit measurements
captured during the trial session (hit rate + `cacheWrite` were read from the
now-removed `cache-metrics` statusline):

- after 1 web_search, 4 turns — hit **61.0%** · read 19.3k · **write 0** (1h 0) · base in 12.3k · out 617
- after a 2nd search, 6 turns — hit **78.8%** · read 52.5k · **write 0** (1h 0) · base in 14.1k · out 1.4k

`write=0` across multi-turn sessions with tools in use is the signature of a
stable cached prefix — the regime where tool-manager churn *would* show up if it
were a problem. Hit rate climbing 61%→79% as the prefix amortized; base input
growing turn-over-turn at base rate; no re-write premiums. Architecture finding

- live data agree. No code change to `tool-manager.ts`.

## Incidental: toy builds (untracked, `.scratch/toys/`)

Two small programs built mid-session as live edits — both passed their tests
and surfaced a real sandbox EPERM (`~/.pi-crust-toys` writes blocked), which
shaped the store-path decisions:

- **todo CLI** (`todo.mjs` + `todo.test.mjs`) — JSON-persisted todo list,
  priority-sorted; 8/8 tests pass; add/list/done/clear/reset verified; store
  relocated next to the file (sandbox-writable).
- **snake** (`snake.py` + `snake.test.py`) — curses snake with `--wrap`/`--speed`;
  pure `step()` extracted for headless unit tests; 5/5 tests pass (wall hit,
  wrap, self-collision, tail-follow, food-growth) via a tiny importlib runner;
  `py_compile` OK; curses loop not driven headless (no TTY) but logic covered.

These live in `.scratch/` (gitignored); kept only as the session's live-edit
evidence, not as shipped artifacts.
