#!/usr/bin/env bash
set -e

# Defaults
MODEL="opencode-go/mimo-v2.5"
TAG="run"
EXERCISES=4

while [[ $# -gt 0 ]]; do
  case $1 in
    --model)
      MODEL="$2"
      shift 2
      ;;
    --tag)
      TAG="$2"
      shift 2
      ;;
    --exercises)
      EXERCISES="$2"
      shift 2
      ;;
    *)
      echo "Unknown argument: $1"
      exit 1
      ;;
  esac
done

echo "Starting benchmark with model: $MODEL, tag: $TAG, exercises: $EXERCISES"

# Make sure results directory exists
mkdir -p benchmarks/results

# Run polyglot.py
python3 benchmarks/polyglot.py --model "$MODEL" --tag "$TAG" --exercises "$EXERCISES" --verbose

# Run tau_bench.py
python3 benchmarks/tau_bench.py --model "$MODEL" --tag "${TAG}_tau" --verbose

# Run mcp_atlas.py
python3 benchmarks/mcp_atlas.py --model "$MODEL" --tag "${TAG}_mcp" --verbose

echo "Generating dashboard..."
python3 benchmarks/dashboard.py

echo "Done! Dashboard available at benchmarks/results/index.html"
