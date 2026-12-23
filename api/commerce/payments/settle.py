"""apparule.payments.provider_event -> a decision about a Paystack event.

charge.success settles an order when the reference names an order that is
still quoted and the amount and currency match what its checkout was started
for (the payment row, never the current quote); the money moves into escrow.
Anything else is rejected with a reason for a human.
Transfer and refund webhooks confirm or fail what commerce started: transfer.success
confirms a payout (payout_confirmed), transfer.failed and transfer.reversed fail it.
"""

from payments import ads, money, outcome_id, platform_fee, settled_amount


def ordering_key(outcome: dict | None, msg: dict) -> str:
    """The key an outcome of this provider event is sent under: its request, else its campaign (an ad charge's
    outcome shares it with the ads.campaign_state sent after it, on the same topic, so the two stay in order),
    else the provider event."""
    if not outcome:
        return ""
    return outcome.get("request_id") or outcome.get("campaign_id") or msg["provider_event_id"]


def decide(msg: dict, fee_bps: int) -> dict | None:
    event = msg["event"]
    data = msg["payload"]
    source = msg["provider_event_id"]
    base = {"provider_event_id": source}
    if event == "charge.success":
        if str(data.get("reference", "")).startswith("adc_"):
            return ads.charge(msg)
        return _charge(msg, data, base, fee_bps)
    if event == "transfer.success":
        return _transfer_confirmed(base, data, source)
    if event in ("transfer.failed", "transfer.reversed"):
        request_id = _request_from_reference(data.get("reference", ""))
        out = {
            **base,
            "outcome_id": outcome_id("payout_failed", source),
            "kind": "payout_failed",
            "reference": str(data.get("reference", "")),
            "provider_ref": str(data.get("transfer_code", "")),
            "reason": "provider_error",
        }
        if request_id:
            out["request_id"] = request_id
        return out
    if event == "refund.failed":
        return {**base, "outcome_id": outcome_id("refund_failed", source), "kind": "refund_failed", "reason": "provider_error", "provider_ref": str(data.get("id", ""))}
    # charge.dispute.*, refund.processed: informational;
    # the provider event is stored, and reconciliation covers the money.
    return None


def _transfer_confirmed(base: dict, data: dict, source: str) -> dict | None:
    """Paystack finished a transfer: the payout common recorded as pending is paid. A transfer that is not ours
    (no po_ reference) or not reported as success is no decision."""
    request_id = _request_from_reference(str(data.get("reference", "")))
    if request_id is None or str(data.get("status", "success")).lower() != "success":
        return None
    return {
        **base,
        "outcome_id": outcome_id("payout_confirmed", source),
        "kind": "payout_confirmed",
        "request_id": request_id,
        "reference": str(data.get("reference", "")),
        "provider_ref": str(data.get("transfer_code", "")),
    }


def _charge(msg: dict, data: dict, base: dict, fee_bps: int) -> dict | None:
    source = msg["provider_event_id"]
    order = msg.get("order")
    reference = str(data.get("reference", ""))
    # Paystack assigns the same immutable transaction id to its verification
    # response and eventual webhook. Using it makes both ingress paths converge
    # on one durable payment outcome. A Stripe charge is the paid Checkout
    # Session {id, provider_ref}: the session id keys the outcome and the
    # payment intent is the transaction a refund names.
    if msg.get("provider") == "stripe":
        intent = data.get("provider_ref")
        valid_transaction_id = isinstance(intent, str) and intent != ""
        transaction_id = intent
        outcome_source = str(data.get("id") or source)
    else:
        transaction_id = data.get("id")
        valid_transaction_id = isinstance(transaction_id, int) and not isinstance(transaction_id, bool) and 0 < transaction_id <= 9_223_372_036_854_775_807
        outcome_source = str(transaction_id) if valid_transaction_id else source

    def reject(reason: str) -> dict:
        out = {
            **base,
            "outcome_id": outcome_id("charge_rejected", outcome_source),
            "kind": "charge_rejected",
            "reference": reference,
            "reason": reason,
        }
        if order:
            out["request_id"] = order["request_id"]
        return out

    if not reference.startswith("apr_"):
        return reject("unknown_reference")
    if data.get("status") != "success":
        return reject("provider_error")
    if not valid_transaction_id:
        return reject("invalid_transaction_id")
    if not order:
        return reject("unknown_reference")
    if order.get("reference") != reference:
        return reject("unknown_reference")
    # The amount the checkout was started for; the quote may differ since.
    expected = order.get("payment")
    if not expected:
        return reject("unknown_reference")
    if data.get("currency") != expected["currency"]:
        return reject("currency_mismatch")
    # What we asked for; a customer who bears Paystack's fees was charged more.
    amount = settled_amount(data)
    if amount is None or amount != expected["amount"]:
        return reject("amount_mismatch")
    if order["status"] == "paid":
        # A delayed duplicate from Paystack after this exact transaction was
        # already settled is explicitly acknowledged by common. A different
        # transaction ID stays visible as a rejected charge for human review.
        if order.get("provider_ref") == str(transaction_id):
            return {
                **base,
                "outcome_id": outcome_id("charge_duplicate", str(transaction_id)),
                "kind": "charge_duplicate",
                "request_id": order["request_id"],
                "reference": reference,
                "provider_ref": str(transaction_id),
                "amount": money(amount, expected["currency"]),
            }
        return reject("order_not_payable")
    if order["status"] != "quoted":
        return reject("order_not_payable")
    currency = expected["currency"]
    ship = order.get("shipping")
    shipping = ship["amount"] if ship and ship["currency"] == currency else 0
    # The fee is a share of the goods: shipping pays the carrier, not the platform or the designer.
    fee = platform_fee(amount - shipping, fee_bps)
    return {
        **base,
        "outcome_id": outcome_id("charge_settled", outcome_source),
        "kind": "charge_settled",
        "request_id": order["request_id"],
        "reference": reference,
        "provider_ref": str(transaction_id),
        "amount": money(amount, currency),
        "fee": money(fee, currency),
        "ledger": [{"account": "escrow", "amount": amount}, {"account": "customer_funds", "amount": -amount}],
    }


def _request_from_reference(reference: str) -> str | None:
    """Payout references are po_<request id hex> or, for the nth staff resend, po_<request id hex>_<n>; see
    movements.payout_reference."""
    head, _, attempt = reference.partition("_")[2].partition("_")
    if reference.startswith("po_") and len(head) == 32 and (not attempt or attempt.isdigit()):
        return f"{head[:8]}-{head[8:12]}-{head[12:16]}-{head[16:20]}-{head[20:]}"
    return None
