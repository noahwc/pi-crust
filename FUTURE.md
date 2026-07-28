# Future Work

Implementation-ready roadmap for pi-crust. Written 2026-07-27 from two
comparative audits — [little-coder](https://github.com/itayinbarr/little-coder)
and [oh-my-pi](https://github.com/can1357/oh-my-pi) — plus the 25-package
upgrade pass.

Every item carries **why / what / where / done when** so it can be picked up
cold. Items are tagged by which audit produced them: **[LC]** little-coder,
**[OMP]** oh-my-pi, **[LC+OMP]** both flagged it independently.

Work top-down: `measure-edit-format` gates the strategic decision, and the P1
rigor block gates everything else being safe to ship.

---

## 0 · Baseline as of 2026-07-27

| | |
| --- | --- |
| pi (Homebrew) | `0.81.1` |
| pi-tui | `0.81.1`, resolved dynamically to match pi |
| Node | `26.0.0` |
| Packages | 25, all exact-pinned in `install.sh` |
| Security | 0 high/critical (39 total: 1 low, 38 moderate) |
| Tests | `extensions/tool-manager.test.mjs`, 17 assertions — the only test file |
| CI | none |
| LICENSE | none |

Minimum pi is **0.80.8**, enforced numerically in `install.sh`. Below that,
`pi-llama-cpp` fails on missing `readStoredCredential`, and several extensions
fail importing `@earendil-works/pi-ai/compat`.

### Map of `install.sh` (541 lines)

| Lines | Section |
| --- | --- |
| 21–40 | pi version gate (`>= 0.80.8`) |
| 45–52 | `pi_tui_version` resolution (falls back to `~<minor>.0` when pi-tui skipped a release) |
| 58–106 | the 25 package pins |
| 127–190 | **Pi runtime alignment** — rewrites `~/.pi/agent/npm/package.json` |
| 219–261 | LSP servers + qmd via `_global_install` |
| 263–310 | token-efficiency config + pi-sandbox `allowRead` widening |
| 311–334 | stale-file cleanup for dropped packages |
| 420–471 | little-coder vendoring (`LC_REF`, line 435) |
| 495+ | Claude Code compat shim, agents dir, summary |

### Environment gotchas — read before touching the installer

- **`.npmrc` has `min-release-age=1`.** Releases younger than 24h are
  uninstallable. Repo npm operations must pass
  `npm_config_userconfig="$script_dir/.npmrc"`; the ambient global config is
  stricter and will silently differ.
- **npm's ambient global prefix is wrong on this machine** (it points into
  Zed's agent directory). `_global_install` must set `npm_config_prefix`
  explicitly — do not rely on `npm root -g`.
- **Caret semver on 0.x is not what you expect.** `^0.80.0` means
  `>=0.80.0 <0.81.0`. A package peering `^0.80.0` does *not* support pi 0.81.1.
- **Two packages emit ERESOLVE warnings and that is expected.**
  `pi-sandbox@0.6.x` peers `^0.80.0`; `pi-stop@1.3.0` peers `^0.74.0`. Both work
  at runtime via the overrides. `npm audit fix` needs `--legacy-peer-deps`
  because of pi-stop.
- **npm rejects an override that conflicts with a direct dependency**
  (`EOVERRIDE`). The working pattern is the `"$name"` self-reference form with
  matching exact deps — that is why the alignment block writes both.
- **`pi-lens` depends on pi-tui `^0.80.2` as a regular dependency, not a peer**,
  so it silently nests an older copy. The alignment block's nested-copy removal
  loop exists for this; don't delete it.
- **`@mariozechner/*` → `@earendil-works/*`** aliases are installed as `npm:`
  deps so older extensions resolve onto the active runtime.

### Maintenance queue (do first, it's cheap)

Six releases were blocked by `min-release-age` during the last upgrade and are
now eligible:

```
@tintinweb/pi-subagents  0.14.2 → 0.14.3
@narumitw/pi-goal        0.24.0 → 0.27.2
@narumitw/pi-plan-mode   0.24.0 → 0.27.0
@xaccefy/pi-xtodo        0.5.4  → 0.5.6
pi-agent-browser-native  0.2.71 → 0.2.72
pi-sandbox               0.6.0  → 0.6.1
```

The goal/plan-mode jumps are three minors — read their changelogs.

---

## 1 · Audit A — little-coder

A curated pi extension bundle aimed at small local models: ~33 extensions,
30 skills, ~50 test files, a benchmark suite with two accepted Terminal-Bench
2.0 leaderboard entries, and CI. Apache-2.0. We already vendor four of its
extensions (`read-guard`, `output-parser`, `quality-monitor`,
`context-watchdog`) at `LC_REF=v1.11.0`.

### What it does better

**Engineering rigor — the largest gap.**
1. Ships LICENSE *and* NOTICE, listed in `package.json:files`. We have neither,
   while fetching and `sed`-patching its Apache-2.0 source into the user's
   `~/.pi/agent/extensions/`. → `add-license-notice`
2. ~50 test files under `vitest run`, `pytest`, and `tsc --noEmit` — including
   tests for the exact subsystems we vendor (`intervention.test.ts`,
   `watchdog.test.ts`, `shell-write.test.ts`). We have 17 assertions in one
   file. → `test-installer`
3. Publish + pages CI workflows. We have no `.github/` at all. → `add-ci`
4. Our most load-bearing artifact — 26.5 KB of bash mutating global state — has
   zero tests, no shellcheck, no dry-run. → `test-installer`
5. A versioned npm package with `--update`. We have no version, no releases, no
   CHANGELOG, so "which pi-crust do you have" is unanswerable. →
   `versioning-releases`
6. `npm uninstall -g little-coder`. Our global mutations are one-way. →
   `add-uninstall`

**Determinism and context budget.**
7. Launches pi with `--no-extensions` and wires in exactly its bundle — "the set
   that loads is the set that ships" — for a stable ~7k cold start. We rely on
   pi auto-discovery over `settings.json` plus every subdir of
   `~/.pi/agent/extensions/`, so unrelated global installs and stale vendored
   dirs change behavior. Our own README documents this hazard. →
   `cold-start-budget`, `session-ux-affordances`
8. We publish no cold-start token budget, despite token efficiency being a
   stated selection criterion. → `cold-start-budget`
9. Its small-model extensions auto-disable per model. Ours is
   `PI_CRUST_LOCAL_HARDENING=1 ./install.sh` — reinstall to toggle. →
   `runtime-hardening-toggle`

**Missing capability classes.**
10. A command-level permission gate that runs *before* pi's confirmation, judges
    **every segment of a chain** (`ls && rm -rf /` refused on the `rm`), and
    **refuses shell writes** (`>`, `>>`, `tee`, `dd of=`) so models can't
    clobber files behind the Write/Edit tools — tunable, and unit-tested. We
    have only pi-sandbox, a *filesystem* allowlist at the OS layer, which
    cannot express "this command shape is disallowed". → `command-permission-gate`
11. 30 skill files (14 per-tool usage, 3 protocols — `cite_before_answer`,
    `research_protocol`, `task_decomposition` — and 13 algorithm primers) plus
    `skill-inject`/`knowledge-inject` extensions that *select* and inject them
    dynamically. We only symlink the user's `~/.claude/skills`; if they have
    none, there's no scaffolding. → `ship-skills`
12. `evidence` + `evidence-compact` (a compaction-aware evidence ledger), an
    `evidence_add` tool, and a cite-before-answer protocol. We have nothing, and
    `pi-autoresearch` is off by default. → `evidence-ledger`
13. A `checkpoint` extension. Ours is an open gap in the README since pi-chrono
    was removed. → `checkpoint-rewind`
14. Persistent `prompt-history`, `/extensions` provenance introspection,
    `shortcuts-help`, `finalize-warn`. (We *do* cover `turn-cap`≈pi-stop,
    `tool-gating`≈tool-manager, `update-notice`≈updates.ts.) →
    `session-ux-affordances`
15. `models.json` with layered user override
    (`$LITTLE_CODER_MODELS_FILE` → `$XDG_CONFIG_HOME` → `~/.config`), per-model
    profiles (context limit, thinking budget, temperature, benchmark
    overrides), live llama.cpp `n_ctx` auto-detection via `/props`, and
    documented LAN serving. We hardcode `127.0.0.1:8010` and `:8090`. →
    `model-profiles`

**Evaluation.**
16. Four benchmark families with reproduction docs and two accepted
    Terminal-Bench 2.0 entries. We have an adapted harness (`polyglot.py`,
    `rpc_client.py`), two runner *stubs* per `BENCH.md`, and one 2026-07-20
    report against a 9B local model — not the cloud configuration we target. →
    `benchmark-baseline`
17. Our 25-package upgrade was validated by boot + 17 unit tests. Nothing
    measures whether agent quality regressed. → `benchmark-baseline`

**Vendoring and supply chain.**
18. Our vendoring `curl`s from raw.githubusercontent at a pinned tag and
    `sed`-patches: no checksums, network required, silent breakage if upstream
    moves paths. We take 4 of ~33 extensions and the pin (`v1.11.0`) already
    trails upstream (`v1.12.0`). → `harden-vendoring`
19. Our blast radius is 25 independently-maintained packages (783 audited, 38
    moderate advisories, peer mismatches needing overrides). little-coder owns
    its extensions and depends on pi alone. Inherent to the design center — but
    it raises the bar on items 2–4 and 16.

**Documentation.**
20. `docs/architecture.md`, `extensions.md`, benchmark reproduction docs, an ACP
    doc. We have one 21 KB README carrying everything; nothing documents our own
    layering. → `architecture-doc`

### Decision: do not rebase onto little-coder

Recorded so it isn't relitigated:

1. It pins `@earendil-works/pi-coding-agent: ^0.79.4` (lockfile 0.79.4). We
   require >= 0.80.8. Rebasing moves pi backwards two minors and re-breaks the
   `readStoredCredential` bug.
2. Its `--no-extensions` default is exactly the delivery mechanism we use
   (`~/.pi/agent/settings.json`). Recovering our packages needs
   `--with-pi-extensions`, which upstream documents as forfeiting the guarantee
   that makes little-coder valuable — yielding little-coder minus its core
   benefit, plus our 20k+ cold start.
3. Duplicate subsystems collide on tool names (pi requires uniqueness):
   plan-mode, subagents/`dispatch`, deep-research, browser, tool-gating,
   turn-cap, thinking-budget, llama-cpp-provider, branding.
4. Its permission gate blocks any command outside a safe-prefix allowlist —
   incompatible with pi-lens spawning LSPs, `npm rebuild`, `gh`, `rg`.
5. It auto-disables its small-model extensions on cloud models, which is our
   target configuration.

This would only flip if pi-crust repositioned to small local models as primary
— and even then the answer is "use little-coder directly," not rebase.

---

## 2 · Audit B — oh-my-pi (omp)

**A hard fork of the same pi-mono upstream, rebuilt as a product.** MIT, 20.2k
stars, Bun >= 1.3.14, config dir `~/.omp/`, scope `@oh-my-pi/*`, binary `omp`.
32 built-in tools, 40+ providers, 14 LSP ops, 28 DAP ops, ~55k lines of Rust
across 4 crates, 128 docs, Bazel CI, per-platform native artifacts.

Roughly 19 of our 25 packages have a better-integrated built-in there. It is not
a rebase target — it's a *replacement*. See `evaluate-omp-adoption`.

### Capabilities we have nothing for

- **Hashline edits** — patches anchored on content hashes; the model points at
  anchors instead of retyping lines, and stale anchors are *rejected* rather
  than misapplied. Published deltas: Grok Code Fast 1 6.7% → 68.3% pass, Grok 4
  Fast −61% output tokens, MiniMax 2.1×, Gemini 3 Flash +5pp. →
  `measure-edit-format`
- **`ast_grep` / `ast_edit`** — structural query and rewrite over 50+
  tree-sitter grammars with preview→apply. → `structural-edit`
- **`eval`** — persistent Python *and* JS kernels sharing a prelude, either able
  to call back into agent tools over a loopback bridge. → `code-exec-tool`
- **Advisor model** — a reviewer on its own context and model reads every turn
  and injects inline notes. Our closest is the vendored `quality-monitor`
  heuristic.
- **Time-travelling stream rules** — a regex match aborts the stream mid-token,
  injects the rule, and retries from that point, so rules cost no context until
  they fire and survive compaction. We pay full context tax for every AGENTS.md
  rule, always.
- **Config inheritance** — reads rules, skills and MCP servers already on disk
  from `.claude`, `.cursor`, `.windsurf`, `.gemini`, `.codex`, `.cline`,
  `.github/copilot`, `.vscode`, in native shape. → `config-inheritance`
- **Git as a first-class surface** — `omp commit` splits into dependency-ordered
  atomic commits; conflicts resolve by writing `@ours`/`@theirs`/`@base`. →
  `git-workflow`
- DAP debugger, collab relay, ACP, `pr://`-style URI schemes, native in-process
  ripgrep/shell/tree-sitter, plugin marketplace — **accepted gaps, not
  planned** (see below).

### Where we have something but materially weaker

| Capability | omp | pi-crust | → |
| --- | --- | --- | --- |
| LSP | `lsp` tool, 14 agent-callable ops; rename via `workspace/willRenameFiles` | pi-lens: diagnostics feedback only | `lsp-ops-gap` |
| Subagents | worktree-isolated, **schema-validated** returns, peer messaging, `hub` supervision | @tintinweb/pi-subagents | — |
| Web search | 25 backends + site-aware extraction + NVD/OSV/CISA KEV | pi-web-access | — |
| Model routing | roles, fallback chains on 429/quota, credential rotation, path-scoped model sets | one default model | `model-role-routing` |
| Review | parallel reviewer subagents, P0–P3 + confidence, ship/no-ship verdict | pi-slopchop annotations | `review-verdict` |
| Compaction | `snapcompact` **with a SQuAD eval suite** | stock pi compaction | — |
| Prompt tuning | maintained per-model artifacts + probe scripts | none | `prompt-tuning-artifacts` |
| Tool budget | 32 tools, `--tools` pinning, rare ones behind `xd://` | 25 packages all loaded | `cold-start-budget` |

### Where pi-crust is genuinely ahead

For honesty, and because these are the things an adoption decision would spend:

- **Substrate currency** — we track upstream pi directly (0.81.1 today). omp
  forked at pi-mono `b21b42d` (2026-03-22) and re-syncs by hand.
- **Composability** — 25 independently-versioned, independently-owned packages;
  any one is swappable in `install.sh`. omp is one vendor's opinion,
  all-or-nothing.
- **Blast radius** — our fix for a bad extension is a version bump; omp's is an
  upstream issue and a release wait.
- **Ecosystem access** — we can use the whole npm `pi-*` ecosystem. omp renamed
  the scope, moved discovery to `.omp/`, and diverged on tool-parameter schemas,
  so pi extensions don't drop in.
- **Local models** — pi-llama-cpp + oMLX + our port wiring is more deliberate
  than omp's generic OpenAI-compatible provider list.

---

## 3 · Backlog index

27 open items. Tier order is execution order.

| Tier | id | Source | Blocked by |
| --- | --- | --- | --- |
| T0 | `measure-edit-format` | OMP | — |
| P1 | `test-installer` | LC | — |
| P1 | `add-ci` | LC | — |
| P1 | `add-license-notice` | LC | — |
| P1 | `add-uninstall` | LC | — |
| P1 | `harden-vendoring` | LC | — |
| T1 | `evaluate-omp-adoption` | OMP | `measure-edit-format` |
| T1 | `lsp-ops-gap` | OMP | — |
| T1 | `structural-edit` | OMP | — |
| T2 | `command-permission-gate` | LC | — |
| T2 | `ship-skills` | LC | — |
| T2 | `code-exec-tool` | OMP | — |
| T2 | `model-role-routing` | OMP | `model-profiles` |
| T2 | `model-profiles` | LC | — |
| T2 | `config-inheritance` | OMP | — |
| T2 | `runtime-hardening-toggle` | LC | — |
| T2 | `checkpoint-rewind` | LC | — |
| T3 | `benchmark-baseline` | LC+OMP | — |
| T3 | `cold-start-budget` | LC+OMP | — |
| T3 | `evidence-ledger` | LC | `ship-skills` |
| T3 | `session-ux-affordances` | LC | — |
| T3 | `versioning-releases` | LC | — |
| T3 | `review-verdict` | OMP | `ship-skills` |
| T3 | `git-workflow` | OMP | — |
| T3 | `prompt-tuning-artifacts` | OMP | `benchmark-baseline` |
| T3 | `architecture-doc` | LC | — |
| T3 | `little-coder-interop` | LC | — |

---

## 4 · T0 — the measurement that gates the strategy

### `measure-edit-format` **[OMP]**

**Why.** See hashline above. We use stock pi edit and have **zero data** on its
failure rate.

**What.** Instrument a real session: count `edit` calls, string-not-found
failures, retry loops, and output tokens burned on retries. Run one frontier
model and one cheap/local model — the gap is model-dependent and the
cheap-model case is where it hurts.

**Where.** `benchmarks/polyglot.py` + `rpc_client.py`; `pi-token-burden` is
already installed for token accounting.

**Done when.** There's a number in this file. If retries eat >20% of output
tokens, edit format is the bottleneck and no amount of package curation
compensates — that finding reorders everything below it.

---

## 5 · P1 — rigor (a 26.5 KB script that mutates global state, untested)

### `test-installer` **[LC]**
**Why.** `install.sh` rewrites `~/.pi/agent/npm/package.json`, `settings.json`,
`mcp.json` and `sandbox.json` on every run, with zero tests.
**What.** Extract the inline `node -e` mutators into importable units, cover
with `node --test`, add `shellcheck`, add `--dry-run`.
**Done when.** Every mutator has an idempotency test (run twice, same result)
and the script passes shellcheck clean.

### `add-ci` **[LC]**
**What.** A workflow running `node --test` over `extensions/` plus the new
installer tests, and `shellcheck install.sh`.
**Done when.** Green on push and PR.

### `add-license-notice` **[LC]**
**What.** LICENSE for pi-crust; NOTICE crediting itayinbarr/little-coder
(Apache-2.0); attribution in installer output; document the derivative
patching.

### `add-uninstall` **[LC]**
**What.** `uninstall.sh` reversing, in dependency order: pi packages, vendored
extensions, injected settings/mcp/sandbox keys, npm overrides in
`~/.pi/agent/npm/package.json`, global helper pins, shell-profile exports.

### `harden-vendoring` **[LC]**
**Where.** `install.sh` 420–471, `LC_REF` at 435.
**What.** Checksum each fetched file, fail loudly on mismatch or missing path,
bump `LC_REF` v1.11.0 → v1.12.0, replace the brittle `sed` tool-name patching
with a checked transform that errors when the expected pattern is absent.

---

## 6 · T1 — highest-leverage capability gaps

### `evaluate-omp-adoption` **[OMP]** — blocked by `measure-edit-format`
Decide: replace pi-crust with an omp config repo, or keep the stack and close
gaps. The trade is composability + ecosystem + upstream currency against
hashline + native core + LSP/DAP + eval + rigor. Adopting omp deletes
pi-crust's reason to exist; that may still be right.
**Done when.** A decision section lands in this file, like the little-coder one.

### `lsp-ops-gap` **[OMP]**
**Why.** pi-lens only *reports* diagnostics. We can be told about errors; we
can't navigate or refactor.
**What.** Survey npm for a pi extension exposing LSP navigation as tools. If
none, write `extensions/lsp.ts` over the servers the installer already
provisions (`install.sh` 252–259: typescript-language-server,
vscode-langservers-extracted, yaml-language-server).
**Done when.** `references`, `rename`, and `code actions` are callable tools,
with rename routed through `workspace/willRenameFiles`.

### `structural-edit` **[OMP]**
**Why.** No structural search or rewrite — codemods are hand-rolled
`str_replace`.
**What.** Wire the ast-grep CLI as an MCP server via the already-present
`pi-mcp-adapter`, or a thin local extension. Keep preview-then-apply — blind
structural rewrites are worse than none.

---

## 7 · T2 — worth doing

### `command-permission-gate` **[LC]**
**Why.** pi-sandbox enforces filesystem allowlists only; nothing stops a model
writing files via shell redirection.
**What.** Layer little-coder's permission-gate + write-guard above pi-sandbox:
safe-prefix allowlist, judge *every segment* of a chained command, refuse `>`,
`>>`, `tee`, `dd of=`.
**Careful.** Our stack legitimately needs broad shell (LSP spawns, `npm
rebuild`, `gh`, `rg`). Tune the allowlist against a real session before
enabling by default — this is the item most likely to cause daily friction.

### `ship-skills` **[LC]**
Per-tool usage skills plus protocol skills (task decomposition, research,
cite-before-answer). Consider a skill-inject style selector so they cost no
context when irrelevant. Unblocks `evidence-ledger` and `review-verdict`.

### `code-exec-tool` **[OMP]**
Look for an existing pi REPL extension; otherwise a local extension holding a
long-lived python/node process with state preserved across calls.

### `model-role-routing` **[OMP]** — blocked by `model-profiles`
Roles (`default`/`smol`/`slow`/`plan`/`commit`), per-role fallback chains that
take over on 429/quota with cooldown restore, round-robin credentials with
session affinity and per-key backoff, path-scoped model sets. First determine
what pi 0.81 supports natively vs. what needs an extension.

### `model-profiles` **[LC]**
Replace hardcoded llama.cpp `127.0.0.1:8010` and oMLX `:8090` with layered
user-overridable config (little-coder's pattern: env var → `$XDG_CONFIG_HOME`
→ `~/.config`), add per-model profiles (context limit, thinking budget,
temperature), live llama.cpp `n_ctx` detection via `/props`, and document
LAN/base-URL overrides. Supersedes the old FUTURE.md note about
`pi-smart-router`.

### `config-inheritance` **[OMP]**
Discover at minimum `AGENTS.md`, `.claude/`,
`.github/copilot-instructions.md`, and existing MCP server declarations,
instead of reading only what our installer writes.

### `runtime-hardening-toggle` **[LC]**
Replace install-time `PI_CRUST_LOCAL_HARDENING` with a runtime toggle that
auto-disables the vendored interceptors for large/cloud models.

### `checkpoint-rewind` **[LC]**
Resolve the documented README gap (no checkpoint/rewind since pi-chrono was
dropped) by evaluating little-coder's `checkpoint` extension vs. an ecosystem
package.

---

## 8 · T3 — worthwhile, not urgent

### `benchmark-baseline` **[LC+OMP]**
Turn `benchmarks/` into a repeatable baseline for the *cloud* config we ship
(Polyglot subset first; `tau_bench.py` and `mcp_atlas.py` are stubs per
`BENCH.md`) and gate package upgrades on it.

### `cold-start-budget` **[LC+OMP]**
Measure and document the cold-start context footprint, and assert at boot that
the loaded extension set matches what the installer intended, so stale or
unrelated global extensions get detected.

### `evidence-ledger` **[LC]** — blocked by `ship-skills`
Vendor little-coder's `evidence` + `evidence-compact` (compaction-aware
evidence ledger, `evidence_add` tool) alongside the four already vendored, or
write a local equivalent; pair with a cite-before-answer skill.

### `session-ux-affordances` **[LC]**
Persistent `prompt-history`, `/extensions` provenance introspection,
`shortcuts-help`, `finalize-warn`. The provenance item is the valuable one — it
directly supports `cold-start-budget` by making the actually-loaded extension
set visible.

### `versioning-releases` **[LC]**
A version constant echoed by `install.sh`, a CHANGELOG, and git tags, so a
broken machine can be correlated with a known-good state. Decide whether to
publish or stay clone-and-run.

### `review-verdict` **[OMP]** — blocked by `ship-skills`
Parallel reviewer subagents over a branch / commit / uncommitted work, P0–P3
with confidence, ship-or-not verdict. Build on `@tintinweb/pi-subagents` plus
the existing `~/.pi/agent/agents/pi-crust/auditor.md`.

### `git-workflow` **[OMP]**
Ship at least the atomic-commit-splitting half as a slash command or skill:
dependency-ordered commits, cycles rejected, lockfiles excluded, source ranked
above tests/docs/config.

### `prompt-tuning-artifacts` **[OMP]** — blocked by `benchmark-baseline`
A small-model prompt profile plus a probe script measuring tool-description
token cost. Treat prompt tuning as maintained, versioned engineering.

### `architecture-doc` **[LC]**
Document the layering — pi core → npm packages → vendored little-coder → local
extensions — and the runtime-alignment/npm-override mechanism. Split the README.

### `little-coder-interop` **[LC]**
Optional. Document which harness to use when (little-coder for small local
models, pi-crust for cloud), and optionally ship our local extensions in a form
loadable from `~/.config/little-coder/extensions/`.

---

## 9 · Explicit non-goals

These require being a fork, not a stack, and are not planned: DAP debugger,
collab relay, native Rust core (in-process ripgrep/shell/tree-sitter/PTY),
plugin marketplace, Windows support, ACP editor integration, `pr://`-style URI
schemes inside FS-shaped tools.

## 10 · Suggested order

1. Maintenance queue — six pending version bumps, cheap, keeps drift down
2. `measure-edit-format` — the number that reorders this list
3. `test-installer` → `add-ci` → `add-license-notice` → `harden-vendoring`
4. `evaluate-omp-adoption` — with data in hand
5. Capability work, T1 → T3, per whatever step 4 decides
