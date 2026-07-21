#!/usr/bin/env python3
"""Aider-Polyglot (Python) runner for assessing the pi-crust stack.

Adapted from little-coder's benchmarks/aider_polyglot.py (Apache-2.0). Runs a
deterministic subset of the Python Exercism exercises through the *pi-crust*
configuration via rpc_client.PiRpc and reports a single pass-rate metric plus
reliability signals (tool errors, empty turns, extension interventions,
compactions). Designed for a metric-driven iterate loop: fix the subset,
baseline, change one lever, rerun, compare.

Prereqs:
  - Aider Polyglot dataset at ~/Documents/polyglot-benchmark
    (git clone --depth 1 https://github.com/Aider-AI/polyglot-benchmark)
  - OMLX server running; export OMLX_URL=http://127.0.0.1:8090
  - pi-crust installed (pi on PATH loads ~/.pi/agent/settings.json stack)

Usage:
    export OMLX_URL=http://127.0.0.1:8090
    python benchmarks/polyglot.py --exercises 8 --tag baseline
    python benchmarks/polyglot.py --only hello-world,leap --verbose
    python benchmarks/polyglot.py --exercises 8 --tag no-heavy --tools-filesystem
"""
from __future__ import annotations

import argparse
import datetime
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from rpc_client import PiRpc  # noqa: E402

BENCHMARK_ROOT = Path.home() / "Documents" / "polyglot-benchmark"
HERE = Path(__file__).parent
RESULTS_DIR = HERE / "results"
LOG_ROOT = HERE / "logs"

DEFAULT_MODEL = "opencode-go/mimo-v2.5"

# Filesystem toolbox (little-coder's Polyglot config). Used only with
# --tools-filesystem to test whether restricting schemas helps the weak model.
FILESYSTEM_TOOLS = ["read", "write", "edit", "bash", "grep", "find"]

# Python used to RUN the exercise tests (needs pytest). Not the model — the
# grader. Defaults to the harness venv; override with TEST_PYTHON.
TEST_PYTHON = os.environ.get(
    "TEST_PYTHON", str(HERE / ".venv" / "bin" / "python")
)


# ── Python descriptor (verbatim behaviour from little-coder) ───────────────
def _copy_exercise(src: Path, dst: Path):
    """Copy exercise tree, excluding .meta/ (reference solutions live there)."""
    def _ignore(_dir, names):
        return [".meta"] if ".meta" in names else []
    shutil.copytree(src, dst, ignore=_ignore)


def _prepare_python(src: Path, work: Path):
    _copy_exercise(src, work)
    stubs = [p for p in work.glob("*.py") if not p.name.endswith("_test.py")]
    tests = list(work.glob("*_test.py"))
    return stubs, tests


def _run_python(work: Path, timeout: int):
    runner = TEST_PYTHON if Path(TEST_PYTHON).exists() else "python3"
    try:
        r = subprocess.run(
            [runner, "-m", "pytest", "-x", "-q"],
            cwd=work, capture_output=True, text=True, timeout=timeout,
        )
        return r.returncode == 0, (r.stdout + r.stderr)
    except subprocess.TimeoutExpired:
        return False, f"timed out after {timeout}s"
    except FileNotFoundError as e:
        return False, f"runner error: {e}"


PRACTICE_DIR = BENCHMARK_ROOT / "python" / "exercises" / "practice"
SYNTAX_HINT = "Use Python 3. Run tests with `python -m pytest -x -q`."
TEST_TIMEOUT_S = 90


# ── Prompt ─────────────────────────────────────────────────────────────────
def _build_prompt(exercise_name: str, stub_paths, test_paths) -> str:
    stubs_list = "\n".join(f"  - {p.name}" for p in stub_paths)
    tests_list = "\n".join(f"  - {p.name}" for p in test_paths)
    return (
        f"Implement the Exercism exercise `{exercise_name}`.\n\n"
        f"Stub file(s) to implement:\n{stubs_list}\n\n"
        f"Test file(s) (for reference only — DO NOT edit):\n{tests_list}\n\n"
        f"{SYNTAX_HINT}\n\n"
        "Read the stubs + any instructions in the workspace, then implement "
        "the solution by editing the stub file(s). When you believe the code "
        "is correct, stop calling tools and output the word DONE."
    )


# ── One exercise ───────────────────────────────────────────────────────────
def _run_exercise(ex_name: str, model: str, allowed_tools, verbose: bool, retry: bool) -> dict:
    src = PRACTICE_DIR / ex_name
    if not src.exists():
        return {"status": "error", "reason": f"exercise not found at {src}"}

    log_dir = LOG_ROOT / ex_name
    log_dir.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp) / ex_name
        stubs, tests = _prepare_python(src, work)
        prompt = _build_prompt(ex_name, stubs, tests)

        t0 = time.time()
        interventions = 0
        turns = 0
        tool_calls = 0
        tool_errors = 0
        compactions = 0
        empty_turns = 0
        all_tool_calls = []
        assistant_tail = ""
        usage_input = 0
        usage_output = 0
        usage_cache_read = 0
        usage_cache_write = 0
        try:
            with PiRpc(model=model, cwd=str(work), allowed_tools=allowed_tools) as rpc:
                r1 = rpc.prompt_and_collect(prompt, timeout=300)
                passed, out = _run_python(work, TEST_TIMEOUT_S)
                attempt = "pass_1" if passed else None
                turns += r1.turn_count
                tool_calls += len(r1.tool_calls)
                tool_errors += r1.tool_error_count
                compactions += r1.compaction_events
                all_tool_calls += r1.tool_calls
                usage_input += r1.usage_input
                usage_output += r1.usage_output
                usage_cache_read += r1.usage_cache_read
                usage_cache_write += r1.usage_cache_write
                assistant_tail = (r1.assistant_text or "")[-800:]
                if not r1.assistant_text.strip() and not r1.tool_calls:
                    empty_turns += 1

                if not passed and retry:
                    retry_prompt = (
                        "The tests failed. Output:\n\n```\n"
                        + out[-4000:]
                        + "\n```\n\nFix the implementation and try again."
                    )
                    r2 = rpc.prompt_and_collect(retry_prompt, timeout=300)
                    passed, out = _run_python(work, TEST_TIMEOUT_S)
                    turns += r2.turn_count
                    tool_calls += len(r2.tool_calls)
                    tool_errors += r2.tool_error_count
                    compactions += r2.compaction_events
                    all_tool_calls += r2.tool_calls
                    usage_input += r2.usage_input
                    usage_output += r2.usage_output
                    usage_cache_read += r2.usage_cache_read
                    usage_cache_write += r2.usage_cache_write
                    if passed:
                        attempt = "pass_2"
                notes = rpc.notifications()
                interventions = len(notes)
                harness_interventions = sum(
                    1 for n in notes
                    if "harness intervention" in (n.get("message", "") or "").lower()
                    or "loop-guard" in (n.get("message", "") or "").lower()
                    and "active" not in (n.get("message", "") or "").lower()
                )
                stderr_tail = rpc.stderr()[-2000:]
                # Persist a diagnostic trace: tool calls + intervention msgs.
                trace = {
                    "tool_calls": [
                        {"name": tc.get("name"), "is_error": tc.get("is_error"),
                         "args": tc.get("args"),
                         "result_head": (tc.get("result_text", "") or "")[:300]}
                        for tc in all_tool_calls
                    ],
                    "notifications": notes,
                    "assistant_tail": assistant_tail,
                }
                (log_dir / "trace.json").write_text(json.dumps(trace, indent=2))
        except Exception as e:  # subprocess/rpc failure = a reliability data point
            elapsed = time.time() - t0
            (log_dir / "error.txt").write_text(repr(e))
            if verbose:
                print(f"[{ex_name}] ERROR ({type(e).__name__}: {e}) in {elapsed:.1f}s")
            return {
                "status": "error",
                "reason": f"{type(e).__name__}: {e}",
                "total_elapsed_s": round(elapsed, 2),
                "usage_input": 0,
                "usage_output": 0,
                "usage_cache_read": 0,
                "usage_cache_write": 0,
            }

        elapsed = time.time() - t0
        (log_dir / "final_output.txt").write_text(out)
        (log_dir / "stderr_tail.txt").write_text(stderr_tail)
        if verbose:
            print(
                f"[{ex_name}] {'PASS' if attempt else 'FAIL'} "
                f"({attempt or 'fail'}) {elapsed:.1f}s "
                f"turns={turns} tools={tool_calls} toolErr={tool_errors} "
                f"interv={interventions} compact={compactions}"
            )

        return {
            "status": attempt or "fail",
            "passed": bool(attempt),
            "elapsed_s": round(elapsed, 2),
            "turns": turns,
            "tool_calls": tool_calls,
            "tool_errors": tool_errors,
            "interventions": interventions,
            "harness_interventions": harness_interventions,
            "compactions": compactions,
            "empty_turns": empty_turns,
            "usage_input": usage_input,
            "usage_output": usage_output,
            "usage_cache_read": usage_cache_read,
            "usage_cache_write": usage_cache_write,
        }


# ── Main ───────────────────────────────────────────────────────────────────
def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--model", default=DEFAULT_MODEL)
    ap.add_argument("--exercises", type=int, default=4, help="Run first N (sorted) exercises")
    ap.add_argument("--only", default=None, help="Comma-separated exercise names")
    ap.add_argument("--no-retry", action="store_true")
    ap.add_argument("--verbose", action="store_true")
    ap.add_argument("--tools-filesystem", action="store_true",
                    help="Restrict tool schemas to the filesystem toolbox")
    ap.add_argument("--tag", default="run", help="Label for the results file")
    args = ap.parse_args()

    if not os.environ.get("OMLX_URL"):
        print("WARNING: OMLX_URL is unset — pi-crust's omlx provider won't register.",
              file=sys.stderr)
    if not PRACTICE_DIR.exists():
        sys.exit(f"Polyglot dataset not found at {PRACTICE_DIR}. Clone it first.")

    if args.only:
        names = [n.strip() for n in args.only.split(",") if n.strip()]
    else:
        all_names = sorted(p.name for p in PRACTICE_DIR.iterdir() if p.is_dir())
        names = all_names[:args.exercises]

    allowed_tools = FILESYSTEM_TOOLS if args.tools_filesystem else None

    RESULTS_DIR.mkdir(parents=True, exist_ok=True)
    settings_path = Path.home() / ".pi" / "agent" / "settings.json"
    agent_config = {}
    if settings_path.exists():
        try:
            with open(settings_path, "r") as f:
                agent_config = json.load(f)
        except Exception:
            pass

    started_at = datetime.datetime.now()
    timestamp_str = started_at.strftime("%Y%m%d_%H%M%S")
    out_filename = f"{timestamp_str}_{args.tag}.json"
    out_file = RESULTS_DIR / out_filename

    results = {
        "meta": {
            "tag": args.tag,
            "model": args.model,
            "tools_filesystem": args.tools_filesystem,
            "started_at": started_at.isoformat(),
            "exercises": names,
            "config": agent_config,
        },
        "exercises": {},
    }

    print(f"== polyglot [{args.tag}] model={args.model} "
          f"tools={'filesystem' if args.tools_filesystem else 'all'} "
          f"n={len(names)} ==", file=sys.stderr)

    for name in names:
        r = _run_exercise(name, args.model, allowed_tools, args.verbose, retry=not args.no_retry)
        results["exercises"][name] = r
        # persist incrementally
        out_file.write_text(json.dumps(results, indent=2))

    # ── Aggregate metric ──
    ex = results["exercises"]
    n = len(ex)
    passed = sum(1 for v in ex.values() if v.get("passed"))
    errors = sum(1 for v in ex.values() if v.get("status") == "error")
    pass_rate = (passed / n * 100) if n else 0.0

    def _sum(field):
        return sum(v.get(field, 0) or 0 for v in ex.values())

    agg = {
        "n": n,
        "passed": passed,
        "errors": errors,
        "pass_rate_pct": round(pass_rate, 1),
        "total_turns": _sum("turns"),
        "total_tool_calls": _sum("tool_calls"),
        "total_tool_errors": _sum("tool_errors"),
        "total_interventions": _sum("interventions"),
        "total_harness_interventions": _sum("harness_interventions"),
        "total_compactions": _sum("compactions"),
        "total_empty_turns": _sum("empty_turns"),
        "total_elapsed_s": round(_sum("elapsed_s"), 1),
        "usage_input": _sum("usage_input"),
        "usage_output": _sum("usage_output"),
        "usage_cache_read": _sum("usage_cache_read"),
        "usage_cache_write": _sum("usage_cache_write"),
    }
    results["aggregate"] = agg
    out_file.write_text(json.dumps(results, indent=2))

    print(json.dumps(agg, indent=2))
    # Single-line metric for the autoresearch log.
    print(
        f"METRIC tag={args.tag} pass_rate={agg['pass_rate_pct']}% "
        f"passed={passed}/{n} errors={errors} tool_errors={agg['total_tool_errors']} "
        f"harness_interv={agg['total_harness_interventions']} "
        f"compactions={agg['total_compactions']} elapsed={agg['total_elapsed_s']}s"
    )


if __name__ == "__main__":
    main()
