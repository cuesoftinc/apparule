"""A Paystack account whose customers bear the fees charges requested_amount +
fees. The charge settles against what the checkout asked for; a charge for less,
or for more than requested plus the fees, never settles."""

import copy

import pytest

import reconcile
from kafka import topics
from payments import settle
from tests.conftest import FakePaystack, example, ok

FEE_BPS = 1000
# Paystack test mode, ad payment: 1,612,500 asked, 1,647,209 charged, 34,709 fee.
ASKED, FEES = 1_612_500, 34_709
CHARGED = ASKED + FEES


def _ad(**payload) -> dict:
    data = {
        "id": 5750000001,
        "status": "success",
        "reference": "adc_44444444444444448444444444444444_1",
        "amount": CHARGED,
        "requested_amount": ASKED,
        "fees": FEES,
        "currency": "NGN",
        "domain": "test",
    }
    data.update(payload)
    data = {k: v for k, v in data.items() if v is not None}
    return {
        "provider_event_id": "11111111-1111-4111-8111-111111111111",
        "provider": "paystack",
        "event": "charge.success",
        "received_at": "2026-12-15T22:00:00Z",
        "payload": data,
        "ad_charge": {
            "campaign_id": "44444444-4444-4444-8444-444444444444",
            "charge_id": "22222222-2222-4222-8222-222222222222",
            "campaign_status": "approved",
            "payment": {"amount": 1_500_000, "currency": "NGN"},
            "vat": {"amount": 112_500, "currency": "NGN"},
            "reference": "adc_44444444444444448444444444444444_1",
        },
    }


def _order(**payload) -> dict:
    msg = copy.deepcopy(example("payments.provider_event")["data"])
    msg["payload"].update({"amount": 4_500_000 + 70_000, "requested_amount": 4_500_000, "fees": 70_000, "domain": "test", **payload})
    return msg


@pytest.mark.parametrize("build,kind", [(_ad, "ad_charge_settled"), (_order, "charge_settled")])
def test_a_fee_inclusive_charge_settles_the_requested_amount(contract, build, kind):
    out = settle.decide(build(), FEE_BPS)
    contract.validate_data(topics.PAYMENTS_OUTCOME, out)
    assert out["kind"] == kind
    assert sum(line["amount"] for line in out["ledger"]) == 0
    # Escrow never holds Paystack's fee.
    assert max(line["amount"] for line in out["ledger"]) <= (ASKED if build is _ad else 4_500_000)


@pytest.mark.parametrize("build", [_ad, _order])
@pytest.mark.parametrize(
    "change,reason",
    [
        ({"amount": 1_000, "requested_amount": 1_000, "fees": 0}, "amount_mismatch"),  # asked for another amount
        ({"amount": 1_500_000}, "amount_mismatch"),  # charged less than requested
        ({"amount": 9_999_999}, "amount_mismatch"),  # more than requested + fees
        ({"fees": None, "amount": 9_999_999}, "amount_mismatch"),  # extra with no fee stated
        ({"fees": -5}, "amount_mismatch"),
        ({"requested_amount": "1612500"}, "amount_mismatch"),  # not a whole number
        ({"currency": "USD"}, "currency_mismatch"),
    ],
)
def test_a_charge_that_does_not_fit_what_was_asked_is_rejected(build, change, reason):
    out = settle.decide(build(**change), FEE_BPS)
    assert out["kind"].endswith("charge_rejected") and out["reason"] == reason


@pytest.mark.parametrize("build,kind", [(_ad, "ad_charge_settled"), (_order, "charge_settled")])
def test_without_requested_amount_the_charge_is_compared_on_amount(build, kind):
    plain = {"requested_amount": None, "fees": None}
    exact = 1_612_500 if build is _ad else 4_500_000
    assert settle.decide(build(**plain, amount=exact), FEE_BPS)["kind"] == kind
    assert settle.decide(build(**plain, amount=exact + 34_709), FEE_BPS)["reason"] == "amount_mismatch"
    assert settle.decide(build(**plain, amount=exact - 1), FEE_BPS)["reason"] == "amount_mismatch"


async def test_reconcile_matches_a_fee_inclusive_charge_to_the_ledger():
    request_id = example("ledger.reconcile_requested")["data"]["movements"][0]["request_id"]
    msg = example("ledger.reconcile_requested")["data"]
    msg["movements"] = [{"request_id": request_id, "kind": "charge", "reference": "77", "amount": {"amount": ASKED, "currency": "NGN"}}]
    txn = {"id": 77, "reference": "apr_x", "amount": CHARGED, "requested_amount": ASKED, "fees": FEES, "currency": "NGN"}
    fake = FakePaystack({("GET", "/transaction"): ok([txn]), ("GET", "/transfer"): ok([]), ("GET", "/refund"): ok([])})
    assert await reconcile.compare(fake.client(), msg) == []
    txn["amount"] = ASKED - 1
    fake = FakePaystack({("GET", "/transaction"): ok([txn]), ("GET", "/transfer"): ok([]), ("GET", "/refund"): ok([])})
    assert [o["reason"] for o in await reconcile.compare(fake.client(), msg)] == ["amount_mismatch"]
