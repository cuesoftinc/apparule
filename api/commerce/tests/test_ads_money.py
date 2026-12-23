"""Ad money (flows/ads.md §5, C67): a charge settles with its VAT apart, spend is
recognised from impressions, and the unspent remainder is refunded with its
share of the VAT, newest charge first."""

import asyncio

import httpx
import pytest

from kafka import topics
from payments import ads, settle
from stripe import Stripe
from tests.conftest import FakePaystack, ok

CAMPAIGN = "44444444-4444-4444-8444-444444444444"
EVENT = "11111111-1111-4111-8111-111111111111"


def _charge(**changes) -> dict:
    msg = {
        "provider_event_id": EVENT,
        "provider": "stripe",
        "event": "charge.success",
        "received_at": "2026-12-06T12:00:00Z",
        "payload": {
            "id": "cs_test_1",
            "status": "success",
            "reference": "adc_44444444444444448444444444444444_1",
            "amount": 1_075_000,
            "currency": "USD",
            "domain": "test",
            "provider_ref": "pi_1",
        },
        "ad_charge": {
            "campaign_id": CAMPAIGN,
            "charge_id": "22222222-2222-4222-8222-222222222222",
            "campaign_status": "approved",
            "payment": {"amount": 1_000_000, "currency": "USD"},
            "vat": {"amount": 75_000, "currency": "USD"},
            "reference": "adc_44444444444444448444444444444444_1",
        },
    }
    msg["payload"].update(changes.pop("payload", {}))
    msg["ad_charge"].update(changes)
    return msg


def test_a_charge_with_vat_settles_into_escrow_and_vat_payable(contract):
    out = settle.decide(_charge(), 1000)
    contract.validate_data(topics.PAYMENTS_OUTCOME, out)
    assert out["kind"] == "ad_charge_settled"
    assert out["ad_amount"] == {"amount": 1_000_000, "currency": "USD"}
    assert out["ad_vat"] == {"amount": 75_000, "currency": "USD"}
    assert sum(line["amount"] for line in out["ledger"]) == 0
    assert {line["account"]: line["amount"] for line in out["ledger"]} == {"customer_funds": -1_075_000, "ad_escrow": 1_000_000, "vat_payable": 75_000}
    assert out["provider_ref"] == "pi_1"
    assert settle.decide(_charge(), 1000)["outcome_id"] == out["outcome_id"]


def test_a_zero_rated_charge_carries_no_vat_line(contract):
    out = settle.decide(_charge(vat={"amount": 0, "currency": "USD"}, payload={"amount": 1_000_000}), 1000)
    contract.validate_data(topics.PAYMENTS_OUTCOME, out)
    assert "ad_vat" not in out
    assert [line["account"] for line in out["ledger"]] == ["customer_funds", "ad_escrow"]


@pytest.mark.parametrize(
    "changes, reason",
    [
        ({"payload": {"amount": 1_000_000}}, "amount_mismatch"),
        ({"payload": {"currency": "GBP"}}, "currency_mismatch"),
        ({"payload": {"status": "failed"}}, "provider_error"),
        ({"campaign_status": "rejected"}, "order_not_payable"),
        ({"campaign_status": "ended"}, "order_not_payable"),
    ],
)
def test_a_charge_that_disagrees_is_rejected_with_its_reason(contract, changes, reason):
    out = settle.decide(_charge(**changes), 1000)
    contract.validate_data(topics.PAYMENTS_OUTCOME, out)
    assert out["kind"] == "ad_charge_rejected"
    assert out["reason"] == reason


def test_an_unknown_ad_reference_decides_nothing():
    msg = _charge()
    msg["ad_charge"] = None
    assert settle.decide(msg, 1000) is None


def test_the_state_after_a_charge_is_active_and_never_lowers_the_spend(contract):
    msg = _charge(spent={"total": 4000, "feed": 4000, "story": 0})
    out = settle.decide(msg, 1000)
    state = ads.state_after_charge(msg, out)
    contract.validate_data(topics.ADS_CAMPAIGN_STATE, state)
    assert state["state"] == "active"
    assert state["spent"]["total"]["amount"] == 4000


def test_an_ad_charge_outcome_and_the_state_after_it_share_a_topic_and_an_ordering_key():
    # Split across topics, the state could arrive before the paid outcome and be ignored, so the paid ad would never serve.
    msg = _charge()
    out = settle.decide(msg, 1000)
    assert out["kind"] == "ad_charge_settled"
    state = ads.state_after_charge(msg, out)
    assert settle.ordering_key(out, msg) == state["campaign_id"]
    assert topics.pubsub_topic_id("apparule", topics.PAYMENTS_OUTCOME) == topics.pubsub_topic_id("apparule", topics.ADS_CAMPAIGN_STATE)
    assert topics.TOPIC_FOR[topics.PAYMENTS_OUTCOME] == topics.TOPIC_FOR[topics.ADS_CAMPAIGN_STATE]


def _batch(feed=0, story=0, budget=1_000_000, cpm=None):
    return {
        "batch_id": "33333333-3333-4333-8333-333333333333",
        "campaign_id": CAMPAIGN,
        "currency": "USD",
        "impressions": {"feed": feed, "story": story},
        "cpm_minor": cpm or {"feed": 200, "story": 300},
        "budget_minor": budget,
    }


def test_spend_is_recognised_per_placement_rounded_down(contract):
    state = ads.spend(_batch(feed=3201, story=1001))
    contract.validate_data(topics.ADS_CAMPAIGN_STATE, state)
    assert state["spent"] == {"total": {"amount": 940, "currency": "USD"}, "feed": 640, "story": 300}
    assert state["state"] == "active"


def test_spend_never_passes_the_budget_and_marks_it_used(contract):
    state = ads.spend(_batch(feed=10_000_000, story=1, budget=5_000))
    contract.validate_data(topics.ADS_CAMPAIGN_STATE, state)
    assert state["spent"]["total"]["amount"] == 5_000
    assert state["state"] == "budget_used"


def test_a_replayed_or_duplicated_batch_recognises_the_same_spend_never_more():
    batch = _batch(feed=3201, story=1001)
    first = ads.spend(batch)
    for _ in range(3):
        again = ads.spend(dict(batch))
        assert again["spent"] == first["spent"]
        assert again["batch_id"] == first["batch_id"]
    # The totals are cumulative: a later batch of the same impressions adds nothing.
    assert ads.spend({**batch, "batch_id": "55555555-5555-4555-8555-555555555555"})["spent"] == first["spent"]


def test_a_batch_without_a_budget_decides_nothing():
    batch = _batch(feed=100)
    del batch["budget_minor"]
    assert ads.spend(batch) is None


def _refund_request(charges, feed=0, story=0):
    return {
        "campaign_id": CAMPAIGN,
        "reason": "ended",
        "currency": "USD",
        "impressions": {"feed": feed, "story": story},
        "cpm_minor": {"feed": 200, "story": 300},
        "charges": charges,
    }


def _stripe(calls):
    def handler(request: httpx.Request) -> httpx.Response:
        if request.method == "GET":
            return httpx.Response(200, json={"data": [], "has_more": False})  # no earlier refund or transfer
        calls.append((request.method, request.url.path, dict(httpx.QueryParams(request.content.decode())), request.headers.get("Idempotency-Key")))
        return httpx.Response(200, json={"id": "re_1", "status": "succeeded"})

    return Stripe("sk_test", client=httpx.AsyncClient(transport=httpx.MockTransport(handler)), backoff=0)


def test_the_unspent_remainder_is_refunded_with_its_share_of_vat(contract):
    calls: list = []
    charge = {"reference": "adc_a_1", "provider": "stripe", "provider_ref": "pi_1", "budget_minor": 1_000_000, "vat_minor": 75_000, "refunded_minor": 0}
    # 2,000,000 feed impressions at 200 per 1,000 recognise 400,000.
    outcomes = asyncio.run(ads.refund(_refund_request([charge], feed=2_000_000), None, _stripe(calls)))
    assert len(outcomes) == 1
    out = outcomes[0]
    contract.validate_data(topics.PAYMENTS_OUTCOME, out)
    assert out["kind"] == "ad_refund_issued"
    assert out["ad_amount"]["amount"] == 600_000
    assert out["ad_vat"]["amount"] == 45_000
    assert sum(line["amount"] for line in out["ledger"]) == 0
    key = f"ad-refund-{CAMPAIGN}:adc_a_1"
    assert calls == [("POST", "/v1/refunds", {"payment_intent": "pi_1", "amount": "645000", "metadata[apparule_key]": key}, key)]


def test_a_top_up_is_refunded_before_the_first_charge():
    calls: list = []
    first = {"reference": "adc_a_1", "provider": "stripe", "provider_ref": "pi_1", "budget_minor": 1_000_000, "vat_minor": 75_000, "refunded_minor": 0}
    top_up = {"reference": "adc_a_2", "provider": "stripe", "provider_ref": "pi_2", "budget_minor": 500_000, "vat_minor": 37_500, "refunded_minor": 0}
    outcomes = asyncio.run(ads.refund(_refund_request([first, top_up], feed=2_500_000), None, _stripe(calls)))
    # 500,000 recognised of 1,500,000 paid: 1,000,000 comes back, the top-up first.
    assert [o["reference"] for o in outcomes] == ["adc_a_2", "adc_a_1"]
    assert [o["ad_amount"]["amount"] for o in outcomes] == [500_000, 500_000]
    assert sum(o["ad_amount"]["amount"] for o in outcomes) == 1_000_000


def test_a_campaign_that_spent_its_whole_budget_refunds_nothing():
    charge = {"reference": "adc_a_1", "provider": "stripe", "provider_ref": "pi_1", "budget_minor": 1_000, "vat_minor": 75, "refunded_minor": 0}
    assert asyncio.run(ads.refund(_refund_request([charge], feed=99_999_999), None, _stripe([]))) == []


def test_a_paystack_charge_is_refunded_through_paystack():
    fake = FakePaystack({("POST", "/refund"): ok({"id": 9001})})
    charge = {"reference": "adc_a_1", "provider": "paystack", "provider_ref": "4099260516", "budget_minor": 1_000_000, "vat_minor": 75_000, "refunded_minor": 0}
    outcomes = asyncio.run(ads.refund(_refund_request([charge]), fake.client(), None))
    assert outcomes[0]["kind"] == "ad_refund_issued"
    assert fake.calls == [("POST", "/refund", {"transaction": "4099260516", "amount": 1_075_000, "merchant_note": f"apparule:ad-refund-{CAMPAIGN}:adc_a_1"})]


def test_a_provider_that_is_away_fails_the_refund_for_a_human():
    def handler(request: httpx.Request) -> httpx.Response:
        if request.method == "GET":
            return httpx.Response(200, json={"data": [], "has_more": False})  # no earlier refund or transfer
        return httpx.Response(503)

    down = Stripe("sk_test", client=httpx.AsyncClient(transport=httpx.MockTransport(handler)), retries=1, backoff=0)
    charge = {"reference": "adc_a_1", "provider": "stripe", "provider_ref": "pi_1", "budget_minor": 1_000_000, "vat_minor": 0, "refunded_minor": 0}
    outcomes = asyncio.run(ads.refund(_refund_request([charge]), None, down))
    assert outcomes[0]["kind"] == "ad_refund_failed"
    assert outcomes[0]["reason"] == "provider_error"


def test_a_charge_with_no_provider_reference_cannot_be_refunded():
    charge = {"reference": "adc_a_1", "provider": "stripe", "budget_minor": 1_000_000, "vat_minor": 0, "refunded_minor": 0}
    outcomes = asyncio.run(ads.refund(_refund_request([charge]), None, _stripe([])))
    assert outcomes[0]["kind"] == "ad_refund_failed"


def test_an_apple_iap_charge_settles_with_no_vat_line(contract):
    msg = _charge(
        payment={"amount": 2_500, "currency": "USD"},
        vat={"amount": 0, "currency": "USD"},
        payload={"id": "2000000111", "amount": 2_500, "provider_ref": "2000000111", "domain": "Production"},
    )
    msg["provider"] = "apple_iap"
    contract.validate_data(topics.PROVIDER_EVENT, msg)
    out = settle.decide(msg, 1000)
    contract.validate_data(topics.PAYMENTS_OUTCOME, out)
    assert out["kind"] == "ad_charge_settled"
    assert out["ad_amount"] == {"amount": 2_500, "currency": "USD"}
    assert "ad_vat" not in out
    assert {line["account"]: line["amount"] for line in out["ledger"]} == {"customer_funds": -2_500, "ad_escrow": 2_500}
    assert out["provider_ref"] == "2000000111"


def test_an_apple_iap_charge_comes_back_as_credit_never_as_money(contract):
    apple = {"reference": "adc_a_2", "provider": "apple_iap", "provider_ref": "2000000111", "budget_minor": 2_500, "vat_minor": 0, "refunded_minor": 0}
    outcomes = asyncio.run(ads.refund(_refund_request([apple]), FakePaystack({}).client(), _stripe([])))
    assert [o["kind"] for o in outcomes] == ["ad_credit_issued"]
    out = outcomes[0]
    contract.validate_data(topics.PAYMENTS_OUTCOME, out)
    assert out["ad_amount"] == {"amount": 2_500, "currency": "USD"}
    assert {line["account"]: line["amount"] for line in out["ledger"]} == {"ad_escrow": -2_500, "ad_credit": 2_500}
    assert out["reference"] == "adc_a_2"


def test_what_was_spent_is_not_returned_as_credit():
    apple = {"reference": "adc_a_2", "provider": "apple_iap", "provider_ref": "2000000111", "budget_minor": 2_500, "vat_minor": 0, "refunded_minor": 0}
    # 5 000 feed impressions at 200 per 1 000 is 1 000 spent.
    outcomes = asyncio.run(ads.refund(_refund_request([apple], feed=5_000), None, _stripe([])))
    assert outcomes[0]["ad_amount"] == {"amount": 1_500, "currency": "USD"}


def test_a_credit_charge_goes_back_as_credit():
    part = {"reference": "adc_a_1c", "provider": "promo_credit", "budget_minor": 1_000, "vat_minor": 0, "refunded_minor": 0}
    outcomes = asyncio.run(ads.refund(_refund_request([part]), None, _stripe([])))
    assert [(o["kind"], o["ad_amount"]["amount"]) for o in outcomes] == [("ad_credit_issued", 1_000)]


def test_credit_already_returned_is_not_returned_twice():
    apple = {"reference": "adc_a_2", "provider": "apple_iap", "provider_ref": "2000000111", "budget_minor": 2_500, "vat_minor": 0, "refunded_minor": 2_500}
    assert asyncio.run(ads.refund(_refund_request([apple]), None, _stripe([]))) == []


def test_the_stripe_charge_under_an_apple_one_still_takes_the_remainder_as_money():
    calls = []
    first = {"reference": "adc_a_1", "provider": "stripe", "provider_ref": "pi_1", "budget_minor": 1_000_000, "vat_minor": 75_000, "refunded_minor": 0}
    apple = {"reference": "adc_a_2", "provider": "apple_iap", "provider_ref": "2000000111", "budget_minor": 2_500, "vat_minor": 0, "refunded_minor": 0}
    outcomes = asyncio.run(ads.refund(_refund_request([first, apple], feed=2_500), None, _stripe(calls)))
    assert [(o["reference"], o["kind"]) for o in outcomes] == [("adc_a_2", "ad_credit_issued"), ("adc_a_1", "ad_refund_issued")]
    assert calls[0][2]["payment_intent"] == "pi_1"


def test_a_charge_the_credit_pays_comes_out_of_the_credit_account(contract):
    msg = _charge(
        payment={"amount": 2_500, "currency": "USD"},
        vat={"amount": 0, "currency": "USD"},
        payload={
            "id": "credit:adc_x_1",
            "status": "success",
            "reference": "adc_44444444444444448444444444444444_1",
            "amount": 2_500,
            "currency": "USD",
            "provider_ref": "credit:adc_x_1",
        },
    )
    msg["provider"] = "promo_credit"
    contract.validate_data(topics.PROVIDER_EVENT, msg)
    out = settle.decide(msg, 1000)
    contract.validate_data(topics.PAYMENTS_OUTCOME, out)
    assert out["kind"] == "ad_charge_settled"
    assert {line["account"]: line["amount"] for line in out["ledger"]} == {"ad_credit": -2_500, "ad_escrow": 2_500}


def test_the_money_invariant_holds_across_charge_spend_and_refund_for_any_ad_account():
    """Property test over ad accounts: for random budgets, VAT, currencies, spend
    batches (replayed and duplicated) and refund requests (asked twice), every
    outcome balances, spend never passes the budget, and what is refunded plus
    what is recognised is exactly what was paid for the budget."""
    import random

    for seed in range(200):
        rnd = random.Random(seed)
        currency = rnd.choice(["NGN", "USD", "GBP", "EUR"])
        budget = rnd.randint(1_000, 50_000_000)
        vat = budget * rnd.choice([0, 750]) // 10_000
        books: dict[str, int] = {}

        def post(out: dict, _books: dict[str, int] = books) -> None:
            assert sum(line["amount"] for line in out["ledger"]) == 0, out
            for line in out["ledger"]:
                _books[line["account"]] = _books.get(line["account"], 0) + line["amount"]

        msg = _charge(payment={"amount": budget, "currency": currency}, vat={"amount": vat, "currency": currency}, payload={"amount": budget + vat, "currency": currency})
        settled = settle.decide(msg, 1000)
        assert settled["kind"] == "ad_charge_settled", (seed, settled)
        post(settled)
        assert books["ad_escrow"] == budget

        cpm = {"feed": rnd.randint(50, 900_000), "story": rnd.randint(50, 900_000)}
        feed = story = 0
        spent = 0
        for _ in range(rnd.randint(1, 8)):
            feed += rnd.randint(0, 3_000_000)
            story += rnd.randint(0, 3_000_000)
            batch = {**_batch(feed=feed, story=story, budget=budget, cpm=cpm), "currency": currency}
            for _replay in range(rnd.randint(1, 3)):
                state = ads.spend(batch)
                assert state["spent"]["total"] == {"amount": state["spent"]["total"]["amount"], "currency": currency}
                assert state["spent"]["total"]["amount"] == state["spent"]["feed"] + state["spent"]["story"]
                assert spent <= state["spent"]["total"]["amount"] <= budget, (seed, state)
                assert state["state"] == ("budget_used" if state["spent"]["total"]["amount"] >= budget else "active")
                spent = state["spent"]["total"]["amount"]

        charge = {"reference": "adc_a_1", "provider": "stripe", "provider_ref": "pi_1", "budget_minor": budget, "vat_minor": vat, "refunded_minor": 0}
        request = {**_refund_request([charge], feed=feed, story=story), "currency": currency, "cpm_minor": cpm}
        outcomes = asyncio.run(ads.refund(request, None, _stripe([])))
        refunded = 0
        for out in outcomes:
            assert out["kind"] == "ad_refund_issued", (seed, out)
            assert out["ad_amount"]["currency"] == currency
            post(out)
            refunded += out["ad_amount"]["amount"]
        assert refunded + spent == budget, (seed, refunded, spent, budget)
        assert books["ad_escrow"] == spent and books.get("vat_payable", 0) >= 0
        assert sum(books.values()) == 0
        # Asked again after the refund was booked, nothing more comes back.
        again = {**request, "charges": [{**charge, "refunded_minor": refunded}]}
        assert asyncio.run(ads.refund(again, None, _stripe([]))) == [], seed
