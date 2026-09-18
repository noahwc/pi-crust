# llama.cpp gateway performance (pi-crust)

Measured context: `llama.cpp/kat-coder` on the box (n_ctx 32768, IQ4_XS, q8_0 KV,
batch 2048 / ubatch 512, `--reasoning-budget 8192 --reasoning-preserve`), pi 0.84.3.

## Cost structure (what the numbers say)

| | flash (opencode-go) | kat-coder (llama.cpp box) |
| --- | --- | --- |
| continuity trial (4 modules) | 40–100 s | 341–677 s |
| bottleneck | API latency / gateway | **decode tokens/s + re-prefill on KV miss** |

On llama.cpp the dominant costs are (1) per-token decode (unavoidable), and
(2) **re-prefill of the whole prompt whenever the token prefix changes** — a
compaction, a model switch, a `/fresh`, or a tool-list change each re-prefill
KB→MB of cached prompt at decode speed. KV slots are only reused when the
prompt prefix matches the previous request byte-for-byte (llama.cpp keys slots
on tokens, not on pi's cache bookkeeping — pi does not send `cache_prompt` or
manage slots, and the box serves one request at a time).

## What invalidates llama.cpp KV reuse (pi-side levers)

| Event | Effect on the box |
| --- | --- |
| **Tool-list change** (mid-session `search_tools` add, MCP late-registration) | Tools sit between system and conversation; rewriting them invalidates the prefix from tools onward → full conversation re-prefill. llama.cpp compat does **not** set `supportsToolSearch` (verified: 0 hits in `llama/provider.js`), so pi's cache-preserving `addedToolNames` path is NOT honored here — it falls back to a tools-array rewrite. **Rule: fix the active tool surface at session start on the box.** |
| **Compaction** | Full re-prefill (system + summary + kept messages). Frequency is *the* tuneable: raise `compaction.reserveTokens` → earlier compaction (bad: more prefills); lower it → later, fewer (good) but less output headroom — risk of mid-generation KV-full ("Context size has been exceeded", now caught by the overflow patch → compact-and-retry, which itself is a full re-prefill). |
| **Model switch** (`/model`) | Different model → different KV → cold. Also: the box has **two warm instances** (full GGUF id + `kat-coder` alias) — double VRAM; use one alias consistently. |
| **`/fresh`** | Purpose-built to drop provider stream state (stale KV, wedged cache) — use only when wedged; otherwise it's a paid re-prefill. |
| Thinking replay | `--reasoning-preserve` keeps prior reasoning in the replay — stable across turns (reused), but grows the prefix every thinking turn. `--reasoning-budget 8192` bounds it per turn. |

## Levers, best first (all default-off until the A/B below says otherwise)

1. **Stable tool surface on the box** — dock or park new tools before the session
   (`tool-manager`), avoid mid-session `search_tools` on llama.cpp. Biggest
   divisor of re-prefills after compaction.
2. **One alias** — load `kat-coder` (not the full GGUF id); never alternate.
3. **Compaction cadence** — per-box
   `PI_CRUST_RESERVE_TOKENS=6000 ./install.sh` (threshold 26768 vs 22768 → fewer
   compactions → fewer full prefills; watch output headroom).
4. **Output cap** — `PI_CRUST_LLAMA_MAX_TOKENS=8192` (vs 12288): less decode,
   less KV growth; kat-coder's 8K reasoning budget still fits.
5. **Continuity** — `/resume` (stable session id + warm KV), avoid `/fresh`
   unless wedged.
6. **Reasoning budget** (box-side, outside pi-crust) — the preset's
   `--reasoning-budget` governs how much the model "thinks"; dropping it to 4096
   trades quality for decode+KV.

## A/B protocol (`drivers/llama-perf-ab.sh`)

Variant = {reserve, maxTokens} × n trials (baseline arm, TASK=continuity,
PI_BENCH_MODEL=llama.cpp/kat-coder, thinking off; the box must be otherwise
idle — sequential, not concurrent with other cohorts):

| variant | `reserveTokens` | `maxTokens` (llama.cpp override) | hypothesis |
| --- | --- | --- | --- |
| current | 10000 | 12288 | baseline (compactions observed 1/run) |
| lean | 6000 | 8192 | ≥0 fewer compactions/prefills, shorter elapsed, pass must hold |

Readout: `gate.pass`, `gate.compactions`, `trial.elapsedSeconds`. Settings are
backed up and restored per trial so no machine state leaks.

### A/B result (2026-08-29, kat-coder, TASK=continuity, baseline arm, n=2)

| variant | reserve | maxTokens | pass | compactions (avg) | elapsed (avg) |
| --- | --- | --- | --- | --- | --- |
| current | 10000 | 12288 | 2/2 | **2.5** (3, 2) | 549s (657, 441) |
| lean | 6000 | 8192 | 2/2 | **1.0** (1, 1) | **430s** (425, 436) |

Lean: compactions 2.5→1.0 (threshold 26768 vs 22768 — the task finishes under the
bar instead of paying 1–2 full re-prefills), elapsed −22%. Output headroom drops
to 6K — acceptable for this task; the overflow patch remains the cliff-guard if a
turn overshoots. n=2; re-run before adopting box-wide, and watch `eligibility`
on longer tasks. Adoption path: `PI_CRUST_RESERVE_TOKENS=6000
PI_CRUST_LLAMA_MAX_TOKENS=8192 ./install.sh` on the box (settings are backed
up/restored by the script — no machine state leaks).
