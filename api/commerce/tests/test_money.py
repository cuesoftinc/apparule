import copy
from datetime import UTC, datetime, timedelta

import httpx
import pytest

import payouts
import reconcile
from kafka import topics
from payments import outcome_id, platform_fee, settle
from payments.movements import Movements, payout_reference
from paystack import Paystack
from stripe import Stripe
from tests.conftest import FakePaystack, example, ok

FEE = 1000  # A-1: 10%


def test_fee_is_ten_percent_rounded_to_the_kobo():
    assert platform_fee(4_500_000, FEE) == 450_000
    assert platform_fee(1_005, FEE) == 101  # 100.5 rounds half up
    assert platform_fee(1_004, FEE) == 100


def _event(**changes) -> dict:
    msg = copy.deepcopy(example("payments.provider_event")["data"])
    msg["payload"].update(changes)
    return msg


def test_charge_that_matches_the_quote_settles(contract):
    out = settle.decide(_event(), FEE)
    contract.validate_data(topics.PAYMENTS_OUTCOME, out)
    assert out["kind"] == "charge_settled"
    assert out["fee"]["amount"] == 450_000
    assert sum(line["amount"] for line in out["ledger"]) == 0
    # Deterministic: the same event decides the same outcome id.
    assert settle.decide(_event(), FEE)["outcome_id"] == out["outcome_id"]


def test_late_webhook_after_verification_is_explicitly_acknowledged(contract):
    verified = _event()
    verified["provider_event_id"] = "11111111-1111-4111-8111-111111111111"
    settled = settle.decide(verified, FEE)
    assert settled["kind"] == "charge_settled"

    webhook = _event()
    webhook["provider_event_id"] = "22222222-2222-4222-8222-222222222222"
    webhook["order"]["status"] = "paid"
    webhook["order"]["provider_ref"] = str(webhook["payload"]["id"])
    acknowledged = settle.decide(webhook, FEE)
    contract.validate_data(topics.PAYMENTS_OUTCOME, acknowledged)
    assert acknowledged["kind"] == "charge_duplicate"
    assert acknowledged["provider_ref"] == settled["provider_ref"]
    assert acknowledged["reference"] == settled["reference"]
    assert acknowledged["provider_event_id"] == "22222222-2222-4222-8222-222222222222"


def test_late_webhook_with_a_different_transaction_is_not_silently_accepted():
    webhook = _event()
    webhook["order"]["status"] = "paid"
    webhook["order"]["provider_ref"] = str(webhook["payload"]["id"])
    webhook["payload"]["id"] = 123456789
    rejected = settle.decide(webhook, FEE)
    assert rejected["kind"] == "charge_rejected"
    assert rejected["reason"] == "order_not_payable"


@pytest.mark.parametrize(
    "change,reason",
    [
        ({"reference": "apr_other_checkout"}, "unknown_reference"),
        ({"amount": 4_400_000}, "amount_mismatch"),
        ({"currency": "USD"}, "currency_mismatch"),
    ],
    ids=["checkout-reference", "amount", "currency"],
)
def test_late_charge_mismatch_is_rejected_instead_of_acknowledged(change, reason):
    msg = _event(**change)
    msg["order"]["status"] = "paid"
    msg["order"]["provider_ref"] = str(msg["payload"]["id"])

    result = settle.decide(msg, FEE)

    assert result["kind"] == "charge_rejected"
    assert result["reason"] == reason


@pytest.mark.parametrize(
    "transaction_id",
    [None, 0, -1, "not-an-id", True, 9_223_372_036_854_775_808],
    ids=["missing", "zero", "negative", "invalid", "boolean", "overflow"],
)
def test_successful_charge_without_a_positive_integer_id_is_rejected(transaction_id):
    msg = _event()
    if transaction_id is None:
        del msg["payload"]["id"]
    else:
        msg["payload"]["id"] = transaction_id

    rejected = settle.decide(msg, FEE)
    replayed = settle.decide(copy.deepcopy(msg), FEE)
    assert rejected["kind"] == "charge_rejected"
    assert rejected["reason"] == "invalid_transaction_id"
    assert rejected["outcome_id"] == outcome_id("charge_rejected", msg["provider_event_id"])
    assert replayed["outcome_id"] == rejected["outcome_id"]


def test_malformed_charge_retry_does_not_block_a_valid_webhook():
    malformed = _event()
    malformed["provider_event_id"] = "malformed-provider-event"
    malformed["payload"].pop("id")
    rejected = settle.decide(malformed, FEE)
    assert rejected["kind"] == "charge_rejected"
    assert rejected["reason"] == "invalid_transaction_id"

    retry = _event()
    retry["provider_event_id"] = "valid-retry-provider-event"
    settled = settle.decide(retry, FEE)
    assert settled["kind"] == "charge_settled"
    assert settled["provider_ref"] == str(retry["payload"]["id"])
    assert settled["outcome_id"] == outcome_id("charge_settled", str(retry["payload"]["id"]))


@pytest.mark.parametrize(
    "change,reason",
    [
        ({"amount": 4_400_000}, "amount_mismatch"),
        ({"currency": "USD"}, "currency_mismatch"),
    ],
)
def test_charge_that_disagrees_is_rejected(contract, change, reason):
    out = settle.decide(_event(**change), FEE)
    contract.validate_data(topics.PAYMENTS_OUTCOME, out)
    assert out["kind"] == "charge_rejected" and out["reason"] == reason


@pytest.mark.parametrize(
    "status",
    ["failed", "abandoned", "pending", "ongoing", "processing", "reversed", "unknown", None],
)
def test_non_success_transaction_status_never_settles(status):
    msg = _event(status=status)
    out = settle.decide(msg, FEE)
    assert out["kind"] == "charge_rejected" and out["reason"] == "provider_error"
    assert out["outcome_id"] != ""


def test_non_integer_amount_never_settles():
    out = settle.decide(_event(amount=4_500_000.5), FEE)
    assert out["kind"] == "charge_rejected" and out["reason"] == "amount_mismatch"


def test_reference_mismatch_is_rejected():
    out = settle.decide(_event(reference="apr_someone_elses_order"), FEE)
    assert out["kind"] == "charge_rejected" and out["reason"] == "unknown_reference"


def test_charge_for_an_order_no_longer_quoted_or_unknown(contract):
    msg = _event()
    msg["order"]["status"] = "cancelled"
    assert settle.decide(msg, FEE)["reason"] == "order_not_payable"
    msg["order"] = None
    out = settle.decide(msg, FEE)
    contract.validate_data(topics.PAYMENTS_OUTCOME, out)
    assert out["reason"] == "unknown_reference"


def test_charge_settles_against_the_checkout_amount_not_the_current_quote(contract):
    msg = _event()
    msg["order"]["quote"] = {"amount": 5_000_000, "currency": "NGN"}
    out = settle.decide(msg, FEE)
    contract.validate_data(topics.PAYMENTS_OUTCOME, out)
    assert out["kind"] == "charge_settled" and out["amount"]["amount"] == 4_500_000
    paid_the_new_quote = _event(amount=5_000_000)
    paid_the_new_quote["order"]["quote"] = {"amount": 5_000_000, "currency": "NGN"}
    assert settle.decide(paid_the_new_quote, FEE)["reason"] == "amount_mismatch"
    no_checkout = _event()
    del no_checkout["order"]["payment"]
    assert settle.decide(no_checkout, FEE)["reason"] == "unknown_reference"


def test_informational_events_need_no_decision():
    msg = _event()
    msg["event"] = "transfer.success"
    assert settle.decide(msg, FEE) is None


def _delivered() -> dict:
    return copy.deepcopy(example("orders.transition")["data"])


async def test_delivery_releases_quote_minus_fee(contract):
    fake = FakePaystack({("POST", "/transfer"): ok({"transfer_code": "TRF_1", "status": "pending"})})
    out = await Movements(fake.client(), FEE).on_transition(_delivered())
    contract.validate_data(topics.PAYMENTS_OUTCOME, out)
    assert out["kind"] == "payout_released"
    assert out["amount"]["amount"] == 4_050_000 and out["fee"]["amount"] == 450_000
    assert sum(line["amount"] for line in out["ledger"]) == 0
    method, path, body = fake.calls[0]
    assert body["amount"] == 4_050_000 and body["reference"] == payout_reference(_delivered()["request_id"])


@pytest.mark.parametrize("status", ["pending", "received", "otp", "queued", None])
async def test_a_transfer_that_is_not_final_is_not_booked_as_paid(contract, status):
    transfer = {"transfer_code": "TRF_1"} | ({"status": status} if status else {})
    fake = FakePaystack({("POST", "/transfer"): ok(transfer)})
    out = await Movements(fake.client(), FEE).on_transition(_delivered())
    contract.validate_data(topics.PAYMENTS_OUTCOME, out)
    # The ledger moves once, when Paystack accepts the transfer; what is not final is the transfer.
    assert out["kind"] == "payout_released" and out["transfer_status"] == (status or "pending")
    assert sum(line["amount"] for line in out["ledger"]) == 0


async def test_a_transfer_that_succeeded_is_final(contract):
    fake = FakePaystack({("POST", "/transfer"): ok({"transfer_code": "TRF_1", "status": "success"})})
    out = await Movements(fake.client(), FEE).on_transition(_delivered())
    contract.validate_data(topics.PAYMENTS_OUTCOME, out)
    assert out["transfer_status"] == "success" and "reason" not in out


async def test_a_resent_payout_goes_out_under_a_new_reference(contract):
    msg = _delivered() | {"payout_attempt": 2}
    contract.validate_data(topics.ORDERS_TRANSITION, msg)
    fake = FakePaystack({("POST", "/transfer"): ok({"transfer_code": "TRF_2", "status": "pending"})})
    out = await Movements(fake.client(), FEE).on_transition(msg)
    contract.validate_data(topics.PAYMENTS_OUTCOME, out)
    first = payout_reference(msg["request_id"])
    assert out["reference"] == fake.calls[0][2]["reference"] == f"{first}_2" and first != out["reference"]
    # Webhooks for either attempt name the order.
    for ref in (first, f"{first}_2"):
        assert settle.decide(_transfer_event("transfer.failed", reference=ref, status="failed"), FEE)["request_id"] == msg["request_id"]
    assert settle.decide(_transfer_event("transfer.success", reference=f"{first}_x"), FEE) is None


async def test_a_transfer_waiting_for_an_otp_raises_the_alarm_at_once(contract, caplog):
    fake = FakePaystack({("POST", "/transfer"): ok({"transfer_code": "TRF_1", "status": "otp"})})
    with caplog.at_level("ERROR"):
        out = await Movements(fake.client(), FEE).on_transition(_delivered())
    contract.validate_data(topics.PAYMENTS_OUTCOME, out)
    assert out["reason"] == "transfer_otp_required"
    assert any(r.message == "money needs attention" and r.reason == "transfer_otp_required" for r in caplog.records)


async def test_a_duplicate_reference_takes_the_status_paystack_gives_for_it(contract):
    ref = payout_reference(_delivered()["request_id"])
    routes = {("POST", "/transfer"): (400, {"status": False, "message": "Duplicate Transfer Reference"})}
    done = await Movements(FakePaystack(routes | {("GET", f"/transfer/verify/{ref}"): ok({"transfer_code": "TRF_9", "status": "success"})}).client(), FEE).on_transition(
        _delivered()
    )
    assert done["transfer_status"] == "success" and done["provider_ref"] == "TRF_9"
    unknown = await Movements(FakePaystack(routes).client(), FEE).on_transition(_delivered())
    contract.validate_data(topics.PAYMENTS_OUTCOME, unknown)
    assert unknown["transfer_status"] == "pending" and unknown["provider_ref"] == ref


def _transfer_event(event: str, **changes) -> dict:
    ref = payout_reference(_delivered()["request_id"])
    msg = _event()
    msg["event"], msg["order"] = event, None
    msg["payload"] = {"id": 1, "reference": ref, "transfer_code": "TRF_1", "status": "success"} | changes
    return msg


def test_transfer_success_confirms_the_payout(contract):
    out = settle.decide(_transfer_event("transfer.success"), FEE)
    contract.validate_data(topics.PAYMENTS_OUTCOME, out)
    assert out["kind"] == "payout_confirmed" and out["request_id"] == _delivered()["request_id"] and "ledger" not in out
    assert out["provider_ref"] == "TRF_1"
    assert settle.decide(_transfer_event("transfer.success"), FEE)["outcome_id"] == out["outcome_id"]
    # Not ours, or not reported as success: no decision.
    assert settle.decide(_transfer_event("transfer.success", reference="other_1"), FEE) is None
    assert settle.decide(_transfer_event("transfer.success", status="pending"), FEE) is None


@pytest.mark.parametrize("event", ["transfer.failed", "transfer.reversed"])
def test_a_failed_or_reversed_transfer_still_fails_the_payout(contract, event):
    out = settle.decide(_transfer_event(event, status="failed"), FEE)
    contract.validate_data(topics.PAYMENTS_OUTCOME, out)
    assert out["kind"] == "payout_failed" and out["request_id"] == _delivered()["request_id"]


async def _reconcile(status: str, at: str, contract):
    msg = example("ledger.reconcile_requested")["data"]
    msg["movements"] = [
        {"request_id": msg["movements"][0]["request_id"], "kind": "payout", "reference": "po_x", "provider_ref": "TRF_1", "at": at, "amount": {"amount": 1000, "currency": "NGN"}}
    ]
    msg["window"] = {"from": "2020-01-01T00:00:00Z", "to": "2099-01-01T00:00:00Z"}
    msg["lookup"] = msg["window"]
    fake = FakePaystack(
        {
            ("GET", "/transaction"): ok([]),
            ("GET", "/transfer"): ok([{"transfer_code": "TRF_1", "reference": "po_x", "amount": 1000, "currency": "NGN", "status": status}]),
            ("GET", "/refund"): ok([]),
        }
    )
    out = await reconcile.compare(fake.client(), msg)
    for o in out:
        contract.validate_data(topics.PAYMENTS_OUTCOME, o)
    return [o["reason"] for o in out]


async def test_reconcile_flags_a_transfer_that_never_finalised(contract):
    old = "2026-01-01T00:00:00+00:00"
    assert await _reconcile("success", old, contract) == []
    assert await _reconcile("otp", datetime.now(UTC).isoformat(), contract) == ["transfer_otp_required"]
    assert await _reconcile("pending", old, contract) == ["transfer_not_final"]
    assert await _reconcile("pending", datetime.now(UTC).isoformat(), contract) == []
    # Live payouts land the next working day: a transfer a weekend old is still normal, one past 72 hours is not.
    assert await _reconcile("pending", (datetime.now(UTC) - timedelta(hours=71)).isoformat(), contract) == []
    assert await _reconcile("received", (datetime.now(UTC) - timedelta(hours=73)).isoformat(), contract) == ["transfer_not_final"]
    assert await _reconcile("otp", (datetime.now(UTC) - timedelta(minutes=1)).isoformat(), contract) == ["transfer_otp_required"]
    assert await _reconcile("reversed", old, contract) == ["transfer_failed"]
    # Seen on staging: a transfer held for an OTP that no one entered reads `abandoned` later. It is final: it never pays.
    for status in ("abandoned", "failed", "rejected", "blocked"):
        assert await _reconcile(status, datetime.now(UTC).isoformat(), contract) == ["transfer_failed"]


async def test_a_payout_to_an_account_paystack_rejects_names_the_account(contract):
    for message in ("Recipient specified is invalid", "Could not find the transfer recipient"):
        fake = FakePaystack({("POST", "/transfer"): (400, {"status": False, "message": message})})
        out = await Movements(fake.client(), FEE).on_transition(_delivered())
        contract.validate_data(topics.PAYMENTS_OUTCOME, out)
        assert out["kind"] == "payout_failed" and out["reason"] == "account_invalid"
    other = FakePaystack({("POST", "/transfer"): (400, {"status": False, "message": "Your balance is not enough to fulfil this request"})})
    out = await Movements(other.client(), FEE).on_transition(_delivered())
    assert out["kind"] == "payout_failed" and out["reason"] == "provider_refused"


def _usd(msg: dict) -> dict:
    for part in ("quote", "shipping", "insurance"):
        if part in msg:
            msg[part]["currency"] = "USD"
    msg["payment"]["amount"]["currency"] = "USD"
    return msg


async def test_a_dollar_order_is_never_paid_out_through_a_naira_recipient(contract):
    fake = FakePaystack({("POST", "/transfer"): ok({"transfer_code": "TRF_1", "status": "pending"})})
    out = await Movements(fake.client(), FEE).on_transition(_usd(_delivered()))
    contract.validate_data(topics.PAYMENTS_OUTCOME, out)
    assert out["kind"] == "payout_failed" and out["reason"] == "currency_mismatch" and fake.calls == []


async def test_a_dollar_order_settles_and_its_refund_keeps_the_currency(contract):
    msg = _event()
    for part in ("quote", "payment", "shipping", "insurance"):
        if part in msg["order"]:
            msg["order"][part]["currency"] = "USD"
    msg["payload"]["currency"] = "USD"
    out = settle.decide(msg, FEE)
    contract.validate_data(topics.PAYMENTS_OUTCOME, out)
    assert out["kind"] == "charge_settled" and out["amount"]["currency"] == "USD"
    fake = FakePaystack({("POST", "/refund"): ok({"id": 991})})
    refund = await Movements(fake.client(), FEE).on_transition(_usd(_delivered()) | {"to": "refunded", "from": "paid"})
    contract.validate_data(topics.PAYMENTS_OUTCOME, refund)
    assert refund["kind"] == "refund_issued" and refund["amount"]["currency"] == "USD"


async def test_a_repeated_payout_is_not_paid_twice(contract):
    fake = FakePaystack({("POST", "/transfer"): (400, {"status": False, "message": "Duplicate Transfer Reference"})})
    out = await Movements(fake.client(), FEE).on_transition(_delivered())
    assert out["kind"] == "payout_released"


async def test_a_redelivered_payout_reports_the_transfer_already_made_and_sends_none(contract):
    # Staging, 22 Dec: a redelivered settlement re-posted the transfer, Paystack refused it with a message the old
    # check did not read as a duplicate, and commerce reported payout_failed for a payout that had gone out.
    ref = payout_reference(_delivered()["request_id"])
    first = await Movements(FakePaystack({("POST", "/transfer"): ok({"transfer_code": "TRF_1", "status": "success"})}).client(), FEE).on_transition(_delivered())
    again = FakePaystack(
        {
            ("GET", f"/transfer/verify/{ref}"): ok({"transfer_code": "TRF_1", "status": "success", "reference": ref}),
            ("POST", "/transfer"): (400, {"status": False, "message": "Transfer reference already used"}),
        }
    )
    out = await Movements(again.client(), FEE).on_transition(_delivered())
    contract.validate_data(topics.PAYMENTS_OUTCOME, out)
    assert [c for c in again.calls if c[0] == "POST"] == [] and again.transfer_lookups == [ref]
    assert out["kind"] == "payout_released" and out["outcome_id"] == first["outcome_id"]
    assert out["provider_ref"] == "TRF_1" and out["transfer_status"] == "success"


async def test_a_payout_sends_nothing_when_paystack_cannot_say_what_it_made(contract):
    ref = payout_reference(_delivered()["request_id"])
    fake = FakePaystack({("GET", f"/transfer/verify/{ref}"): (503, {}), ("POST", "/transfer"): ok({"transfer_code": "TRF_1", "status": "success"})})
    out = await Movements(fake.client(), FEE).on_transition(_delivered())
    contract.validate_data(topics.PAYMENTS_OUTCOME, out)
    assert out["kind"] == "payout_failed" and out["reason"] == "provider_error"
    assert [c for c in fake.calls if c[0] == "POST"] == []


class _LostAnswer:
    """Paystack takes the POST /transfer but its answer never arrives. Its lookup shows the transfer after `lag`
    lookups have answered 404 (Paystack's verify can trail a new transfer); a second POST is refused for the reused
    reference."""

    def __init__(self, ref: str, lag: int = 1):
        self.ref, self.lag, self.made, self.posts, self.lookups = ref, lag, False, 0, 0

    def handler(self, request: httpx.Request) -> httpx.Response:
        if request.method == "GET" and request.url.path == f"/transfer/verify/{self.ref}":
            self.lookups += 1
            if self.made and self.lookups > self.lag:
                return httpx.Response(200, json={"status": True, "data": {"transfer_code": "TRF_7", "status": "success", "reference": self.ref}})
            return httpx.Response(404, json={"status": False, "message": "Transfer not found"})
        if request.method == "POST" and request.url.path == "/transfer":
            self.posts += 1
            if not self.made:
                self.made = True
                raise httpx.ReadTimeout("answer lost", request=request)
            # Paystack's own words for a reused reference (test key, 22 Dec).
            return httpx.Response(
                400,
                json={"status": False, "message": "Please provide a unique reference. Reference already exists on a transfer", "code": "duplicate_transfer_reference"},
            )
        return httpx.Response(404, json={"status": False, "message": "no route"})


def _lost_client(lost: _LostAnswer) -> Paystack:
    return Paystack("sk_test", client=httpx.AsyncClient(transport=httpx.MockTransport(lost.handler)), backoff=0)


async def test_a_payout_whose_answer_was_lost_is_reported_as_made(contract):
    lost = _LostAnswer(payout_reference(_delivered()["request_id"]))
    out = await Movements(_lost_client(lost), FEE).on_transition(_delivered())
    contract.validate_data(topics.PAYMENTS_OUTCOME, out)
    assert lost.posts == 1 and out["kind"] == "payout_released" and out["provider_ref"] == "TRF_7"


async def test_a_lost_answer_paystack_cannot_show_yet_is_never_a_refusal(contract):
    # Review, 22 Dec: when the lookup trails the transfer, a lost answer must not end as provider_refused, which
    # common reads as final (a staff resend would then pay twice under a new reference).
    lost = _LostAnswer(payout_reference(_delivered()["request_id"]), lag=5)
    out = await Movements(_lost_client(lost), FEE).on_transition(_delivered())
    assert lost.posts == 1 and out["kind"] == "payout_failed" and out["reason"] == "provider_error"
    # The sweep's retry, while the lookup still trails: Paystack refuses the reused reference, which means it went out.
    again = await Movements(_lost_client(lost), FEE).on_transition(_delivered())
    contract.validate_data(topics.PAYMENTS_OUTCOME, again)
    assert lost.posts == 2 and again["kind"] == "payout_released" and again["transfer_status"] == "pending"


async def test_a_lookup_that_names_no_transfer_sends_nothing(contract):
    ref = payout_reference(_delivered()["request_id"])
    fake = FakePaystack({("GET", f"/transfer/verify/{ref}"): ok(None), ("POST", "/transfer"): ok({"transfer_code": "TRF_1", "status": "success"})})
    out = await Movements(fake.client(), FEE).on_transition(_delivered())
    assert out["kind"] == "payout_failed" and out["reason"] == "provider_error"
    assert [c for c in fake.calls if c[0] == "POST"] == []


async def test_a_refusal_about_the_reference_that_paystack_cannot_show_is_never_final(contract):
    fake = FakePaystack({("POST", "/transfer"): (400, {"status": False, "message": "Invalid transfer reference"})})
    out = await Movements(fake.client(), FEE).on_transition(_delivered())
    assert out["kind"] == "payout_failed" and out["reason"] == "provider_error"


async def test_payout_without_a_recipient_or_with_paystack_down_fails_for_a_human(contract):
    msg = _delivered()
    del msg["payout_recipient"]
    out = await Movements(FakePaystack({}).client(), FEE).on_transition(msg)
    contract.validate_data(topics.PAYMENTS_OUTCOME, out)
    assert out == {**out, "kind": "payout_failed", "reason": "no_recipient"}
    down = FakePaystack({("POST", "/transfer"): (503, {})})
    out = await Movements(down.client(), FEE).on_transition(_delivered())
    # One POST: with no answer the transfer may have been made, so it is looked up, never posted again.
    assert out["kind"] == "payout_failed" and out["reason"] == "provider_error" and len(down.calls) == 1


async def test_refund_returns_the_whole_charge(contract):
    msg = _delivered() | {"to": "refunded", "from": "paid"}
    fake = FakePaystack({("POST", "/refund"): ok({"id": 991})})
    out = await Movements(fake.client(), FEE).on_transition(msg)
    contract.validate_data(topics.PAYMENTS_OUTCOME, out)
    assert out["kind"] == "refund_issued" and out["amount"]["amount"] == 4_500_000
    assert fake.calls[0][2] == {"transaction": "4099260516", "amount": 4_500_000, "merchant_note": f"apparule:refund-{msg['transition_id']}"}


def _stripe_event(**changes) -> dict:
    """A paid Stripe Checkout Session for the example order, as common hands it over."""
    msg = _event()
    reference = msg["payload"]["reference"]
    msg["provider"] = "stripe"
    msg["payload"] = {"id": "cs_test_1", "status": "success", "reference": reference, "amount": 4_500_000, "currency": "NGN", "domain": "test", "provider_ref": "pi_test_1"}
    msg["payload"].update(changes)
    return msg


def test_a_paid_stripe_session_settles_the_order(contract):
    out = settle.decide(_stripe_event(), FEE)
    contract.validate_data(topics.PAYMENTS_OUTCOME, out)
    assert out["kind"] == "charge_settled" and out["provider_ref"] == "pi_test_1"
    assert out["amount"]["amount"] == 4_500_000 and out["fee"]["amount"] == 450_000
    assert sum(line["amount"] for line in out["ledger"]) == 0
    # The webhook and the verify call decide the same outcome id.
    assert settle.decide(_stripe_event(), FEE)["outcome_id"] == out["outcome_id"]


def test_a_stripe_session_with_the_wrong_amount_or_no_intent_is_rejected():
    assert settle.decide(_stripe_event(amount=4_400_000), FEE)["reason"] == "amount_mismatch"
    assert settle.decide(_stripe_event(currency="USD"), FEE)["reason"] == "currency_mismatch"
    assert settle.decide(_stripe_event(provider_ref=""), FEE)["reason"] == "invalid_transaction_id"


def _stripe_client(calls, status=200):
    def handler(request: httpx.Request) -> httpx.Response:
        if request.method == "GET":
            return httpx.Response(200, json={"data": [], "has_more": False})  # no earlier refund or transfer
        calls.append((request.url.path, dict(httpx.QueryParams(request.content.decode())), request.headers.get("Idempotency-Key")))
        return httpx.Response(status, json={"id": "re_1", "status": "succeeded"} if status < 400 else {"error": {"message": "no"}})

    return Stripe("sk_test", client=httpx.AsyncClient(transport=httpx.MockTransport(handler)), retries=1, backoff=0)


async def test_a_stripe_paid_order_is_refunded_through_stripe(contract):
    msg = _delivered() | {"to": "refunded", "from": "paid"}
    msg["payment"] = msg["payment"] | {"provider": "stripe", "provider_transaction_id": "pi_test_1"}
    calls: list = []
    out = await Movements(None, FEE, _stripe_client(calls)).on_transition(msg)
    contract.validate_data(topics.PAYMENTS_OUTCOME, out)
    assert out["kind"] == "refund_issued" and out["provider_ref"] == "re_1" and out["amount"]["amount"] == 4_500_000
    key = f"refund-{msg['transition_id']}"
    assert calls == [("/v1/refunds", {"payment_intent": "pi_test_1", "amount": "4500000", "metadata[apparule_key]": key}, key)]
    refused = await Movements(None, FEE, _stripe_client([], 400)).on_transition(msg)
    assert refused["kind"] == "refund_failed" and refused["reason"] == "provider_refused"


def _stripe_delivered() -> dict:
    msg = _delivered()
    msg["payout_recipient"] = {"provider": "stripe", "account_id": "acct_test1"}
    msg["payment"] = msg["payment"] | {"provider": "stripe", "provider_transaction_id": "pi_test_1"}
    return msg


def _transfer_client(calls: list, status: int = 200) -> Stripe:
    def handler(request: httpx.Request) -> httpx.Response:
        if request.method == "GET":
            return httpx.Response(200, json={"data": [], "has_more": False})  # no earlier refund or transfer
        calls.append((request.url.path, dict(httpx.QueryParams(request.content.decode())), request.headers.get("Idempotency-Key")))
        return httpx.Response(status, json={"id": "tr_test_1"} if status < 400 else {"error": {"message": "no"}})

    return Stripe("sk_test", client=httpx.AsyncClient(transport=httpx.MockTransport(handler)), retries=1, backoff=0)


async def test_delivery_pays_a_connect_account_by_stripe_transfer(contract):
    msg = _stripe_delivered()
    contract.validate_data(topics.ORDERS_TRANSITION, msg)
    calls: list = []
    paystack = FakePaystack({})
    out = await Movements(paystack.client(), FEE, _transfer_client(calls)).on_transition(msg)
    contract.validate_data(topics.PAYMENTS_OUTCOME, out)
    ref = payout_reference(msg["request_id"])
    assert out["kind"] == "payout_released" and out["provider_ref"] == "tr_test_1" and out["reference"] == ref
    # A Stripe transfer is final when created: no transfer_status, so common books it paid.
    assert "transfer_status" not in out
    assert out["amount"]["amount"] == 4_050_000 and out["fee"]["amount"] == 450_000 and sum(line["amount"] for line in out["ledger"]) == 0
    assert calls == [("/v1/transfers", {"amount": "4050000", "currency": "ngn", "destination": "acct_test1", "transfer_group": ref, "metadata[reference]": ref}, f"transfer-{ref}")]
    assert paystack.calls == []


def _in(currency: str, msg: dict) -> dict:
    for part in ("quote", "shipping", "insurance"):
        if part in msg:
            msg[part]["currency"] = currency
    msg["payment"]["amount"]["currency"] = currency
    return msg


async def test_a_naira_charge_is_paid_out_as_a_naira_transfer(contract):
    """The rule behind charging in the designer's payout currency: a designer
    paid through Paystack is charged in naira, and the payout, its fee and every
    ledger line are in that same naira."""
    fake = FakePaystack({("POST", "/transfer"): ok({"transfer_code": "TRF_1", "status": "pending"})})
    msg = _delivered()
    assert msg["payment"]["amount"]["currency"] == "NGN" and msg["payout_recipient"].get("recipient_code")
    out = await Movements(fake.client(), FEE).on_transition(msg)
    contract.validate_data(topics.PAYMENTS_OUTCOME, out)
    assert out["kind"] == "payout_released"
    assert out["amount"]["currency"] == out["fee"]["currency"] == msg["payment"]["amount"]["currency"] == "NGN"
    assert len(fake.calls) == 1 and fake.calls[0][1] == "/transfer"


async def test_a_charge_in_a_stripe_designers_currency_is_paid_out_in_that_currency(contract):
    for currency in ("USD", "EUR", "GBP", "CAD", "CHF"):
        calls: list = []
        msg = _in(currency, _stripe_delivered())
        out = await Movements(FakePaystack({}).client(), FEE, _transfer_client(calls)).on_transition(msg)
        contract.validate_data(topics.PAYMENTS_OUTCOME, out)
        assert out["kind"] == "payout_released" and out["amount"]["currency"] == currency
        assert calls[0][1]["currency"] == currency.lower()


async def test_the_currency_mismatch_hold_is_only_a_guard_for_every_non_naira_currency(contract):
    """Unreachable in normal flows (a Paystack designer's order is in naira); if it is ever reached,
    no money moves and a person is told."""
    for currency in ("USD", "EUR", "GBP", "GHS", "KES", "ZAR", "XOF"):
        fake = FakePaystack({("POST", "/transfer"): ok({"transfer_code": "TRF_1"})})
        out = await Movements(fake.client(), FEE).on_transition(_in(currency, _delivered()))
        contract.validate_data(topics.PAYMENTS_OUTCOME, out)
        assert out["kind"] == "payout_failed" and out["reason"] == "currency_mismatch" and fake.calls == []


async def test_a_stripe_payout_is_refused_or_waits_for_a_human(contract):
    msg = _stripe_delivered()
    refused = await Movements(None, FEE, _transfer_client([], 400)).on_transition(msg)
    contract.validate_data(topics.PAYMENTS_OUTCOME, refused)
    assert refused["kind"] == "payout_failed" and refused["reason"] == "provider_refused"
    down = await Movements(None, FEE, _transfer_client([], 503)).on_transition(msg)
    assert down["kind"] == "payout_failed" and down["reason"] == "provider_error"
    assert await Movements(FakePaystack({}).client(), FEE).on_transition(msg) is None


class _KeyedStripe:
    """Stripe as it treats idempotency keys: every answer to a key is stored and repeated, marked as a replay. `answers`
    are the results of the requests that really run, in turn: a status with an error code, or "lost" for a transfer that
    is made but whose answer never arrives."""

    def __init__(self, answers: list):
        self.answers, self.stored, self.made, self.ran = answers, {}, [], []

    def client(self) -> Stripe:
        return Stripe("sk_test", client=httpx.AsyncClient(transport=httpx.MockTransport(self.handler)), retries=1, backoff=0)

    def handler(self, request: httpx.Request) -> httpx.Response:
        if request.method == "GET":
            return httpx.Response(200, json={"data": [], "has_more": False})  # the lookup finds nothing, even a transfer just made
        key = request.headers["Idempotency-Key"]
        if key in self.stored:
            status, body = self.stored[key]
            return httpx.Response(status, json=body, headers={"Idempotent-Replayed": "true"})
        answer = self.answers.pop(0)
        self.ran.append(key)
        if answer == 409:
            return httpx.Response(409, json={"error": {"code": "idempotency_key_in_use"}})
        if answer in ("lost", "ok"):
            self.made.append(key)
            self.stored[key] = (200, {"id": f"tr_{len(self.made)}", "status": "succeeded"})
        else:
            status, code = answer
            self.stored[key] = (status, {"error": {"code": code, "message": "acct_secret has 10.52"}})
        if answer == "lost":
            raise httpx.ReadTimeout("no answer")
        status, body = self.stored[key]
        return httpx.Response(status, json=body)


async def test_a_payout_refused_for_want_of_balance_is_paid_by_a_later_retry(contract, caplog):
    stripe = _KeyedStripe([(400, "balance_insufficient"), (400, "balance_insufficient"), "ok"])
    movements = Movements(None, FEE, stripe.client())
    for _ in range(2):
        out = await movements.on_transition(_stripe_delivered())
        contract.validate_data(topics.PAYMENTS_OUTCOME, out)
        assert out["kind"] == "payout_failed" and out["reason"] == "balance_insufficient"
    assert (await movements.on_transition(_stripe_delivered()))["kind"] == "payout_released"
    # Each refusal used one new key, and a later redelivery finds the payment instead of making another.
    assert (await movements.on_transition(_stripe_delivered()))["provider_ref"] == "tr_1"
    assert len(stripe.ran) == len(set(stripe.ran)) == 3 and len(stripe.made) == 1
    refusals = [r for r in caplog.records if r.message == "stripe refused"]
    assert refusals[0].code == "balance_insufficient" and "acct_secret" not in str([vars(r) for r in refusals])


async def test_a_payout_with_no_clear_answer_keeps_its_key_and_is_paid_once():
    """Also after an earlier refusal: the key whose answer was lost is the one asked again."""
    stripe = _KeyedStripe([(400, "balance_insufficient"), "lost"])
    movements = Movements(None, FEE, stripe.client())
    reasons = [(await movements.on_transition(_stripe_delivered())).get("reason") for _ in range(3)]
    assert reasons == ["balance_insufficient", "provider_error", None] and len(stripe.made) == 1
    # Stripe's own 5xx is stored under the key too, and may have moved money: never a new key.
    down = _KeyedStripe([(500, "")])
    movements = Movements(None, FEE, down.client())
    assert [(await movements.on_transition(_stripe_delivered()))["reason"] for _ in range(2)] == ["provider_error"] * 2 and len(down.ran) == 1
    # Another request holds the key and may still pay: not a refusal, which staff could resend.
    busy = Movements(None, FEE, _KeyedStripe([409]).client())
    assert (await busy.on_transition(_stripe_delivered()))["reason"] == "provider_error"


async def test_a_payout_whose_key_was_used_with_other_details_is_not_read_as_refused():
    """Staff may resend a refused payout; this one may already have gone out to the designer's earlier account."""

    def handler(request: httpx.Request) -> httpx.Response:
        if request.method == "GET":
            return httpx.Response(200, json={"data": [], "has_more": False})
        return httpx.Response(400, json={"error": {"type": "idempotency_error", "message": "no"}})

    stripe = Stripe("sk_test", client=httpx.AsyncClient(transport=httpx.MockTransport(handler)), retries=1, backoff=0)
    assert (await Movements(None, FEE, stripe).on_transition(_stripe_delivered()))["reason"] == "provider_error"


async def test_a_dead_stripe_key_is_named_in_the_log(caplog):
    """The lookup comes first, so it is where a dead key shows; the alert reads these words and the status."""

    def handler(request: httpx.Request) -> httpx.Response:
        return httpx.Response(401, json={"error": {"code": "api_key_expired", "message": "Expired API Key provided: rk_live_x"}})

    stripe = Stripe("sk_test", client=httpx.AsyncClient(transport=httpx.MockTransport(handler)), retries=1, backoff=0)
    assert (await Movements(None, FEE, stripe).on_transition(_stripe_delivered()))["reason"] == "provider_error"
    [line] = [r for r in caplog.records if r.message == "stripe refused"]
    assert (line.step, line.status, line.code) == ("transfer lookup", 401, "api_key_expired") and "rk_live" not in str(vars(line))


async def test_a_refused_stripe_refund_goes_through_when_asked_again():
    stripe = _KeyedStripe([(400, "charge_disputed"), "ok"])
    msg = _delivered() | {"to": "refunded", "from": "paid"}
    msg["payment"] = msg["payment"] | {"provider": "stripe", "provider_transaction_id": "pi_test_1"}
    movements = Movements(None, FEE, stripe.client())
    assert (await movements.on_transition(msg))["reason"] == "provider_refused"
    assert (await movements.on_transition(msg))["kind"] == "refund_issued" and len(stripe.made) == 1


def test_a_reversed_stripe_transfer_fails_the_payout(contract):
    ref = payout_reference(_delivered()["request_id"])
    msg = {
        "provider_event_id": "11111111-1111-4111-8111-111111111111",
        "provider": "stripe",
        "event": "transfer.reversed",
        "received_at": "2026-12-09T10:00:00Z",
        "order": None,
        "payload": {"id": "tr_test_1", "reference": ref, "transfer_code": "tr_test_1", "amount": 4_050_000, "currency": "NGN", "status": "reversed"},
    }
    out = settle.decide(msg, FEE)
    contract.validate_data(topics.PAYMENTS_OUTCOME, out)
    assert out["kind"] == "payout_failed" and out["request_id"] == _delivered()["request_id"] and out["provider_ref"] == "tr_test_1"
    msg["event"] = "transfer.created"
    assert settle.decide(msg, FEE) is None


async def test_a_payout_waits_while_there_is_no_paystack_key():
    assert await Movements(None, FEE, _stripe_client([])).on_transition(_delivered()) is None


async def test_other_transitions_move_no_money():
    msg = _delivered() | {"to": "shipped", "from": "in_progress"}
    assert await Movements(FakePaystack({}).client(), FEE).on_transition(msg) is None


@pytest.mark.parametrize(
    "resolved,holder,ok_",
    [
        ("OKAFOR ADAEZE CHIOMA", "Adaeze Okafor", True),
        ("ADAEZE OKAFOR", "Adaeze", True),
        ("JOHN DOE", "Adaeze Okafor", False),
        ("ADAEZE NWOSU", "Adaeze Okafor", False),
    ],
)
def test_names_match(resolved, holder, ok_):
    assert payouts.names_match(resolved, holder) is ok_


async def test_recipient_is_verified(contract):
    msg = example("payouts.recipient_requested")["data"]
    fake = FakePaystack({("GET", "/bank/resolve"): ok({"account_name": "OKAFOR ADAEZE"}), ("POST", "/transferrecipient"): ok({"recipient_code": "RCP_x"})})
    out = await payouts.verify(fake.client(), msg)
    contract.validate_data(topics.PAYMENTS_OUTCOME, out)
    assert out["kind"] == "recipient_verified"
    assert out["recipient"] == {"recipient_code": "RCP_x", "account_name": "OKAFOR ADAEZE", "bank_name": "GTBank", "last4": "6789"}


async def test_recipient_fails_on_a_name_mismatch_or_bad_account(contract):
    msg = example("payouts.recipient_requested")["data"]
    mismatch = FakePaystack({("GET", "/bank/resolve"): ok({"account_name": "JOHN DOE"})})
    out = await payouts.verify(mismatch.client(), msg)
    contract.validate_data(topics.PAYMENTS_OUTCOME, out)
    assert out["reason"] == "name_mismatch" and len(mismatch.calls) == 1
    invalid = FakePaystack({("GET", "/bank/resolve"): (422, {"status": False, "message": "Could not resolve account name"})})
    assert (await payouts.verify(invalid.client(), msg))["reason"] == "account_invalid"


async def test_the_test_bank_makes_its_recipient_on_the_documented_test_account_and_only_under_a_test_key(contract):
    msg = {**example("payouts.recipient_requested")["data"], "bank_code": "001", "account_number": "0000000000", "account_holder": "Test"}
    routes = {("GET", "/bank/resolve"): ok({"account_name": "TEST ACCOUNT 0000000000"}), ("POST", "/transferrecipient"): ok({"recipient_code": "RCP_t"})}
    fake = FakePaystack(routes)
    paystack = Paystack("sk_test_x", client=httpx.AsyncClient(transport=httpx.MockTransport(fake.handler)), backoff=0)
    out = await payouts.verify(paystack, msg)
    assert out["kind"] == "recipient_verified"
    assert fake.calls[0][2] == {} and fake.calls[1][2]["bank_code"] == "057" and fake.calls[1][2]["account_number"] == "1000000001"
    live = FakePaystack(routes)
    refused = await payouts.verify(Paystack("sk_live_x", client=httpx.AsyncClient(transport=httpx.MockTransport(live.handler)), backoff=0), msg)
    assert refused["reason"] == "account_invalid" and live.calls == []


async def test_reconcile_flags_every_disagreement(contract):
    msg = example("ledger.reconcile_requested")["data"]
    msg["movements"] = [
        {"request_id": msg["movements"][0]["request_id"], "kind": "charge", "reference": "4099260516", "amount": {"amount": 4_500_000, "currency": "NGN"}},
        {"request_id": msg["movements"][0]["request_id"], "kind": "payout", "reference": "TRF_gone", "amount": {"amount": 4_050_000, "currency": "NGN"}},
    ]
    fake = FakePaystack(
        {
            ("GET", "/transaction"): ok(
                [{"id": 4099260516, "reference": "apr_x", "amount": 4_400_000, "currency": "NGN"}, {"id": 5550001, "reference": "apr_y", "amount": 1000, "currency": "NGN"}]
            ),
            ("GET", "/transfer"): ok([]),
            ("GET", "/refund"): ok([]),
        }
    )
    out = await reconcile.compare(fake.client(), msg)
    for o in out:
        contract.validate_data(topics.PAYMENTS_OUTCOME, o)
    assert sorted(o["reason"] for o in out) == ["amount_mismatch", "missing_in_ledger", "missing_in_provider"]


async def test_reconcile_matches_items_that_cross_the_window_edge(contract):
    request_id = example("ledger.reconcile_requested")["data"]["movements"][0]["request_id"]

    def movement(ref: str, at: str) -> dict:
        return {"request_id": request_id, "kind": "charge", "reference": ref, "amount": {"amount": 1000, "currency": "NGN"}, "at": at}

    msg = {
        "window": {"from": "2026-10-19T09:00:00Z", "to": "2026-10-19T10:00:00Z"},
        "lookup": {"from": "2026-10-19T08:45:00Z", "to": "2026-10-19T10:15:00Z"},
        "movements": [
            movement("111", "2026-10-19T10:05:00Z"),  # paid at 09:59, recorded after the hour
            movement("222", "2026-10-19T09:01:00Z"),  # paid at 08:58, recorded inside the hour
            movement("333", "2026-10-19T09:30:00Z"),  # Paystack never had it
        ],
    }
    fake = FakePaystack(
        {
            ("GET", "/transaction"): ok(
                [
                    {"id": 111, "reference": "apr_a_1", "amount": 1000, "currency": "NGN", "createdAt": "2026-10-19T09:59:30.000Z"},
                    {"id": 222, "reference": "apr_b_1", "amount": 1000, "currency": "NGN", "createdAt": "2026-10-19T08:58:00.000Z"},
                    # After the window: the next run reports it if the ledger still lacks it.
                    {"id": 444, "reference": "apr_c_1", "amount": 1000, "currency": "NGN", "createdAt": "2026-10-19T10:10:00.000Z"},
                ]
            ),
            ("GET", "/transfer"): ok([]),
            ("GET", "/refund"): ok([]),
        }
    )
    out = await reconcile.compare(fake.client(), msg)
    for o in out:
        contract.validate_data(topics.PAYMENTS_OUTCOME, o)
    assert [(o["reference"], o["reason"]) for o in out] == [("333", "missing_in_provider")]


async def test_reconcile_ignores_shared_paystack_charges_outside_apparule_namespace():
    msg = {
        "window": {"from": "2026-10-19T09:00:00Z", "to": "2026-10-19T10:00:00Z"},
        "movements": [],
    }
    fake = FakePaystack(
        {
            ("GET", "/transaction"): ok(
                [
                    {"id": 71, "reference": "other_product_123", "amount": 1000, "currency": "NGN", "createdAt": "2026-10-19T09:30:00Z"},
                    {"id": 72, "reference": "apr_missing_from_ledger", "amount": 1000, "currency": "NGN", "createdAt": "2026-10-19T09:30:00Z"},
                ]
            ),
            ("GET", "/transfer"): ok(
                [
                    {"transfer_code": "TRF_other_product", "reference": "po_some_order", "amount": 900, "currency": "NGN", "createdAt": "2026-10-19T09:30:00Z"},
                ]
            ),
            ("GET", "/refund"): ok(
                [
                    {"id": 73, "reference": "apr_refund", "amount": 100, "currency": "NGN", "createdAt": "2026-10-19T09:30:00Z"},
                ]
            ),
        }
    )
    outcomes = await reconcile.compare(fake.client(), msg)
    assert {(outcome["provider_ref"], outcome["reason"]) for outcome in outcomes} == {
        ("72", "missing_in_ledger"),
        ("TRF_other_product", "missing_in_ledger"),
        ("73", "missing_in_ledger"),
    }


@pytest.mark.parametrize(
    "movement_changes,provider_transaction,expected_reason",
    [
        ({}, {"id": 77, "reference": "apr_verified_1", "amount": 1000, "currency": "NGN"}, None),
        ({}, {"id": 77, "reference": "apr_someone_else", "amount": 1000, "currency": "NGN"}, "reference_mismatch"),
        ({"provider_ref": "78"}, {"id": 77, "reference": "apr_verified_1", "amount": 1000, "currency": "NGN"}, "provider_reference_mismatch"),
        ({}, {"id": 77, "reference": "apr_verified_1", "amount": 999, "currency": "NGN"}, "amount_mismatch"),
        ({}, {"id": 77, "reference": "apr_verified_1", "amount": 1000, "currency": "USD"}, "amount_mismatch"),
    ],
    ids=["matching", "checkout-reference-mismatch", "transaction-id-mismatch", "amount-mismatch", "currency-mismatch"],
)
async def test_reconciliation_checks_actual_payment_movement_references(movement_changes, provider_transaction, expected_reason):
    movement = copy.deepcopy(example("ledger.reconcile_requested")["data"]["movements"][0])
    movement.update(
        reference="apr_verified_1",
        provider_ref="77",
        amount={"amount": 1000, "currency": "NGN"},
        at="2026-10-19T09:30:00Z",
    )
    movement.update(movement_changes)
    msg = {
        "window": {"from": "2026-10-19T09:00:00Z", "to": "2026-10-19T10:00:00Z"},
        "lookup": {"from": "2026-10-19T08:45:00Z", "to": "2026-10-19T10:15:00Z"},
        "movements": [movement],
    }
    fake = FakePaystack(
        {
            ("GET", "/transaction"): ok(
                [
                    {
                        **provider_transaction,
                        "status": "success",
                        "createdAt": "2026-10-19T09:30:00Z",
                    }
                ]
            ),
            ("GET", "/transfer"): ok([]),
            ("GET", "/refund"): ok([]),
        }
    )
    outcomes = await reconcile.compare(fake.client(), msg)
    assert [outcome["reason"] for outcome in outcomes] == ([] if expected_reason is None else [expected_reason])


def test_outcome_ids_differ_by_kind_and_source():
    assert outcome_id("charge_settled", "a") != outcome_id("charge_rejected", "a")
    assert outcome_id("charge_settled", "a") == outcome_id("charge_settled", "a")


async def test_only_the_local_emulator_is_told_whose_account_it_resolves():
    seen: list[dict] = []

    def handler(request: httpx.Request) -> httpx.Response:
        seen.append(dict(request.url.params))
        return httpx.Response(200, json={"status": True, "data": {"account_name": "ADAEZE OKAFOR"}})

    from paystack import Paystack

    for base, expected in (("https://api.paystack.co", False), ("http://paystack-emulator:8092", True)):
        client = Paystack("sk_test", base, client=httpx.AsyncClient(transport=httpx.MockTransport(handler)), backoff=0)
        await client.resolve_account("0123456789", "058", "Adaeze Okafor")
        assert ("holder" in seen[-1]) is expected


# Cross-border shipping (R48): the charge carries shipping, which pays the carrier.
SHIPPING = 500_000


def _with_shipping(msg: dict) -> dict:
    msg["shipping"] = {"amount": SHIPPING, "currency": "NGN"}
    return msg


async def test_payout_and_fee_leave_shipping_out(contract):
    fake = FakePaystack({("POST", "/transfer"): ok({"transfer_code": "TRF_1", "status": "pending"})})
    out = await Movements(fake.client(), FEE).on_transition(_with_shipping(_delivered()))
    contract.validate_data(topics.PAYMENTS_OUTCOME, out)
    # 4 500 000 charged: 500 000 shipping, 4 000 000 goods, 10 % fee on the goods.
    assert out["amount"]["amount"] == 3_600_000 and out["fee"]["amount"] == 400_000
    assert fake.calls[0][2]["amount"] == 3_600_000
    ledger = {line["account"]: line["amount"] for line in out["ledger"]}
    assert ledger == {"escrow": -4_500_000, "designer_payable": 3_600_000, "platform_fee": 400_000, "shipping_payable": SHIPPING}
    assert sum(ledger.values()) == 0


async def test_a_stripe_payout_leaves_shipping_out(contract):
    msg = _with_shipping(_delivered())
    msg["payout_recipient"] = {"provider": "stripe", "account_id": "acct_test1"}
    calls: list = []

    def handler(request: httpx.Request) -> httpx.Response:
        if request.method == "GET":
            return httpx.Response(200, json={"data": [], "has_more": False})  # no earlier refund or transfer
        calls.append(dict(httpx.QueryParams(request.content.decode())))
        return httpx.Response(200, json={"id": "tr_1"})

    stripe = Stripe("sk_test", client=httpx.AsyncClient(transport=httpx.MockTransport(handler)), retries=1, backoff=0)
    out = await Movements(None, FEE, stripe).on_transition(msg)
    contract.validate_data(topics.PAYMENTS_OUTCOME, out)
    assert calls[0]["amount"] == "3600000"
    assert sum(line["amount"] for line in out["ledger"]) == 0 and out["ledger"][0]["amount"] == -4_500_000


async def test_a_refund_returns_the_whole_charge_shipping_included(contract):
    fake = FakePaystack({("POST", "/refund"): ok({"id": 7})})
    msg = _with_shipping(_delivered()) | {"to": "refunded", "from": "paid"}
    out = await Movements(fake.client(), FEE).on_transition(msg)
    assert out["kind"] == "refund_issued" and out["amount"]["amount"] == 4_500_000


def test_the_platform_fee_at_settlement_is_a_share_of_the_goods(contract):
    msg = _event()
    msg["order"]["shipping"] = {"amount": SHIPPING, "currency": "NGN"}
    out = settle.decide(msg, FEE)
    contract.validate_data(topics.PAYMENTS_OUTCOME, out)
    assert out["kind"] == "charge_settled" and out["amount"]["amount"] == 4_500_000 and out["fee"]["amount"] == 400_000


def test_the_contract_carries_shipping_and_refuses_a_negative_amount(contract):
    from contract import ContractError

    good = _with_shipping(_delivered())
    contract.validate_data(topics.ORDERS_TRANSITION, good)
    bad = good | {"shipping": {"amount": -1, "currency": "NGN"}}
    with pytest.raises(ContractError):
        contract.validate_data(topics.ORDERS_TRANSITION, bad)
    event = _event()
    event["order"]["shipping"] = {"amount": SHIPPING, "currency": "NGN"}
    contract.validate_data(topics.PROVIDER_EVENT, event)


INSURANCE = 60_000


async def test_insurance_is_booked_apart_from_the_carrier_rate_and_never_reaches_the_designer(contract):
    fake = FakePaystack({("POST", "/transfer"): ok({"transfer_code": "TRF_1", "status": "pending"})})
    msg = _with_shipping(_delivered())
    msg["insurance"] = {"amount": INSURANCE, "currency": "NGN"}
    out = await Movements(fake.client(), FEE).on_transition(msg)
    contract.validate_data(topics.PAYMENTS_OUTCOME, out)
    ledger = {line["account"]: line["amount"] for line in out["ledger"]}
    assert ledger == {
        "escrow": -4_500_000,
        "designer_payable": 3_600_000,
        "platform_fee": 400_000,
        "shipping_payable": SHIPPING - INSURANCE,
        "insurance_payable": INSURANCE,
    }
    assert sum(ledger.values()) == 0 and fake.calls[0][2]["amount"] == 3_600_000


async def test_insurance_larger_than_shipping_is_refused():
    msg = _with_shipping(_delivered())
    msg["insurance"] = {"amount": SHIPPING + 1, "currency": "NGN"}
    with pytest.raises(ValueError):
        await Movements(FakePaystack({}).client(), FEE).on_transition(msg)


def test_the_contract_carries_insurance_and_refuses_a_negative_amount(contract):
    from contract import ContractError

    good = _with_shipping(_delivered())
    good["insurance"] = {"amount": INSURANCE, "currency": "NGN"}
    contract.validate_data(topics.ORDERS_TRANSITION, good)
    with pytest.raises(ContractError):
        contract.validate_data(topics.ORDERS_TRANSITION, good | {"insurance": {"amount": -1, "currency": "NGN"}})
    event = _event()
    event["order"]["shipping"] = {"amount": SHIPPING, "currency": "NGN"}
    event["order"]["insurance"] = {"amount": INSURANCE, "currency": "NGN"}
    contract.validate_data(topics.PROVIDER_EVENT, event)


def _settled_in_part(refund: int = 1_000_000, refunded: int = 0) -> dict:
    msg = _delivered()
    msg["refund"] = {"amount": refund, "currency": "NGN"}
    if refunded:
        msg["payment"] = msg["payment"] | {"refunded": {"amount": refunded, "currency": "NGN"}}
    return msg


async def test_a_dispute_settled_in_part_refunds_the_shopper_then_pays_the_rest(contract):
    fake = FakePaystack({("POST", "/refund"): ok({"id": 77}), ("POST", "/transfer"): ok({"transfer_code": "TRF_2"})})
    msg = _settled_in_part()
    contract.validate_data(topics.ORDERS_TRANSITION, msg)
    refund, payout = await Movements(fake.client(), FEE).outcomes(msg)
    contract.validate_data(topics.PAYMENTS_OUTCOME, refund)
    contract.validate_data(topics.PAYMENTS_OUTCOME, payout)
    assert refund["kind"] == "refund_issued" and refund["partial"] is True and refund["amount"]["amount"] == 1_000_000
    # 4,500,000 less the 1,000,000 given back leaves 3,500,000; the fee is 10% of that.
    assert payout["kind"] == "payout_released" and payout["fee"]["amount"] == 350_000 and payout["amount"]["amount"] == 3_150_000
    assert fake.calls[0][2] == {"transaction": "4099260516", "amount": 1_000_000, "merchant_note": f"apparule:refund-part-{msg['request_id']}-1000000"}
    assert fake.calls[1][2]["amount"] == 3_150_000
    # The whole charge leaves escrow exactly once across the two decisions.
    escrow = sum(line["amount"] for out in (refund, payout) for line in out["ledger"] if line["account"] == "escrow")
    assert escrow == -4_500_000
    assert all(sum(line["amount"] for line in out["ledger"]) == 0 for out in (refund, payout))


async def test_a_payout_retried_after_a_partial_refund_does_not_refund_again():
    fake = FakePaystack({("POST", "/refund"): ok({"id": 77}), ("POST", "/transfer"): ok({"transfer_code": "TRF_2"})})
    outcomes = await Movements(fake.client(), FEE).outcomes(_settled_in_part(refunded=1_000_000))
    assert [o["kind"] for o in outcomes] == ["payout_released"]
    assert outcomes[0]["amount"]["amount"] == 3_150_000
    assert [path for _, path, _ in fake.calls] == ["/transfer"]


async def test_a_failed_partial_refund_holds_the_payout(contract):
    fake = FakePaystack({("POST", "/refund"): (400, {"status": False, "message": "no"}), ("POST", "/transfer"): ok({"transfer_code": "TRF_2"})})
    outcomes = await Movements(fake.client(), FEE).outcomes(_settled_in_part())
    assert [o["kind"] for o in outcomes] == ["refund_failed"]
    contract.validate_data(topics.PAYMENTS_OUTCOME, outcomes[0])
    assert [path for _, path, _ in fake.calls] == ["/refund"]


@pytest.mark.parametrize("refund", [4_500_000, 5_000_000, -1], ids=["whole", "over", "negative"])
async def test_a_partial_refund_must_leave_something_to_pay(refund):
    fake = FakePaystack({("POST", "/refund"): ok({"id": 77}), ("POST", "/transfer"): ok({"transfer_code": "TRF_2"})})
    outcomes = await Movements(fake.client(), FEE).outcomes(_settled_in_part(refund))
    assert [o["kind"] for o in outcomes] == ["payout_failed"] and outcomes[0]["reason"] == "invalid_refund"
    assert fake.calls == []


async def test_a_stripe_dispute_settled_in_part_refunds_by_stripe_and_transfers_the_rest(contract):
    msg = _stripe_delivered() | {"refund": {"amount": 500_000, "currency": "NGN"}}
    calls: list = []

    def handler(request: httpx.Request) -> httpx.Response:
        if request.method == "GET":
            return httpx.Response(200, json={"data": [], "has_more": False})  # no earlier refund or transfer
        calls.append((request.url.path, dict(httpx.QueryParams(request.content.decode())), request.headers.get("Idempotency-Key")))
        return httpx.Response(200, json={"id": "re_1" if request.url.path.endswith("refunds") else "tr_1"})

    stripe = Stripe("sk_test", client=httpx.AsyncClient(transport=httpx.MockTransport(handler)), retries=1, backoff=0)
    refund, payout = await Movements(None, FEE, stripe).outcomes(msg)
    contract.validate_data(topics.PAYMENTS_OUTCOME, refund)
    contract.validate_data(topics.PAYMENTS_OUTCOME, payout)
    key = f"refund-part-{msg['request_id']}-500000"
    assert calls[0] == ("/v1/refunds", {"payment_intent": "pi_test_1", "amount": "500000", "metadata[apparule_key]": key}, key)
    assert calls[1][1]["amount"] == "3600000"  # (4,500,000 - 500,000) less 10%
    assert sum(line["amount"] for out in (refund, payout) for line in out["ledger"] if line["account"] == "escrow") == -4_500_000


async def test_a_refund_after_a_card_dispute_took_part_back_refunds_only_the_rest(contract):
    msg = _delivered() | {"to": "refunded", "from": "disputed"}
    msg["payment"] = msg["payment"] | {"refunded": {"amount": 1_000_000, "currency": "NGN"}}
    contract.validate_data(topics.ORDERS_TRANSITION, msg)
    fake = FakePaystack({("POST", "/refund"): ok({"id": 5})})
    out = await Movements(fake.client(), FEE).on_transition(msg)
    contract.validate_data(topics.PAYMENTS_OUTCOME, out)
    assert fake.calls[0][2]["amount"] == 3_500_000
    assert out["amount"]["amount"] == 3_500_000
    assert [line["amount"] for line in out["ledger"]] == [-3_500_000, 3_500_000]


async def test_nothing_is_refunded_when_the_card_dispute_took_it_all_back():
    msg = _delivered() | {"to": "refunded", "from": "disputed"}
    msg["payment"] = msg["payment"] | {"refunded": {"amount": 4_500_000, "currency": "NGN"}}
    fake = FakePaystack({("POST", "/refund"): ok({"id": 5})})
    assert await Movements(fake.client(), FEE).on_transition(msg) is None
    assert fake.calls == []


async def test_a_partial_refund_leaves_shipping_out_of_the_payout_base(contract):
    """Shipping pays the carrier: a settled dispute comes off the goods, and the
    fee and the payout are worked on what is left of them."""
    fake = FakePaystack(
        {
            ("POST", "/refund"): ok({"id": 9}),
            ("POST", "/transfer"): ok({"transfer_code": "TRF_1", "status": "pending"}),
        }
    )
    msg = _with_shipping(_settled_in_part(refund=1_000_000))
    msg["insurance"] = {"amount": INSURANCE, "currency": "NGN"}
    outcomes = await Movements(fake.client(), FEE).outcomes(msg)
    for out in outcomes:
        contract.validate_data(topics.PAYMENTS_OUTCOME, out)
    refund, payout = outcomes
    assert refund["amount"]["amount"] == 1_000_000
    # 4 500 000 charged, 500 000 shipping, 1 000 000 refunded: goods left 3 000 000, fee 300 000.
    assert payout["amount"]["amount"] == 2_700_000 and payout["fee"]["amount"] == 300_000
    ledger = {line["account"]: line["amount"] for line in payout["ledger"]}
    assert ledger == {
        "escrow": -3_500_000,
        "designer_payable": 2_700_000,
        "platform_fee": 300_000,
        "shipping_payable": SHIPPING - INSURANCE,
        "insurance_payable": INSURANCE,
    }
    assert sum(ledger.values()) == 0


async def test_a_settlement_that_leaves_no_goods_for_the_designer_is_refused():
    """The designer's goods are the charge less shipping; a settlement that
    refunds all of them is a refund, not a payout."""
    msg = _with_shipping(_settled_in_part(refund=4_000_000))
    out = await Movements(FakePaystack({}).client(), FEE).outcomes(msg)
    assert [o["kind"] for o in out] == ["payout_failed"] and out[0]["reason"] == "invalid_refund"
