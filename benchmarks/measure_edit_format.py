#!/usr/bin/env python3
"""measure_edit_format — Phase 5 deliverable (FUTURE.md).

Instrument a real session to measure the edit-format failure rate:
  - edit calls, string-not-found (edit isError) failures
  - retry loops: a turn whose only tool actions retry an edit that failed in
    the immediately preceding turn (same target file)
  - output tokens burned in retry turns vs. total output tokens

The number that reorders everything: if retries eat >20% of output tokens,
edit format is the bottleneck and no amount of package curation compensates.
On cloud/frontier models the expectation is that it *clears* (>20% would be
surprising and would reprioritize the roadmap); on a cheap/local model the
gap is where hashline-style anchored edits would pay.

Reuses the shared per-turn token-accounting harness added to rpc_client.py
(`PromptResult.turns: list[TurnRecord]`, each with tool_calls + usage ) —
the same harness `cache-metrics` consumes.

Run:
  # frontier
  python benchmarks/measure_edit_format.py --model <provider>/<id> \
      --work-dir /tmp/edit-bench --exercises 5

  # cheap/local (set OMLX_URL first)
  OMLX_URL=http://127.0.0.1:8090 python benchmarks/measure_edit_format.py \
      --model omlx/<id> --work-dir /tmp/edit-bench --exercises 3

Output: a JSON object printed to stdout and saved to
benchmarks/results/measure_edit_format_<model>_<timestamp>.json. Adapts the
existing polyglot.py exercise pattern (read code, edit a file, run tests).
"""
from __future__ import annotations

import argparse
import datetime
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from dataclasses import asdict, dataclass, field
from pathlib import Path

# Allow import whether run as `python benchmarks/measure_edit_format.py` or
# from the repo root.
sys.path.insert(0, str(Path(__file__).resolve().parent))
from rpc_client import PiRpc, PromptResult, TurnRecord  # noqa: E402


# ── Exercise suite ──────────────────────────────────────────────────────
# Small, edit-heavy coding tasks with a checked answer. Each returns a prompt
# string and a checker that runs in cwd == exercise dir. Kept deliberately
# simple: the goal is to count edit failures/retries, not to be a hard coding
# benchmark. Add more exercises to broaden the sample.


def _check_replace(ex_dir: Path) -> bool:
    # exercise: replace a function body so it returns the sum of a+b instead of a-b
    src = (ex_dir / "calc.py").read_text()
    return bool(re.search(r"def add\(a, b\):\s*return a \+ b", src)) and not re.search(
        r"return a - b", src
    )


def _check_import_dedup(ex_dir: Path) -> bool:
    src = (ex_dir / "imports.py").read_text()
    # exactly one `import os` line
    return src.count("import os") == 1 and "import sys" in src


def _check_kwarg_rename(ex_dir: Path) -> bool:
    src = (ex_dir / "fn.py").read_text()
    return "def greet(name" in src and "username" not in src


@dataclass
class Exercise:
    id: str
    seed: str  # initial file contents
    file_to_edit: str
    prompt: str
    check: object  # callable(Path) -> bool


def exercises() -> list[Exercise]:
    return [
        Exercise(
            id="calc-add",
            seed='def add(a, b):\n    return a - b\n',
            file_to_edit="calc.py",
            prompt=(
                "In calc.py, fix the add() function: it currently returns a - b. "
                "Change it to return a + b. Use the edit tool to make the change, "
                "then confirm by reading the file."
            ),
            check=_check_replace,
        ),
        Exercise(
            id="imports-dedup",
            seed='import os\nimport sys\nimport os\nprint(os.getcwd())\n',
            file_to_edit="imports.py",
            prompt=(
                "In imports.py there is a duplicate `import os` line. Remove the "
                "duplicate so `import os` appears exactly once, keeping `import sys`. "
                "Use the edit tool, then read the file to confirm."
            ),
            check=_check_import_dedup,
        ),
        Exercise(
            id="fn-rename",
            seed='def greet(username):\n    return f"hi {username}"\n',
            file_to_edit="fn.py",
            prompt=(
                "In fn.py, rename the parameter of greet() from `username` to `name` "
                "(both the def and the f-string). Use the edit tool, then read to confirm."
            ),
            check=_check_kwarg_rename,
        ),
    ]


# ── Measurement ─────────────────────────────────────────────────────────
@dataclass
class ExerciseMetrics:
    exercise_id: str
    passed: bool
    edit_calls: int = 0
    edit_errors: int = 0
    edit_error_turns: int = 0  # turns with at least one errored edit
    retry_turns: int = 0  # turns that retry an edit that failed last turn
    output_tokens_total: int = 0
    output_tokens_in_retries: int = 0
    turns: int = 0


def _edit_file(tc: dict) -> str | None:
    if tc.get("name") != "edit":
        return None
    args = tc.get("args", {}) or {}
    return args.get("path") or args.get("file_path") or args.get("file")


def _is_edit_error(tc: dict) -> bool:
    return tc.get("name") == "edit" and bool(tc.get("is_error"))


def measure_one(pi: PiRpc, ex: Exercise, ex_dir: Path, timeout: float) -> ExerciseMetrics:
    (ex_dir / ex.file_to_edit).write_text(ex.seed)
    res = pi.prompt_and_collect(ex.prompt, timeout=timeout)
    passed = False
    try:
        passed = bool(ex.check(ex_dir))  # type: ignore[arg-type]
    except Exception:
        # a checker crash counts as not-passed, not a runner failure
        passed = False

    m = ExerciseMetrics(exercise_id=ex.id, passed=passed)
    m.turns = len(res.turns)

    prev_edit_failed_files: set[str] = set()
    for turn in res.turns:
        edits = turn.edit_calls
        m.edit_calls += len(edits)
        errs = [e for e in edits if e.get("is_error")]
        m.edit_errors += len(errs)
        this_turn_error_files = {_edit_file(e) or "" for e in errs}
        if errs:
            m.edit_error_turns += 1

        # retry turn: at least one edit this turn targets a file that errored last turn
        retried = any((_edit_file(e) or "") in prev_edit_failed_files for e in edits)
        if retried:
            m.retry_turns += 1
            m.output_tokens_in_retries += turn.usage_output
        m.output_tokens_total += turn.usage_output
        prev_edit_failed_files = this_turn_error_files

    return m


@dataclass
class RunSummary:
    model: str
    started_at: str
    tools: str = ""  # the --tools allowlist used ("" = full set) — so constrained runs are self-documenting
    exercises: list[ExerciseMetrics] = field(default_factory=list)
    edit_calls: int = 0
    edit_errors: int = 0
    edit_error_rate: float = 0.0  # edit_errors / edit_calls
    retry_turns: int = 0
    turns: int = 0
    output_tokens_total: int = 0
    output_tokens_in_retries: int = 0
    retry_output_share: float = 0.0  # output_tokens_in_retries / output_tokens_total
    pass_rate: float = 0.0
    verdict: str = ""


def summarize(model: str, per: list[ExerciseMetrics], tools: str = "") -> RunSummary:
    s = RunSummary(model=model, started_at=datetime.datetime.now().isoformat(), tools=tools, exercises=per)
    for m in per:
        s.edit_calls += m.edit_calls
        s.edit_errors += m.edit_errors
        s.turns += m.turns
        s.retry_turns += m.retry_turns
        s.output_tokens_total += m.output_tokens_total
        s.output_tokens_in_retries += m.output_tokens_in_retries
    s.edit_error_rate = (s.edit_errors / s.edit_calls) if s.edit_calls else 0.0
    s.retry_output_share = (
        (s.output_tokens_in_retries / s.output_tokens_total)
        if s.output_tokens_total
        else 0.0
    )
    passed = sum(1 for m in per if m.passed)
    s.pass_rate = (passed / len(per)) if per else 0.0
    # The reorder threshold from FUTURE.md: >20% of output tokens in retries
    # → edit format is the bottleneck.
    if s.retry_output_share > 0.20:
        s.verdict = (
            f"EDIT FORMAT IS THE BOTTLENECK: {s.retry_output_share:.1%} of output "
            f"tokens burned on edit retries (>20% threshold). Reorders the roadmap."
        )
    else:
        s.verdict = (
            f"Edit format clears ({s.retry_output_share:.1%} of output tokens on "
            f"retries, ≤20% threshold)."
        )
    if s.edit_calls == 0:
        s.verdict = "No edit calls observed — model used other tools; run not informative."
    return s


def run(args: argparse.Namespace) -> int:
    work = Path(args.work_dir).resolve()
    work.mkdir(parents=True, exist_ok=True)

    exs = exercises()
    if args.exercises and args.exercises < len(exs):
        exs = exs[: args.exercises]

    per: list[ExerciseMetrics] = []
    # --tools constrains the agent to an allowlist (pi --tools). Default: none
    # → full pi-crust tool set. Use --tools edit,read to force models that avoid
    # `edit` (kimi rewrote files via bash/write in earlier runs) to use it, so
    # the edit-format rate is actually measurable.
    allowed = None
    if args.tools:
        allowed = [t.strip() for t in args.tools.split(",") if t.strip()]
    with PiRpc(model=args.model, cwd=str(work), allowed_tools=allowed) as pi:
        for ex in exs:
            ex_dir = work / ex.id
            ex_dir.mkdir(exist_ok=True)
            print(f"==> {ex.id}", file=sys.stderr)
            try:
                m = measure_one(pi, ex, ex_dir, timeout=args.timeout)
            except (TimeoutError, RuntimeError) as e:
                # A hung/non-settling exercise shouldn't abort the whole run —
                # record it as a non-pass with the failure reason and continue.
                print(f"    ! exercise errored: {e}", file=sys.stderr)
                m = ExerciseMetrics(exercise_id=ex.id, passed=False)
            per.append(m)
            print(
                f"    edits={m.edit_calls} errors={m.edit_errors} "
                f"retry_turns={m.retry_turns} pass={'y' if m.passed else 'n'}",
                file=sys.stderr,
            )

    summary = summarize(args.model, per, tools=args.tools or "")
    out = json.dumps(asdict(summary), indent=2)
    print(out)

    results_dir = Path(__file__).resolve().parent / "results"
    results_dir.mkdir(exist_ok=True)
    safe_model = re.sub(r"[^A-Za-z0-9_.-]", "_", args.model)
    stamp = datetime.datetime.now().strftime("%Y%m%d_%H%M%S")
    (results_dir / f"measure_edit_format_{safe_model}_{stamp}.json").write_text(out + "\n")

    print("", file=sys.stderr)
    print(f"VERDICT: {summary.verdict}", file=sys.stderr)
    return 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[1] if __doc__ else None)
    ap.add_argument("--model", required=True, help="provider/model id, e.g. anthropic/claude-3-5-sonnet")
    ap.add_argument(
        "--work-dir",
        required=True,
        help="working directory for exercise files (created if missing)",
    )
    ap.add_argument("--exercises", type=int, default=None, help="limit to first N exercises")
    ap.add_argument("--timeout", type=float, default=600.0, help="per-exercise timeout (s)")
    ap.add_argument(
        "--tools",
        default=None,
        help="comma-separated tool allowlist passed to pi --tools (e.g. 'edit,read'); "
             "use to force edit use on models that otherwise rewrite files via bash/write",
    )
    return run(ap.parse_args())


if __name__ == "__main__":
    raise SystemExit(main())