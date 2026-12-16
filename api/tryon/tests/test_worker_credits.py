"""The daily balance look: the balance FASHN reports is logged as info, a warning under LOW_CREDITS and an error at 0, and POST /internal/credits serves it."""

from __future__ import annotations

import json
import logging
import urllib.request

import pytest

from tryon import render
from worker import health
from worker.credits import LOW_LOG, check_balance
from worker.render_handler import OUT_OF_CREDITS_LOG


def provider(total):
    return render.FashnProvider("k", http=lambda method, path, body=None: {"credits": {"total": total, "subscription": total, "on_demand": 0}} if path == "/credits" else {})


@pytest.mark.parametrize(
    ("total", "level", "message"),
    [(0, logging.ERROR, OUT_OF_CREDITS_LOG), (49, logging.WARNING, LOW_LOG), (50, logging.INFO, "render provider credits checked")],
)
def test_the_balance_is_logged_by_how_much_is_left(total, level, message, caplog):
    with caplog.at_level(logging.DEBUG):
        answer = check_balance(provider(total))
    assert answer == {"checked": True, "credits": total}
    [record] = [r for r in caplog.records if r.getMessage() == message]
    assert record.levelno == level and record.credits == total and record.source == "balance_check"


def test_a_balance_that_cannot_be_read_is_a_warning_not_a_silent_ok(caplog):
    def http(method, path, body=None):
        raise OSError("down")

    with caplog.at_level(logging.DEBUG):
        answer = check_balance(render.FashnProvider("k", http=http))
    assert answer == {"checked": False, "credits": None}
    assert [r.levelno for r in caplog.records if r.getMessage() == "render provider credit check failed"] == [logging.WARNING]


def test_the_fake_provider_has_no_balance_to_check(caplog):
    assert check_balance(render.FakeProvider()) == {"checked": False, "credits": None}
    assert not caplog.records


def test_the_balance_is_served_to_a_verified_caller_only():
    server = health.serve(0, lambda: True, None, lambda header: header == "Bearer ok", None, lambda: {"checked": True, "credits": 7})
    try:
        url = f"http://127.0.0.1:{server.server_address[1]}/internal/credits"

        def post(header):
            req = urllib.request.Request(url, b"", {"Authorization": header} if header else {}, method="POST")
            try:
                with urllib.request.urlopen(req, timeout=5) as r:  # noqa: S310
                    return r.status, json.loads(r.read())
            except urllib.error.HTTPError as exc:
                return exc.code, None

        assert post("Bearer ok") == (200, {"checked": True, "credits": 7})
        assert post("Bearer no") == (401, None) and post(None) == (401, None)
    finally:
        server.shutdown()
