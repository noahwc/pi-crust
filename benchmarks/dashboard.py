#!/usr/bin/env python3
import json
import os
from pathlib import Path

HERE = Path(__file__).parent
RESULTS_DIR = HERE / "results"
DASHBOARD_PATH = RESULTS_DIR / "index.html"

HTML_TEMPLATE = """<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>pi-crust Benchmark Dashboard</title>
    <style>
        body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif; background-color: #f5f5f5; color: #333; margin: 0; padding: 2rem; }
        h1 { margin-bottom: 0.5rem; }
        .container { max-width: 1200px; margin: 0 auto; background: white; padding: 2rem; border-radius: 8px; box-shadow: 0 4px 6px rgba(0,0,0,0.1); }
        table { width: 100%; border-collapse: collapse; margin-top: 1rem; }
        th, td { padding: 12px; text-align: left; border-bottom: 1px solid #ddd; }
        th { background-color: #f8f9fa; font-weight: 600; cursor: pointer; }
        th:hover { background-color: #e9ecef; }
        tr:hover { background-color: #f1f3f5; }
        .pass-rate { font-weight: bold; }
        .pass-rate.good { color: #2e7d32; }
        .pass-rate.bad { color: #c62828; }
        .tag { background: #e0e0e0; padding: 2px 8px; border-radius: 12px; font-size: 0.85em; }
        .config-details { font-size: 0.85em; color: #666; max-width: 300px; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
    </style>
</head>
<body>
    <div class="container">
        <h1>Benchmark Dashboard</h1>
        <p>Historical runs of polyglot-benchmark on pi-crust.</p>
        <table>
            <thead>
                <tr>
                    <th>Time</th>
                    <th>Benchmark</th>
                    <th>Tag</th>
                    <th>Model</th>
                    <th>Pass Rate</th>
                    <th>Passed</th>
                    <th>Tool Errors</th>
                    <th>Interventions</th>
                    <th>Time (s)</th>
                    <th>Key Config / Packages</th>
                </tr>
            </thead>
            <tbody>
                {table_rows}
            </tbody>
        </table>
    </div>
</body>
</html>
"""

def generate():
    if not RESULTS_DIR.exists():
        print("No results directory found.")
        return

    runs = []
    for f in RESULTS_DIR.glob("*.json"):
        try:
            with open(f, "r") as fh:
                data = json.load(fh)
                if "meta" in data and "aggregate" in data:
                    data["_filename"] = f.name
                    runs.append(data)
        except Exception as e:
            print(f"Failed to parse {f.name}: {e}")

    # Sort by started_at descending
    runs.sort(key=lambda x: x["meta"].get("started_at", ""), reverse=True)

    rows = []
    for run in runs:
        meta = run["meta"]
        agg = run["aggregate"]
        
        started_at = meta.get("started_at", "")[:16].replace("T", " ")
        tag = meta.get("tag", "run")
        model = meta.get("model", "unknown")
        
        pass_rate = agg.get("pass_rate_pct", 0)
        pr_class = "good" if pass_rate >= 80 else ("bad" if pass_rate < 50 else "")
        passed_str = f"{agg.get('passed', 0)} / {agg.get('n', 0)}"
        
        tool_errors = agg.get("total_tool_errors", 0)
        interventions = agg.get("total_harness_interventions", 0)
        time_s = agg.get("total_elapsed_s", 0)
        
        config = meta.get("config", {})
        packages = config.get("packages", [])
        packages_str = ", ".join([p if isinstance(p, str) else p.get("source", "unknown") for p in packages])
        
        benchmark = meta.get("benchmark", "polyglot")
        
        row = f"""
        <tr>
            <td>{started_at}</td>
            <td><strong>{benchmark}</strong></td>
            <td><span class="tag">{tag}</span></td>
            <td>{model}</td>
            <td class="pass-rate {pr_class}">{pass_rate}%</td>
            <td>{passed_str}</td>
            <td>{tool_errors}</td>
            <td>{interventions}</td>
            <td>{time_s}</td>
            <td class="config-details" title="{packages_str}">{packages_str if packages_str else "N/A"}</td>
        </tr>
        """
        rows.append(row)

    html = HTML_TEMPLATE.replace("{table_rows}", "".join(rows))
    
    with open(DASHBOARD_PATH, "w") as f:
        f.write(html)
        
    print(f"Dashboard generated at {DASHBOARD_PATH.absolute()}")

if __name__ == "__main__":
    generate()
