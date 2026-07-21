# Benchmark Decisions (pi-crust)

This document outlines the subset of benchmarks chosen to evaluate the `pi-crust` agentic stack.

## Goals and Constraints
1. **Coverage**: Test System Design, Agentic Coding, Tool Use, and overall Software Engineering capabilities.
2. **Cost/Efficiency**: Ensure the evaluations are relatively cheap to run in terms of time and API tokens.
3. **Contamination/Saturations**: Avoid widely "benchmaxxed" datasets (like standard HumanEval or APIBench) where SOTA models have memorized the answers.
4. **Local vs. SOTA Cloud**: The benchmark suite must provide a **gradient of difficulty** so that we can evaluate both weak local models (e.g., Llama-3-8B) and state-of-the-art cloud models (e.g., Claude 3.5 Sonnet). If a benchmark is too hard, local models score 0%; if it's too easy, SOTA models score 100%.

## Chosen Benchmark Subset

After evaluating community sentiment and the current 2026 landscape, we've selected the following subset:

### 1. Polyglot
- **Category:** Agentic Coding & Software Engineering
- **Why it was chosen:** Uses deterministic tests to evaluate whether the agent can read code, edit files, and pass tests. Provides a difficulty gradient via exercise selection and robust reliability metrics (tool errors, interventions, compactions).

### 2. Tau-Bench (τ-Bench)
- **Category:** Tool Use
- **Why it was chosen:** Universally praised for testing multi-turn, stateful agent consistency. It inherently includes tasks of varying complexity (e.g., simple retail returns vs. complex airline rebooking), making it ideal for the local-vs-SOTA dynamic.

### 3. MCP Atlas
- **Category:** Tool Use & Architecture
- **Why it was chosen:** Model Context Protocol (MCP) is the new standard. MCP Atlas tests orchestration against real servers. It is highly scalable: local models can be tested against single-tool servers (like a calculator), while SOTA models can be tested on multi-tool workflows.

## Implementation
Runner stubs for these benchmarks have been initialized in the `benchmarks/` directory, following the pattern established by the existing `polyglot.py` harness using `rpc_client.PiRpc`.
