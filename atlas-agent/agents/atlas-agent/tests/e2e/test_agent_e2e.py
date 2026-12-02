"""End-to-end checks against the local stack: real LLM (Grove), real memory server, real Atlas.

LLM output is non-deterministic, so assertions are deliberately loose.
"""

import datetime

from conftest import invoke


def test_invoke_completes(user_id):
    r = invoke("Hello", user_id)
    assert r["status"] == "completed", r
    assert r["user_id"] == user_id
    assert isinstance(r["result"], str) and r["result"].strip()


def test_date_tool_is_used(user_id):
    # The tool reports UTC; accept the local date too so month/year boundaries don't flake.
    now_utc = datetime.datetime.now(datetime.timezone.utc).date()
    candidates = {now_utc, datetime.date.today()}
    r = invoke("What is today's date? Use your date tool.", user_id)
    assert r["status"] == "completed", r
    text = r["result"].lower()
    assert any(d.strftime("%B").lower() in text for d in candidates), r["result"]


def test_memory_roundtrip(user_id):
    """Save a fact in one turn, recall it in a brand-new session for the same user."""
    saved = invoke("Please remember that my favorite color is teal.", user_id)
    assert saved["status"] == "completed", saved
    recalled = invoke("What is my favorite color? Check what you know about me.", user_id)
    assert recalled["status"] == "completed", recalled
    assert "teal" in recalled["result"].lower(), recalled["result"]


def test_memory_is_isolated_per_user(user_id):
    invoke("Please remember that my favorite color is teal.", user_id)
    other = invoke("What is my favorite color? Check what you know about me.", f"{user_id}-other")
    assert other["status"] == "completed", other
    assert "teal" not in other["result"].lower(), other["result"]


def test_missing_user_id_is_rejected_not_hung():
    """Memory is on, so a turn without user_id must fail cleanly (runtime_lost), not hang."""
    r = invoke("Hello")
    assert r["status"] != "completed", r
