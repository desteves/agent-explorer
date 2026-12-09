"""Unit tests: tools and LLM wiring with fakes. No network, no Docker, no real model calls."""

import json
from types import SimpleNamespace

import pytest

from agent_atlas_agent import tools


class FakeMemory:
    def __init__(self, acknowledged=True, formatted=""):
        self.acknowledged = acknowledged
        self.formatted = formatted
        self.saved = []

    def save_semantic(self, **kwargs):
        self.saved.append(kwargs)
        return SimpleNamespace(acknowledged=self.acknowledged)

    def build_context(self, **kwargs):
        return SimpleNamespace(formatted_context=self.formatted)


def make_tools(memory=None, user_id="u1"):
    """Register the tools on a fake app and return them by name."""
    registered = {}

    def tool():
        def deco(fn):
            registered[fn.__name__] = fn
            return fn

        return deco

    app = SimpleNamespace(
        tool=tool, get_current_user_id=lambda: user_id, memory=memory or FakeMemory()
    )
    tools.register(app)
    return registered


def test_all_expected_tools_are_registered():
    assert set(make_tools()) == {"get_current_date", "save_user_info", "recall_user_info"}


def test_get_current_date_utc_is_iso():
    out = make_tools()["get_current_date"]("UTC")
    assert len(out) == 10 and out[4] == "-" and out[7] == "-"


def test_get_current_date_unknown_timezone_returns_error_json():
    out = json.loads(make_tools()["get_current_date"]("Mars/Olympus"))
    assert "Unknown timezone" in out["error"]


def test_save_user_info_scopes_to_user():
    memory = FakeMemory()
    out = json.loads(make_tools(memory, user_id="alice")["save_user_info"]("color", "teal"))
    assert out == {"status": "saved", "info_key": "color"}
    assert memory.saved[0]["user_id"] == "alice"
    assert memory.saved[0]["label"] == "alice_color"
    assert "teal" in memory.saved[0]["text"]


def test_save_user_info_reports_memory_disabled():
    out = json.loads(make_tools(FakeMemory(acknowledged=False))["save_user_info"]("k", "v"))
    assert out["status"] == "error"


def test_recall_user_info_found_and_not_found():
    found = json.loads(make_tools(FakeMemory(formatted="likes teal"))["recall_user_info"]())
    assert found == {"found": True, "profile": "likes teal"}
    missing = json.loads(make_tools(FakeMemory(formatted=""))["recall_user_info"]())
    assert missing["found"] is False


def test_build_llm_rejects_unknown_provider(monkeypatch):
    from agent_atlas_agent.llm import build_llm

    monkeypatch.setenv("LLM_PROVIDER", "nope")
    with pytest.raises(RuntimeError, match="LLM_PROVIDER"):
        build_llm()


def test_build_llm_openrouter_requires_api_key(monkeypatch):
    from agent_atlas_agent.llm import build_llm

    monkeypatch.setenv("LLM_PROVIDER", "openrouter")
    monkeypatch.delenv("OPENROUTER_API_KEY", raising=False)
    monkeypatch.setenv("OPENROUTER_MODEL", "openai/gpt-4o-mini")
    with pytest.raises(RuntimeError, match="OPENROUTER_API_KEY"):
        build_llm()


def test_build_llm_openrouter_requires_model(monkeypatch):
    from agent_atlas_agent.llm import build_llm

    monkeypatch.setenv("LLM_PROVIDER", "openrouter")
    monkeypatch.setenv("OPENROUTER_API_KEY", "test-key")
    monkeypatch.delenv("OPENROUTER_MODEL", raising=False)
    with pytest.raises(RuntimeError, match="OPENROUTER_MODEL"):
        build_llm()


def test_build_llm_openrouter_is_default_and_builds(monkeypatch):
    from agent_atlas_agent.llm import build_llm

    monkeypatch.delenv("LLM_PROVIDER", raising=False)
    monkeypatch.setenv("OPENROUTER_API_KEY", "test-key")
    monkeypatch.setenv("OPENROUTER_MODEL", "openai/gpt-4o-mini")
    assert build_llm().model == "openrouter/openai/gpt-4o-mini"


def test_build_llm_grove_requires_api_key(monkeypatch):
    from agent_atlas_agent.llm import build_llm

    monkeypatch.setenv("LLM_PROVIDER", "grove")
    monkeypatch.delenv("LLM_API_KEY", raising=False)
    with pytest.raises(RuntimeError, match="LLM_API_KEY"):
        build_llm()


def test_build_llm_grove_requires_base_url(monkeypatch):
    from agent_atlas_agent.llm import build_llm

    monkeypatch.setenv("LLM_PROVIDER", "grove")
    monkeypatch.setenv("LLM_API_KEY", "test-key")
    monkeypatch.delenv("OPENAI_BASE_URL", raising=False)
    with pytest.raises(RuntimeError, match="OPENAI_BASE_URL"):
        build_llm()


def test_build_llm_grove_builds(monkeypatch):
    from agent_atlas_agent.llm import build_llm

    monkeypatch.setenv("LLM_PROVIDER", "grove")
    monkeypatch.setenv("LLM_API_KEY", "test-key")
    monkeypatch.setenv("OPENAI_BASE_URL", "https://llm.example.invalid/v1")
    assert build_llm() is not None
