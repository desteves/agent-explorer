"""LLM provider selection for Atlas Agent.

``LLM_PROVIDER`` picks the backend:

* ``openrouter`` (default on this branch): LiteLLM's native OpenRouter route. Needs ``OPENROUTER_API_KEY``
  and ``OPENROUTER_MODEL`` (an OpenRouter model id such as ``openai/gpt-4o-mini``).
* ``grove``: the Grove gateway (Azure OpenAI-compatible, ``api-key`` header). Needs ``LLM_API_KEY`` and
  ``OPENAI_BASE_URL``; the gateway URL is treated as a secret and never lives in source.

Memory extraction and network egress are configured separately; see ``scripts/set-llm-provider.sh``.
"""

from __future__ import annotations

import os

from google.adk.models import BaseLlm
from google.adk.models.lite_llm import LiteLlm

PROVIDERS = ("openrouter", "grove")
DEFAULT_PROVIDER = "openrouter"
GROVE_MODEL = "openai/gpt-4o-mini"


def _require(name: str) -> str:
    value = os.environ.get(name, "")
    if not value:
        raise RuntimeError(f"{name} is missing; add it to .env or project secrets")
    return value


def build_llm(temperature: float = 0) -> BaseLlm:
    provider = os.environ.get("LLM_PROVIDER", DEFAULT_PROVIDER).strip().lower() or DEFAULT_PROVIDER
    if provider == "openrouter":
        api_key = _require("OPENROUTER_API_KEY")
        model = _require("OPENROUTER_MODEL")
        # Native OpenRouter route: Bearer auth against https://openrouter.ai/api/v1.
        return LiteLlm(model=f"openrouter/{model}", api_key=api_key)
    if provider == "grove":
        api_key = _require("LLM_API_KEY")
        # The gateway URL is treated as a secret: environment only (.env locally, platform secret deployed).
        api_base = _require("OPENAI_BASE_URL")
        # Endpoint deployments use opaque aliases whose model family cannot be inferred, so the provider
        # default governs; the LangGraph gateway builders omit temperature for the same reason.
        return LiteLlm(
            model=GROVE_MODEL,
            api_key=api_key,
            api_base=api_base,
            extra_headers={"api-key": api_key},
        )
    raise RuntimeError(f"LLM_PROVIDER must be one of {', '.join(PROVIDERS)} (got {provider!r})")
