#!/usr/bin/env bash
# Pre-deploy gate: run everything that can fail BEFORE `agentengine build` / `deploy`.
# Stops at the first failure.
#   scripts/predeploy.sh              lint, types, validate, unit tests, e2e on the running hot-reload stack
#   scripts/predeploy.sh --isolated   same, but e2e runs against a freshly built isolated stack
set -euo pipefail

AGENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$AGENT_DIR"

echo "==> 1/5 ruff"
uv run --python 3.11 --group dev ruff check src tests
echo "==> 2/5 pyright"
uv run --python 3.11 --group dev pyright
echo "==> 3/5 agentengine agent validate (agent.yaml)"
agentengine agent validate
echo "==> 4/5 unit tests"
uv run --python 3.11 --group dev pytest tests/unit -v
echo "==> 5/5 e2e tests"
"$AGENT_DIR/scripts/e2e.sh" "$@"

echo "All pre-deploy checks passed."
