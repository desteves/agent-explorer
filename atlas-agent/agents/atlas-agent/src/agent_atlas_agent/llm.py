"""LLM provider selection for Atlas Agent."""

from __future__ import annotations

import os

from google.adk.models.lite_llm import LiteLlm
from google.adk.models import BaseLlm

MODEL = "openai/gpt-4o-mini"


def build_llm(temperature: float = 0) -> BaseLlm:
    api_key = os.environ.get("LLM_API_KEY", "")
    if not api_key:
        raise RuntimeError("LLM_API_KEY is missing; add it to .env or project secrets")
    # The gateway URL is treated as a secret: it comes from the environment (.env locally, a platform
    # secret when deployed), never from source.
    api_base = os.environ.get("OPENAI_BASE_URL", "")
    if not api_base:
        raise RuntimeError("OPENAI_BASE_URL is missing; add it to .env or project secrets")
    # Endpoint deployments use opaque aliases whose model family cannot be
    # inferred, so the provider default governs; the LangGraph gateway builders
    # omit temperature for the same reason.
    # Currently the Grove gateway (Azure OpenAI-compatible, `api-key` header).
    # TODO: switch to OpenRouter (Bearer auth, new key and model name); see README "LLM provider".
    return LiteLlm(
        model=MODEL,
        api_key=api_key,
        api_base=api_base,
        extra_headers={"api-key": api_key},
    )
