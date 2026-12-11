import asyncio
import copy
import itertools
import logging

import google.auth.exceptions
import httpx

from notify import Notifier, composer
from notify.brevo import Brevo
from notify.fcm import FCM
from tests.conftest import CONTRACT_DIR, example

COMPOSER = composer(str(CONTRACT_DIR), "https://apparule.com")


class FakeFCM:
    def __init__(self):
        self.sent: list[dict] = []

    async def send(self, tokens, title=None, body=None, data=None):
        self.sent.append({"tokens": tokens, "title": title, "body": body, "data": data})
        return len(tokens)

    async def aclose(self):
        pass


class FakeBrevo:
    def __init__(self):
        self.sent: list[tuple] = []

    async def send(self, to_email, to_name, subject, text, html):
        self.sent.append((to_email, subject, text, html))
        return True


def _msg(**changes) -> dict:
    msg = copy.deepcopy(example("notifications.created")["data"])
    msg.update(changes)
    return msg


async def test_push_with_title_and_money_email():
    fcm, brevo = FakeFCM(), FakeBrevo()
    msg = _msg()
    msg["recipient"]["email"] = "tolu@example.com"
    await Notifier(fcm, brevo, COMPOSER).deliver(msg)
    assert fcm.sent[0]["title"] == "New quote" and fcm.sent[0]["data"]["ref_id"] == msg["ref"]["id"]
    [(to, subject, text, html)] = brevo.sent
    assert (to, subject) == ("tolu@example.com", "New quote")
    assert msg["text"] in text and "Amount: ₦45,000" in text and "View Quote: https://apparule.com/dashboard/orders/" + msg["ref"]["id"] in text
    assert "prefers-color-scheme:dark" in html and "APPARULE BY CUESOFT" in html


async def test_push_reads_push_text_and_the_email_keeps_the_amount():
    fcm, brevo = FakeFCM(), FakeBrevo()
    msg = _msg(kind="ad_ended", ref={"kind": "campaign", "id": "c1"}, text="NGN 8,400 of unspent budget was refunded for Lace", push_text="Unspent budget was refunded for Lace")
    msg["recipient"]["email"] = "tolu@example.com"
    await Notifier(fcm, brevo, COMPOSER).deliver(msg)
    assert fcm.sent[0]["body"] == "Unspent budget was refunded for Lace"
    [(to, subject, text, html)] = brevo.sent
    assert (to, subject) == ("tolu@example.com", "Apparule")
    assert "NGN 8,400 of unspent budget was refunded for Lace" in text and "Amount: ₦45,000" in text and 'href="https://apparule.com/dashboard/ads/c1"' in html


async def test_payouts_on_is_pushed_and_emailed_without_an_amount():
    fcm, brevo = FakeFCM(), FakeBrevo()
    msg = _msg(kind="payout_ready", ref={"kind": "account", "id": "a1"}, text="Payouts are on. Your earnings will now be paid to your Stripe account.")
    msg.pop("money")
    msg["recipient"]["email"] = "tolu@example.com"
    await Notifier(fcm, brevo, COMPOSER).deliver(msg)
    assert fcm.sent[0]["title"] == "Payouts are on" and fcm.sent[0]["data"]["ref_kind"] == "account"
    [(to, subject, text, html)] = brevo.sent
    assert (to, subject) == ("tolu@example.com", "Payouts are on")
    assert msg["text"] in text and "Amount" not in text and "View Earnings: https://apparule.com/dashboard/earnings" in text


async def test_capture_results_go_silent_and_without_email():
    fcm, brevo = FakeFCM(), FakeBrevo()
    msg = _msg(kind="capture_result", ref={"kind": "session", "id": "s1"})
    msg.pop("money")
    await Notifier(fcm, brevo, COMPOSER).deliver(msg)
    assert fcm.sent[0]["title"] is None and brevo.sent == []


_like_ids = itertools.count()


def _like() -> dict:
    msg = _msg(kind="like", ref={"kind": "post", "id": "p1"}, notification_id=f"like-{next(_like_ids)}")
    msg.pop("money")
    return msg


async def test_social_pushes_coalesce_until_the_window_is_flushed():
    fcm = FakeFCM()
    notifier = Notifier(fcm, None, COMPOSER, window_seconds=0.05)
    for _ in range(4):
        await notifier.deliver(_like())
    assert len(fcm.sent) == 1  # the first goes at once
    assert await notifier.flush_due() == 0  # the window is still open
    await asyncio.sleep(0.1)
    assert await notifier.flush_due() == 1
    assert fcm.sent[-1]["body"] == "3 new likes"
    assert await notifier.flush_due() == 0


async def test_a_social_notification_leaves_no_task_to_run_after_the_response():
    notifier = Notifier(FakeFCM(), None, COMPOSER, window_seconds=0.05)
    before = asyncio.all_tasks()
    await notifier.deliver(_like())
    await notifier.deliver(_like())
    assert asyncio.all_tasks() == before


async def test_a_closed_window_is_sent_before_a_new_one_replaces_it():
    fcm = FakeFCM()
    notifier = Notifier(fcm, None, COMPOSER, window_seconds=0.05)
    for _ in range(3):
        await notifier.deliver(_like())
    await asyncio.sleep(0.1)
    await notifier.deliver(_like())
    assert [s["body"] for s in fcm.sent][1] == "2 new likes"
    assert len(fcm.sent) == 3  # the first push, the summary, then the new window's first push


async def test_closing_the_notifier_sends_every_open_summary():
    fcm = FakeFCM()
    notifier = Notifier(fcm, None, COMPOSER, window_seconds=300)
    await notifier.deliver(_like())
    await notifier.deliver(_like())
    await notifier.aclose()
    assert fcm.sent[-1]["body"] == "1 new likes" and await notifier.flush_due(force=True) == 0


async def test_a_failing_summary_push_does_not_fail_the_flush():
    class Down(FakeFCM):
        async def send(self, tokens, title=None, body=None, data=None):
            if body and body.endswith("new likes"):
                raise RuntimeError("fcm away")
            return await super().send(tokens, title, body, data)

    notifier = Notifier(Down(), None, COMPOSER, window_seconds=0.01)
    await notifier.deliver(_like())
    await notifier.deliver(_like())
    await asyncio.sleep(0.05)
    assert await notifier.flush_due() == 0


async def test_no_tokens_no_push():
    fcm = FakeFCM()
    msg = _msg()
    msg["recipient"]["push_tokens"] = []
    await Notifier(fcm, None, COMPOSER).deliver(msg)
    assert fcm.sent == []


class RefusingCredentials:
    valid = False

    def refresh(self, request):
        raise google.auth.exceptions.RefreshError("no access")


async def test_push_auth_failure_is_logged_not_raised(caplog):
    async with httpx.AsyncClient() as client:
        fcm = FCM("apparule", client=client, credentials=RefusingCredentials())
        with caplog.at_level(logging.WARNING, logger="notify.fcm"):
            assert await fcm.send(["device-1", "device-2"], title="New quote", body="", data={}) == 0
    [line] = [r for r in caplog.records if r.getMessage() == "push failed"]
    assert (line.levelname, line.error, line.devices, line.failed) == ("WARNING", "RefreshError", 2, 2)


class ValidCredentials:
    valid = True
    token = "access"


async def test_a_push_that_misses_devices_is_logged_once_with_the_count(caplog):
    answers = iter([200, 404, 403])
    client = httpx.AsyncClient(transport=httpx.MockTransport(lambda request: httpx.Response(next(answers))))
    fcm = FCM("apparule", client=client, credentials=ValidCredentials())
    with caplog.at_level(logging.WARNING, logger="notify.fcm"):
        assert await fcm.send(["a", "b", "c"], title="New like", body="", data={}) == 1
    [line] = [r for r in caplog.records if r.getMessage() == "push not delivered to every device"]
    assert (line.levelname, line.devices, line.sent, line.failed, line.refused) == ("WARNING", 3, 1, 2, "403x1,404x1")
    assert "access" not in caplog.text and '"a"' not in caplog.text
    await client.aclose()


async def test_a_push_that_reaches_every_device_logs_nothing(caplog):
    client = httpx.AsyncClient(transport=httpx.MockTransport(lambda request: httpx.Response(200)))
    fcm = FCM("apparule", client=client, credentials=ValidCredentials())
    with caplog.at_level(logging.WARNING, logger="notify.fcm"):
        assert await fcm.send(["a", "b"], title="New like", body="", data={}) == 2
    assert caplog.records == []
    await client.aclose()


async def test_a_redelivered_notification_is_not_pushed_or_emailed_twice():
    fcm, brevo = FakeFCM(), FakeBrevo()
    notifier = Notifier(fcm, brevo, COMPOSER)
    msg = _msg()
    msg["recipient"]["email"] = "tolu@example.com"
    await notifier.deliver(msg)
    await notifier.deliver(copy.deepcopy(msg))
    assert len(fcm.sent) == 1 and len(brevo.sent) == 1
    other = _msg(notification_id="another")
    other["recipient"]["email"] = "tolu@example.com"
    await notifier.deliver(other)
    assert len(fcm.sent) == 2 and len(brevo.sent) == 2


async def test_each_new_message_of_a_chat_pushes_though_the_chat_keeps_one_notification_id():
    fcm = FakeFCM()
    notifier = Notifier(fcm, None, COMPOSER)
    first = _msg(kind="message", ref={"kind": "conversation", "id": "c1"}, created_at="2026-12-11T01:20:35.000001Z")
    second = _msg(kind="message", ref={"kind": "conversation", "id": "c1"}, created_at="2026-12-11T01:21:10.000001Z")
    await notifier.deliver(first)
    await notifier.deliver(copy.deepcopy(first))
    await notifier.deliver(second)
    assert len(fcm.sent) == 2


async def test_a_failed_delivery_is_retried_not_remembered():
    class Flaky(FakeFCM):
        calls = 0

        async def send(self, tokens, title=None, body=None, data=None):
            Flaky.calls += 1
            if Flaky.calls == 1:
                raise RuntimeError("fcm down")
            return await super().send(tokens, title, body, data)

    fcm = Flaky()
    notifier = Notifier(fcm, None, COMPOSER)
    msg = _msg()
    try:
        await notifier.deliver(msg)
    except RuntimeError:
        pass
    await notifier.deliver(msg)
    assert len(fcm.sent) == 1


async def test_brevo_sends_nothing_to_reserved_addresses():
    calls = []

    def handler(request: httpx.Request) -> httpx.Response:
        calls.append(request)
        return httpx.Response(201, json={})

    brevo = Brevo("key", "noreply@example.com", "Apparule", httpx.AsyncClient(transport=httpx.MockTransport(handler)))
    for address in ("temi.adeyemi@apparule.test", "a@B.INVALID", "a@host.example", "a@localhost"):
        assert await brevo.send(address, "A", "Subject", "Text", "<p>Text</p>") is False
    assert calls == []
    assert await brevo.send("real@person.com", "A", "Subject", "Text", "<p>Text</p>") is True
    assert len(calls) == 1
