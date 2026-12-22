"""A refund or payout is made once per key, however often the bus delivers its
message (both buses deliver at least once) and however long after Stripe has
forgotten the idempotency key: each client first asks the provider for what it
already did under the key, and refunds nothing when it cannot tell."""

import asyncio
import json

import httpx
import pytest

from payments import ads
from payments.movements import Movements
from paystack import Paystack
from stripe import Stripe
from tests.test_money import FEE, _delivered, _settled_in_part, _stripe_delivered

CAMPAIGN = "44444444-4444-4444-8444-444444444444"


class PaystackBook:
    """A Paystack that keeps its refunds. With `timeout`, it makes the first
    refund and then never answers, as a call cut off mid-flight does."""

    def __init__(self, timeout: bool = False, refunds: list[dict] | None = None, list_status: int = 200):
        self.refunds = list(refunds or [])
        self.timeout = timeout
        self.list_status = list_status
        self.posts = 0

    def handler(self, request: httpx.Request) -> httpx.Response:
        if request.method == "GET" and request.url.path == "/refund":
            if self.list_status != 200:
                return httpx.Response(self.list_status, json={"status": False, "message": "down"})
            return httpx.Response(200, json={"status": True, "data": self.refunds})
        if request.method == "POST" and request.url.path == "/refund":
            body = json.loads(request.content)
            self.posts += 1
            refund = {
                "id": 100 + self.posts,
                "transaction": 4099260516,
                "transaction_reference": "apr_ref",
                "amount": body["amount"],
                "status": "pending",
                "merchant_note": body.get("merchant_note"),
            }
            self.refunds.append(refund)
            if self.timeout:
                self.timeout = False
                raise httpx.ReadTimeout("cut off", request=request)
            return httpx.Response(200, json={"status": True, "data": refund})
        if request.method == "POST" and request.url.path == "/transfer":
            return httpx.Response(200, json={"status": True, "data": {"transfer_code": "TRF_1", "status": "success"}})
        return httpx.Response(404, json={"status": False, "message": "no route"})

    def client(self) -> Paystack:
        return Paystack("sk_test", client=httpx.AsyncClient(transport=httpx.MockTransport(self.handler)), retries=1, backoff=0)


class StripeBook:
    """A Stripe that keeps refunds and transfers but has forgotten every
    idempotency key (past its 24 hours), so only the lookup can stop a repeat."""

    def __init__(self, timeout: bool = False):
        self.refunds: list[dict] = []
        self.transfers: list[dict] = []
        self.timeout = timeout
        self.posts = 0

    def handler(self, request: httpx.Request) -> httpx.Response:
        if request.method == "GET":
            params = dict(request.url.params)
            if request.url.path == "/v1/refunds":
                data = [r for r in self.refunds if r["payment_intent"] == params.get("payment_intent")]
            else:
                data = [t for t in self.transfers if t["transfer_group"] == params.get("transfer_group")]
            return httpx.Response(200, json={"data": data, "has_more": False})
        form = dict(httpx.QueryParams(request.content.decode()))
        self.posts += 1
        if request.url.path == "/v1/refunds":
            item = {
                "id": f"re_{self.posts}",
                "payment_intent": form["payment_intent"],
                "amount": int(form["amount"]),
                "status": "succeeded",
                "metadata": {"apparule_key": form.get("metadata[apparule_key]")},
            }
            self.refunds.append(item)
        else:
            item = {"id": f"tr_{self.posts}", "transfer_group": form["transfer_group"], "amount": int(form["amount"]), "reversed": False}
            self.transfers.append(item)
        if self.timeout:
            self.timeout = False
            raise httpx.ReadTimeout("cut off", request=request)
        return httpx.Response(200, json=item)

    def client(self) -> Stripe:
        return Stripe("sk_test", client=httpx.AsyncClient(transport=httpx.MockTransport(self.handler)), retries=1, backoff=0)


async def test_a_partial_dispute_refund_redelivered_after_a_timeout_refunds_once():
    book = PaystackBook(timeout=True)
    msg = _settled_in_part()
    first = await Movements(book.client(), FEE).outcomes(msg)
    # Paystack took the call but the answer never came: the refund waits, the payout is held.
    assert [o["kind"] for o in first] == ["refund_failed"] and first[0]["reason"] == "provider_error"
    again = await Movements(book.client(), FEE).outcomes(msg)
    assert [o["kind"] for o in again] == ["refund_issued", "payout_released"]
    assert book.posts == 1 and len(book.refunds) == 1
    assert again[0]["provider_ref"] == "101"


async def test_a_paystack_order_refund_delivered_twice_refunds_once():
    book = PaystackBook()
    msg = _delivered() | {"to": "refunded", "from": "paid"}
    one = await Movements(book.client(), FEE).on_transition(msg)
    two = await Movements(book.client(), FEE).on_transition(msg)
    assert one["kind"] == two["kind"] == "refund_issued" and one["provider_ref"] == two["provider_ref"]
    assert book.posts == 1


async def test_a_paystack_ad_refund_redelivered_after_a_timeout_refunds_once():
    book = PaystackBook(timeout=True)
    charge = {"reference": "adc_a_1", "provider": "paystack", "provider_ref": "4099260516", "budget_minor": 1_000_000, "vat_minor": 75_000, "refunded_minor": 0}
    msg = {"campaign_id": CAMPAIGN, "reason": "ended", "currency": "NGN", "impressions": {"feed": 0, "story": 0}, "cpm_minor": {}, "charges": [charge]}
    first = await ads.refund(msg, book.client(), None)
    assert first[0]["kind"] == "ad_refund_failed" and first[0]["reason"] == "provider_error"
    again = await ads.refund(msg, book.client(), None)
    assert again[0]["kind"] == "ad_refund_issued" and book.posts == 1


async def test_a_stripe_refund_redelivered_after_its_key_expired_refunds_once():
    book = StripeBook(timeout=True)
    msg = _stripe_delivered() | {"to": "refunded", "from": "paid"}
    first = await Movements(None, FEE, book.client()).on_transition(msg)
    assert first["kind"] == "refund_failed" and first["reason"] == "provider_error"
    again = await Movements(None, FEE, book.client()).on_transition(msg)
    assert again["kind"] == "refund_issued" and again["provider_ref"] == "re_1" and book.posts == 1


async def test_a_stripe_payout_redelivered_after_its_key_expired_pays_once():
    book = StripeBook(timeout=True)
    msg = _stripe_delivered()
    first = await Movements(None, FEE, book.client()).on_transition(msg)
    assert first["kind"] == "payout_failed"
    again = await Movements(None, FEE, book.client()).on_transition(msg)
    assert again["kind"] == "payout_released" and book.posts == 1 and len(book.transfers) == 1


async def test_a_refund_lookup_that_fails_refunds_nothing():
    book = PaystackBook(list_status=503)
    out = await Movements(book.client(), FEE).on_transition(_delivered() | {"to": "refunded", "from": "paid"})
    assert out["kind"] == "refund_failed" and out["reason"] == "provider_error" and book.posts == 0


@pytest.mark.parametrize("known", [0, 1_000_000], ids=["none-known", "some-known"])
async def test_refunds_we_cannot_account_for_stop_the_refund(known):
    # Someone refunded 2,000,000 by hand on the dashboard: common knows of less.
    book = PaystackBook(refunds=[{"id": 9, "transaction": 4099260516, "amount": 2_000_000, "status": "processed", "merchant_note": ""}])
    msg = _delivered() | {"to": "refunded", "from": "paid"}
    if known:
        msg["payment"] = msg["payment"] | {"refunded": {"amount": known, "currency": "NGN"}}
    out = await Movements(book.client(), FEE).on_transition(msg)
    assert out["kind"] == "refund_failed" and out["reason"] == "refund_unconfirmed" and book.posts == 0


async def test_a_failed_earlier_refund_does_not_count():
    book = PaystackBook(refunds=[{"id": 9, "transaction": 4099260516, "amount": 4_500_000, "status": "failed", "merchant_note": "apparule:x"}])
    out = await Movements(book.client(), FEE).on_transition(_delivered() | {"to": "refunded", "from": "paid"})
    assert out["kind"] == "refund_issued" and book.posts == 1


def test_lookup_pages_through_every_refund():
    pages = {
        1: [{"id": i, "transaction": 1, "amount": 1, "status": "processed", "merchant_note": ""} for i in range(100)],
        2: [{"id": 500, "transaction": 4099260516, "amount": 7, "status": "processed", "merchant_note": "apparule:k"}],
    }

    def handler(request: httpx.Request) -> httpx.Response:
        if request.method == "GET":
            return httpx.Response(200, json={"status": True, "data": pages.get(int(request.url.params["page"]), [])})
        raise AssertionError("a refund already made under its key was made again")

    client = Paystack("sk_test", client=httpx.AsyncClient(transport=httpx.MockTransport(handler)), backoff=0)
    assert asyncio.run(client.refund("4099260516", 7, "k"))["id"] == 500


async def test_a_refund_post_that_times_out_is_not_retried_in_the_same_delivery():
    book = PaystackBook(timeout=True)
    client = Paystack("sk_test", client=httpx.AsyncClient(transport=httpx.MockTransport(book.handler)), retries=3, backoff=0)
    out = await Movements(client, FEE).on_transition(_delivered() | {"to": "refunded", "from": "paid"})
    assert out["kind"] == "refund_failed" and out["reason"] == "provider_error"
    assert book.posts == 1 and len(book.refunds) == 1


async def test_a_later_refund_of_a_partly_refunded_ad_charge_is_a_new_refund():
    book = PaystackBook()
    charge = {"reference": "adc_a_1", "provider": "paystack", "provider_ref": "4099260516", "budget_minor": 1_000_000, "vat_minor": 0, "refunded_minor": 0}
    msg = {"campaign_id": CAMPAIGN, "reason": "ended", "currency": "NGN", "impressions": {"feed": 0, "story": 0}, "cpm_minor": {}, "charges": [charge]}
    first = await ads.refund(msg | {"charges": [charge | {"budget_minor": 400_000}]}, book.client(), None)
    later = await ads.refund(msg | {"charges": [charge | {"refunded_minor": 400_000}]}, book.client(), None)
    assert first[0]["kind"] == later[0]["kind"] == "ad_refund_issued"
    assert book.posts == 2 and first[0]["outcome_id"] != later[0]["outcome_id"]


async def test_a_refund_naming_its_transaction_as_an_object_is_found():
    note = "apparule:refund-" + _delivered()["transition_id"]
    book = PaystackBook(refunds=[{"id": 7, "transaction": {"id": 4099260516, "reference": "x"}, "amount": 4_500_000, "status": "processed", "merchant_note": note}])
    msg = _delivered() | {"to": "refunded", "from": "paid"}
    msg["transition_id"] = _delivered()["transition_id"]
    out = await Movements(book.client(), FEE).on_transition(msg)
    assert out["kind"] == "refund_issued" and out["provider_ref"] == "7" and book.posts == 0


async def test_without_a_transaction_id_an_unreadable_refund_stops_the_refund():
    book = PaystackBook(refunds=[{"id": 7, "transaction": 123, "amount": 10, "status": "processed", "merchant_note": ""}])
    msg = _delivered() | {"to": "refunded", "from": "paid"}
    msg["payment"] = {k: v for k, v in msg["payment"].items() if k != "provider_transaction_id"}
    out = await Movements(book.client(), FEE).on_transition(msg)
    assert out["kind"] == "refund_failed" and out["reason"] == "refund_unconfirmed" and book.posts == 0


@pytest.mark.parametrize("body", [{"status": True, "data": None}, {"status": True, "data": {"oops": 1}}], ids=["null", "object"])
def test_a_refund_list_of_the_wrong_shape_refunds_nothing(body):
    posts = []

    def handler(request: httpx.Request) -> httpx.Response:
        if request.method == "POST":
            posts.append(1)
        return httpx.Response(200, json=body)

    client = Paystack("sk_test", client=httpx.AsyncClient(transport=httpx.MockTransport(handler)), backoff=0)
    from paystack import PaystackUnavailable

    with pytest.raises(PaystackUnavailable):
        asyncio.run(client.refund("4099260516", 7, "k"))
    assert posts == []


def test_the_lookup_reads_as_many_pages_as_paystack_says():
    seen = []

    def handler(request: httpx.Request) -> httpx.Response:
        page = int(request.url.params["page"])
        seen.append(page)
        data = (
            [{"id": 800, "transaction": 4099260516, "amount": 7, "status": "processed", "merchant_note": "apparule:k"}]
            if page == 3
            else [{"id": page, "transaction": 1, "amount": 1, "status": "processed"}]
        )
        return httpx.Response(200, json={"status": True, "data": data, "meta": {"pageCount": 3}})

    client = Paystack("sk_test", client=httpx.AsyncClient(transport=httpx.MockTransport(handler)), backoff=0)
    assert asyncio.run(client.refund("4099260516", 7, "k"))["id"] == 800 and seen == [1, 2, 3]


async def test_an_ad_refund_starts_no_paystack_refund_past_its_deadline(monkeypatch):
    import payments.ads as ads_module

    monkeypatch.setattr(ads_module, "REFUND_START_SECONDS", -1.0)
    book = PaystackBook()
    charge = {"reference": "adc_a_1", "provider": "paystack", "provider_ref": "4099260516", "budget_minor": 1_000_000, "vat_minor": 0, "refunded_minor": 0}
    msg = {"campaign_id": CAMPAIGN, "reason": "ended", "currency": "NGN", "impressions": {"feed": 0, "story": 0}, "cpm_minor": {}, "charges": [charge]}
    out = await ads.refund(msg, book.client(), None)
    assert out[0]["kind"] == "ad_refund_failed" and out[0]["reason"] == "provider_error" and book.posts == 0
