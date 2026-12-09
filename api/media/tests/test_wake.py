"""After a result, the service settles common: with common's ID token on Cloud Run, never raising, a timed-out call counted as dispatched."""

import httpx

from wake import CommonWaker

BASE = "https://apparule-api-common.example.run.app"


def transport(calls, answer=None, raise_exc=None):
    def handle(request: httpx.Request) -> httpx.Response:
        calls.append(request)
        if raise_exc:
            raise raise_exc
        return answer or httpx.Response(200, json={"caught_up": True})

    return httpx.MockTransport(handle)


async def test_no_url_means_nothing_to_wake():
    calls = []
    assert await CommonWaker("", True, transport=transport(calls)).settle("apparule.capture.measured") == "off"
    assert calls == []


async def test_on_cloud_run_it_posts_settle_with_an_id_token_for_commons_url():
    calls, audiences = [], []

    def token(audience):
        audiences.append(audience)
        return "tok"

    waker = CommonWaker(BASE + "/", True, token=token, transport=transport(calls))
    assert await waker.settle("apparule.capture.measured") == "settled"
    assert [(r.method, str(r.url)) for r in calls] == [("POST", BASE + "/internal/settle")]
    assert calls[0].headers["authorization"] == "Bearer tok" and audiences == [BASE]


async def test_off_cloud_run_it_sends_no_token():
    calls = []

    def token(audience):
        raise AssertionError("no token off Cloud Run")

    assert await CommonWaker(BASE, False, token=token, transport=transport(calls)).settle("r") == "settled"
    assert "authorization" not in calls[0].headers


async def test_a_call_that_times_out_after_it_was_sent_is_dispatched():
    calls = []
    waker = CommonWaker(BASE, False, transport=transport(calls, raise_exc=httpx.ReadTimeout("slow")))
    assert await waker.settle("r") == "dispatched" and len(calls) == 1


async def test_a_refused_call_or_a_token_failure_is_logged_never_raised():
    calls = []
    assert await CommonWaker(BASE, False, transport=transport(calls, answer=httpx.Response(403))).settle("r") == "failed"

    def broken(audience):
        raise RuntimeError("metadata server")

    assert await CommonWaker(BASE, True, token=broken, transport=transport(calls)).settle("r") == "failed"
    assert len(calls) == 1  # nothing was sent without a token
    assert await CommonWaker(BASE, False, transport=transport(calls, raise_exc=httpx.ConnectError("down"))).settle("r") == "failed"
