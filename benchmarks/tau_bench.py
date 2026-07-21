#!/usr/bin/env python3
"""Runner for Tau-Bench (τ-Bench).

Uses the pi-crust rpc_client.PiRpc to evaluate multi-turn, stateful agent consistency.
"""
import argparse
import datetime
import json
import os
import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from rpc_client import PiRpc

HERE = Path(__file__).parent
RESULTS_DIR = HERE / "results"
LOG_ROOT = HERE / "logs"

def _run_tau_bench(model: str, verbose: bool, tag: str) -> dict:
    ex_name = "tau-retail"
    log_dir = LOG_ROOT / ex_name
    log_dir.mkdir(parents=True, exist_ok=True)
    
    # Create an MCP config pointing to our mock server
    mcp_config = {
        "mcpServers": {
            "mock_retail": {
                "command": str(HERE / ".venv" / "bin" / "python3"),
                "args": [str(HERE / "mcp_server_retail.py")]
            }
        }
    }
    
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp) / ex_name
        work.mkdir(parents=True)
        mcp_config_file = work / "mcp_config.json"
        mcp_config_file.write_text(json.dumps(mcp_config))
        
        prompt = (
            "I am John Doe. Please refund my order containing a laptop and a mouse. "
            "You must first look up the order, then compute the refund, and then execute the refund. "
            "When you are done, just output the word DONE."
        )
        
        t0 = time.time()
        extra_args = ["--mcp-config", str(mcp_config_file)]
        
        try:
            with PiRpc(model=model, cwd=str(work), extra_args=extra_args) as rpc:
                r1 = rpc.prompt_and_collect(prompt, timeout=300)
                
                # Verify that the order was refunded
                # We can verify by querying the MCP server again, but since it's an in-memory 
                # mock per process, we can't easily query the same instance from outside.
                # Instead, we check the agent's tool calls to ensure execute_refund was called successfully.
                
                passed = False
                for tc in r1.tool_calls:
                    if tc["name"] == "execute_refund" and not tc["is_error"] and "Success:" in tc.get("result_text", ""):
                        passed = True
                        break
                
                attempt = "pass_1" if passed else None
                
                notes = rpc.notifications()
                harness_interventions = sum(1 for n in notes if "harness intervention" in n.get("message", "").lower())
                
                trace = {
                    "tool_calls": r1.tool_calls,
                    "notifications": notes,
                    "assistant_tail": (r1.assistant_text or "")[-800:],
                }
                (log_dir / "trace.json").write_text(json.dumps(trace, indent=2))
                
        except Exception as e:
            elapsed = time.time() - t0
            (log_dir / "error.txt").write_text(repr(e))
            if 'rpc' in locals():
                (log_dir / "stderr_tail.txt").write_text(rpc.stderr()[-2000:])
            if verbose:
                print(f"[{ex_name}] ERROR ({type(e).__name__}: {e})")
            return {
                "status": "error",
                "reason": f"{type(e).__name__}: {e}",
                "total_elapsed_s": round(elapsed, 2),
                "usage_input": r1.usage_input if 'r1' in locals() else 0,
                "usage_output": r1.usage_output if 'r1' in locals() else 0,
                "usage_cache_read": r1.usage_cache_read if 'r1' in locals() else 0,
                "usage_cache_write": r1.usage_cache_write if 'r1' in locals() else 0,
            }
            
        elapsed = time.time() - t0
        
        if verbose:
            print(f"[{ex_name}] {'PASS' if attempt else 'FAIL'} {elapsed:.1f}s turns={r1.turn_count} tools={len(r1.tool_calls)}")
            
        return {
            "status": attempt or "fail",
            "passed": bool(attempt),
            "elapsed_s": round(elapsed, 2),
            "turns": r1.turn_count,
            "tool_calls": len(r1.tool_calls),
            "tool_errors": r1.tool_error_count,
            "interventions": len(notes),
            "harness_interventions": harness_interventions,
            "compactions": r1.compaction_events,
            "empty_turns": 1 if (not r1.assistant_text.strip() and not r1.tool_calls) else 0,
            "usage_input": r1.usage_input,
            "usage_output": r1.usage_output,
            "usage_cache_read": r1.usage_cache_read,
            "usage_cache_write": r1.usage_cache_write,
        }

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--model", default="opencode-go/mimo-v2.5")
    ap.add_argument("--domain", default="retail", choices=["retail", "airline"], help="Tau-Bench domain")
    ap.add_argument("--tag", default="tau_run", help="Label for the results file")
    ap.add_argument("--verbose", action="store_true")
    args = ap.parse_args()

    print(f"== tau-bench [{args.tag}] model={args.model} domain={args.domain} ==", file=sys.stderr)
    
    RESULTS_DIR.mkdir(parents=True, exist_ok=True)
    started_at = datetime.datetime.now()
    timestamp_str = started_at.strftime("%Y%m%d_%H%M%S")
    out_file = RESULTS_DIR / f"{timestamp_str}_{args.tag}.json"
    
    results = {
        "meta": {
            "tag": args.tag,
            "model": args.model,
            "domain": args.domain,
            "started_at": started_at.isoformat(),
            "benchmark": "tau-bench"
        },
        "exercises": {}
    }
    
    r = _run_tau_bench(args.model, args.verbose, args.tag)
    results["exercises"]["tau-retail"] = r
    
    agg = {
        "n": 1,
        "passed": 1 if r.get("passed") else 0,
        "errors": 1 if r.get("status") == "error" else 0,
        "pass_rate_pct": 100.0 if r.get("passed") else 0.0,
        "total_turns": r.get("turns", 0),
        "total_tool_calls": r.get("tool_calls", 0),
        "total_tool_errors": r.get("tool_errors", 0),
        "total_interventions": r.get("interventions", 0),
        "total_harness_interventions": r.get("harness_interventions", 0),
        "total_compactions": r.get("compactions", 0),
        "total_empty_turns": r.get("empty_turns", 0),
        "total_elapsed_s": r.get("elapsed_s", 0),
        "usage_input": r.get("usage_input", 0),
        "usage_output": r.get("usage_output", 0),
        "usage_cache_read": r.get("usage_cache_read", 0),
        "usage_cache_write": r.get("usage_cache_write", 0),
    }
    results["aggregate"] = agg
    out_file.write_text(json.dumps(results, indent=2))
    print(json.dumps(agg, indent=2))

if __name__ == "__main__":
    main()
