#!/usr/bin/env bash
# Run the e2e suite against the local stack.
#   scripts/e2e.sh              test the already-running hot-reload stack
#   scripts/e2e.sh --isolated   rebuild + start the isolated stack (closest to cloud), test, stop it
set -euo pipefail

# Resolve the agent directory from this script's location so it works from any clone path.
AGENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$AGENT_DIR"

if [[ "${1:-}" == "--isolated" ]]; then
  agentengine dev stop || true
  agentengine dev up --isolated
  trap 'agentengine dev stop' EXIT
fi

uv run --python 3.11 --group dev pytest tests/e2e -v
