#!/usr/bin/env bash
# Switch the checked-in LLM config between OpenRouter and Grove.
# Usage: scripts/set-llm-provider.sh openrouter <model> | grove
# Edits project-config.yaml (memory.extraction_llm) and agent.yaml (network.egress). Prints no secrets.
# The agent itself is switched at runtime by LLM_PROVIDER (see src/agent_atlas_agent/llm.py).
set -euo pipefail

provider="${1:-}"
model="${2:-}"
agent_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
project_cfg="$agent_dir/../../project-config.yaml"
agent_yaml="$agent_dir/agent.yaml"

case "$provider" in
  openrouter) [ -n "$model" ] || { echo "usage: $0 openrouter <model>" >&2; exit 2; } ;;
  grove) model="${model:-gpt-4o-mini}" ;;
  *) echo "usage: $0 <openrouter <model> | grove>" >&2; exit 2 ;;
esac

PROVIDER="$provider" MODEL="$model" PROJECT_CFG="$project_cfg" AGENT_YAML="$agent_yaml" python3 - <<'PY'
import os, re

provider, model = os.environ["PROVIDER"], os.environ["MODEL"]
# Grove gateway URL is a secret-ish value kept out of this script; read the existing one if present.
cfg_path, agent_path = os.environ["PROJECT_CFG"], os.environ["AGENT_YAML"]

if provider == "openrouter":
    block = (
        "  extraction_llm:\n"
        "    provider: openai\n"
        f"    model: {model}\n"
        "    base_url: https://openrouter.ai/api/v1\n"
        "    api_key_secret: OPENROUTER_API_KEY\n"
    )
    fqdn = "openrouter.ai"
else:
    block = (
        "  extraction_llm:\n"
        "    provider: openai\n"
        f"    model: {model}\n"
        "    base_url: https://grove-gateway-prod.azure-api.net/grove-foundry-prod/openai/v1\n"
        "    api_key_secret: LLM_API_KEY\n"
        "    auth_header: api-key\n"
    )
    fqdn = "grove-gateway-prod.azure-api.net"

s = open(cfg_path).read()
s, n = re.subn(r"  extraction_llm:\n(?:    .*\n)+", block, s, count=1)
assert n == 1, "extraction_llm block not found"
open(cfg_path, "w").write(s)

a = open(agent_path).read()
a, n = re.subn(r"(    egress:\n        - fqdn: )\S+", r"\g<1>" + fqdn, a, count=1)
assert n == 1, "egress fqdn not found"
open(agent_path, "w").write(a)
print(f"set provider={provider} model={model} egress={fqdn}")
PY
