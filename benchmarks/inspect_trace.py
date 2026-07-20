#!/usr/bin/env python3
"""Pretty-print a per-exercise trace.json for diagnosis."""
import json
import sys
from pathlib import Path

HERE = Path(__file__).parent
name = sys.argv[1] if len(sys.argv) > 1 else "pig-latin"
t = json.load(open(HERE / "logs" / name / "trace.json"))

print("=== TOOL CALLS ===")
for tc in t["tool_calls"]:
    args = json.dumps(tc.get("args"))[:200]
    print(f"- {tc.get('name')} err={tc.get('is_error')} args={args}")
    head = (tc.get("result_head") or "")[:220]
    print(f"    -> {head!r}")

print("\n=== ASSISTANT TAIL ===")
print((t.get("assistant_tail") or "")[-1000:])

print("\n=== NOTIFICATIONS ===")
for n in t.get("notifications", []):
    print(f"- [{n.get('notifyType')}] {n.get('message','')[:160]}")
