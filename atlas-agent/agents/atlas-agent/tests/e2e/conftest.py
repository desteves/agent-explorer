"""E2E fixtures: drive the running local stack (`agentengine dev up`) over HTTP.

Env overrides:
  E2E_BASE_URL    default http://localhost:3000
  E2E_PROJECT_ID  default d0f7c9fa434bd57e15715788 (the local dev project id printed by `dev up`)
  E2E_WORKSPACE   default atlas-agent
  E2E_TIMEOUT     per-request seconds, default 120
"""

import json
import os
import urllib.error
import urllib.request
import uuid

import pytest

BASE_URL = os.environ.get("E2E_BASE_URL", "http://localhost:3000")
PROJECT_ID = os.environ.get("E2E_PROJECT_ID", "d0f7c9fa434bd57e15715788")
WORKSPACE = os.environ.get("E2E_WORKSPACE", "atlas-agent")
TIMEOUT = float(os.environ.get("E2E_TIMEOUT", "120"))
INVOKE_URL = f"{BASE_URL}/api/v1/projects/{PROJECT_ID}/workspaces/{WORKSPACE}/invoke"


def invoke(message: str, user_id: str | None = None, **extra) -> dict:
    body = {"message": message, **extra}
    if user_id is not None:
        body["user_id"] = user_id
    req = urllib.request.Request(
        INVOKE_URL,
        data=json.dumps(body).encode(),
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=TIMEOUT) as resp:
            return json.load(resp)
    except urllib.error.HTTPError as e:
        return {"status": "http_error", "http_status": e.code, "error": e.read().decode()[:500]}


@pytest.fixture(scope="session", autouse=True)
def stack_is_up():
    """Fail fast with a clear message if the local stack isn't running."""
    try:
        urllib.request.urlopen(BASE_URL, timeout=5)
    except urllib.error.HTTPError:
        pass  # server answered; any HTTP status means it's up
    except Exception as e:  # noqa: BLE001
        pytest.exit(
            f"Local stack not reachable at {BASE_URL} ({e}). "
            "Run `agentengine dev up` in the agent directory first.",
            returncode=2,
        )


@pytest.fixture
def user_id() -> str:
    """Fresh user per test so memory from one test never leaks into another."""
    return f"e2e-{uuid.uuid4().hex[:12]}"
