"""apparule.orders.transition -> payouts and refunds (§6.3).

`delivered` releases the payout (quote - fee) to the designer's transfer
recipient; `refunded` refunds the requested amount (the customer's Paystack
processing fee isn't part of it). A dispute that staff settle in part arrives as `delivered` with a
`refund`: the shopper is refunded that part first, then the rest less the
fee on the rest is paid out. Other transitions need no money. Every provider
call carries a key derived from the order, and before a refund or a Stripe
transfer the provider is asked what it already did under that key (a Paystack
transfer reference is refused when used twice). A redelivered transition, even
one whose first call Paystack took before the answer was lost, or one that
comes after Stripe's 24-hour key window, never pays or refunds twice; when the
provider cannot say, nothing is sent and the outcome fails for a retry.
"""

import logging

from payments import money, outcome_id, platform_fee
from paystack import Paystack, PaystackError, PaystackUnavailable
from paystack import RefundUnconfirmed as PaystackRefundUnconfirmed
from stripe import RefundUnconfirmed as StripeRefundUnconfirmed
from stripe import Stripe, StripeError, StripeUnavailable

log = logging.getLogger(__name__)


def _reference_taken(exc: PaystackError) -> bool:
    """Paystack refuses a reused transfer reference with code duplicate_transfer_reference ("Please provide a unique
    reference. Reference already exists on a transfer", read on the test key, 22 Dec): a transfer under it exists."""
    text = str(exc).lower()
    return exc.code == "duplicate_transfer_reference" or "duplicate" in text or ("reference" in text and "already" in text)


def payout_reference(request_id: str, attempt: int = 0) -> str:
    """po_<request id hex> for the first transfer, po_<request id hex>_<n> for the nth staff resend of a failed payout
    (Paystack refuses a reused reference, and reads a duplicate as already sent)."""
    ref = "po_" + request_id.replace("-", "")
    return f"{ref}_{attempt}" if attempt else ref


_ACCOUNT_REFUSED = ("invalid", "not found", "could not", "cannot find", "closed", "inactive", "deactivated", "does not exist")


# Paystack's transfer `status`: only `success` is final. `otp` waits for a human to
# enter a code that never comes (transfer OTP is on for the account); `pending` and
# `received` are in flight. Anything else, or nothing, is not final.
TRANSFER_FINAL = "success"
TRANSFER_OTP = "otp"


def _transfer_status(transfer: dict) -> str:
    return str(transfer.get("status") or "pending").lower()


def _account_refused(message: str) -> bool:
    """Paystack refused the transfer because it no longer accepts the payout account."""
    text = message.lower()
    return ("recipient" in text or "account" in text) and any(hint in text for hint in _ACCOUNT_REFUSED)


def _shipping(msg: dict, currency: str) -> int:
    """The part of the charge that paid shipping (R48); the fee and the payout are worked on the rest."""
    ship = msg.get("shipping")
    if not ship:
        return 0
    if ship["currency"] != currency:
        raise ValueError("shipping currency differs from the charge")
    return ship["amount"]


def _insurance(msg: dict, currency: str, shipping: int) -> int:
    """The insurance inside shipping (R58): the carrier's premium for insuring the parcel at its declared value."""
    ins = msg.get("insurance")
    if not ins:
        return 0
    if ins["currency"] != currency or ins["amount"] > shipping:
        raise ValueError("insurance must be in the charge's currency and inside shipping")
    return ins["amount"]


def _payout_ledger(amount: int, payout: int, fee: int, shipping: int, insurance: int = 0) -> list[dict]:
    lines = [{"account": "escrow", "amount": -amount}, {"account": "designer_payable", "amount": payout}, {"account": "platform_fee", "amount": fee}]
    if shipping - insurance:
        lines.append({"account": "shipping_payable", "amount": shipping - insurance})
    if insurance:
        lines.append({"account": "insurance_payable", "amount": insurance})
    return lines


class Movements:
    def __init__(self, paystack: Paystack | None, fee_bps: int, stripe: Stripe | None = None):
        self._paystack = paystack
        self._stripe = stripe
        self._fee_bps = fee_bps

    async def on_transition(self, msg: dict) -> dict | None:
        """The decision that closes the movement: the payout, or the refund."""
        outcomes = await self.outcomes(msg)
        return outcomes[-1] if outcomes else None

    async def outcomes(self, msg: dict) -> list[dict]:
        """Every decision a transition makes, in order: a partial refund, when
        a dispute was settled in part, then the payout."""
        if msg["to"] == "delivered":
            return await self._release(msg)
        if msg["to"] == "refunded":
            refund = await self._refund(msg)
            return [refund] if refund else []
        return []

    async def _release(self, msg: dict) -> list[dict]:
        request_id, source = msg["request_id"], msg["transition_id"]
        payment = msg.get("payment")
        if not payment:
            log.error("delivered order has no held payment", extra={"request_id": request_id})
            return []
        amount = payment["amount"]["amount"]
        agreed = (msg.get("refund") or {}).get("amount", 0)
        shipping = _shipping(msg, payment["amount"]["currency"])
        if not 0 <= agreed < amount - shipping:
            return [{"outcome_id": outcome_id("payout_failed", source), "kind": "payout_failed", "request_id": request_id, "transition_id": source, "reason": "invalid_refund"}]
        outcomes: list[dict] = []
        owed = agreed - (payment.get("refunded") or {}).get("amount", 0)
        if owed > 0:
            refund = await self._partial_refund(msg, payment, owed, agreed)
            outcomes.append(refund)
            if refund["kind"] == "refund_failed":
                return outcomes
        payout = await self._payout(msg, amount - agreed)
        return outcomes + ([payout] if payout else [])

    async def _partial_refund(self, msg: dict, payment: dict, owed: int, agreed: int) -> dict:
        """Refunds what a dispute settlement gave the shopper, once: the key
        names the order and the agreed total, and the provider is asked first
        for a refund already made under it."""
        request_id, source = msg["request_id"], msg["transition_id"]
        currency = payment["amount"]["currency"]
        transaction = payment.get("provider_transaction_id") or payment["reference"]
        key = f"refund-part-{request_id}-{agreed}"
        refunded = (payment.get("refunded") or {}).get("amount", 0)

        def failed(reason: str) -> dict:
            return {"outcome_id": outcome_id("refund_failed", source), "kind": "refund_failed", "request_id": request_id, "transition_id": source, "reason": reason}

        if payment.get("provider") == "stripe":
            if self._stripe is None:
                return failed("provider_error")
            try:
                refund = await self._stripe.refund(transaction, owed, key, known_refunded=refunded)
            except StripeRefundUnconfirmed:
                return failed("refund_unconfirmed")
            except StripeError:
                return failed("provider_refused")
            except StripeUnavailable:
                return failed("provider_error")
        elif self._paystack is None:
            return failed("provider_error")
        else:
            try:
                refund = await self._paystack.refund(transaction, owed, key, reference=payment["reference"], known_refunded=refunded)
            except PaystackRefundUnconfirmed:
                return failed("refund_unconfirmed")
            except PaystackError:
                return failed("provider_refused")
            except PaystackUnavailable:
                return failed("provider_error")
        return {
            "outcome_id": outcome_id("refund_partial", source),
            "kind": "refund_issued",
            "partial": True,
            "request_id": request_id,
            "transition_id": source,
            "reference": payment["reference"],
            "provider_ref": str(refund.get("id", "")),
            "amount": money(owed, currency),
            "ledger": [{"account": "escrow", "amount": -owed}, {"account": "refund", "amount": owed}],
        }

    async def _payout(self, msg: dict, amount: int) -> dict | None:
        """Pays out `amount` less the fee on it: the whole charge, or what is
        left of it after a partial refund."""
        request_id, source = msg["request_id"], msg["transition_id"]
        attempt = int(msg.get("payout_attempt") or 0)
        currency = msg["payment"]["amount"]["currency"]
        shipping = _shipping(msg, currency)
        insurance = _insurance(msg, currency, shipping)
        # Shipping (and the insurance in it) pays the carrier: the fee and the payout are worked on the rest.
        fee = platform_fee(amount - shipping, self._fee_bps)
        payout = amount - shipping - fee

        def failed(reason: str) -> dict:
            return {"outcome_id": outcome_id("payout_failed", source), "kind": "payout_failed", "request_id": request_id, "transition_id": source, "reason": reason}

        recipient = msg.get("payout_recipient")
        if recipient and recipient.get("provider") == "stripe":
            return await self._stripe_payout(msg, payout, fee, currency, recipient["account_id"], failed, shipping, insurance)
        if self._paystack is None:
            # A Paystack payout is a transfer: with no key the money stays in escrow.
            log.warning("payout waits for a Paystack key", extra={"request_id": request_id})
            return None
        if not recipient:
            return failed("no_recipient")
        if currency != "NGN":
            # A Paystack recipient is a naira account and the transfer names no currency: sending a
            # dollar order's cents through it would pay the wrong amount. A human pays it.
            return failed("currency_mismatch")
        reference = payout_reference(request_id, attempt)
        try:
            # A redelivered message finds the transfer its first delivery made and reports that, never a refusal. When
            # Paystack cannot say, nothing is sent: provider_error, which common's payout sweep retries later.
            transfer = await self._paystack.find_transfer(reference)
            if transfer is None:
                try:
                    transfer = await self._paystack.transfer(payout, recipient["recipient_code"], reference, "Apparule payout")
                except PaystackUnavailable:
                    # No answer: the transfer may have been made. Report it if Paystack shows it; otherwise
                    # provider_error, never a refusal, and common's payout sweep tries again under this same reference.
                    transfer = await self._paystack.find_transfer(reference)
                    if transfer is None:
                        return failed("provider_error")
                except PaystackError as exc:
                    # A definite answer to this one POST. A delivery running beside this one may have made the transfer:
                    # report it if Paystack shows it, and read a refusal of the reference itself as sent.
                    transfer = await self._paystack.find_transfer(reference)
                    if transfer is None:
                        if _reference_taken(exc):
                            # Paystack says the reference exists but cannot show it yet: sent, not final.
                            transfer = {}
                        elif "reference" in str(exc).lower():
                            # Some other words about the reference: not a definite no to the payout, so never final.
                            return failed("provider_error")
                        else:
                            return failed("account_invalid" if _account_refused(str(exc)) else "provider_refused")
        except PaystackUnavailable:
            return failed("provider_error")
        transfer = {**transfer, "transfer_code": transfer.get("transfer_code") or reference}
        status = _transfer_status(transfer)
        out = {
            "outcome_id": outcome_id("payout_released", source),
            "kind": "payout_released",
            "request_id": request_id,
            "transition_id": source,
            "reference": reference,
            "provider_ref": str(transfer.get("transfer_code", "")),
            "amount": money(payout, currency),
            "fee": money(fee, currency),
            "transfer_status": status,
            "ledger": _payout_ledger(amount, payout, fee, shipping, insurance),
        }
        if status == TRANSFER_OTP:
            # The transfer never finalises without a human: say so now, not when a designer asks.
            out["reason"] = "transfer_otp_required"
            log.error("money needs attention", extra={"request_id": request_id, "reason": "transfer_otp_required", "reference": out["reference"]})
        return out

    async def _stripe_payout(self, msg: dict, payout: int, fee: int, currency: str, account_id: str, failed, shipping: int = 0, insurance: int = 0) -> dict | None:
        """A designer in a Stripe Connect country is paid by a transfer to the
        connected account, in the currency of the charge."""
        request_id, source = msg["request_id"], msg["transition_id"]
        attempt = int(msg.get("payout_attempt") or 0)
        if self._stripe is None:
            log.warning("payout waits for a Stripe key", extra={"request_id": request_id})
            return None
        amount = payout + fee + shipping
        try:
            transfer = await self._stripe.transfer(payout, currency, account_id, payout_reference(request_id, attempt))
        except StripeError as exc:
            # The card money is not available at Stripe yet: common asks again later.
            return failed("balance_insufficient" if exc.code == "balance_insufficient" else "provider_refused")
        except StripeUnavailable:
            return failed("provider_error")
        return {
            "outcome_id": outcome_id("payout_released", source),
            "kind": "payout_released",
            "request_id": request_id,
            "transition_id": source,
            "reference": payout_reference(request_id, attempt),
            "provider_ref": str(transfer.get("id", "")),
            "amount": money(payout, currency),
            "fee": money(fee, currency),
            # A Stripe transfer is final when it is created (it has no pending status and no transfer.success
            # event; only transfer.reversed follows), so it carries no transfer_status and common books it paid.
            "ledger": _payout_ledger(amount, payout, fee, shipping, insurance),
        }

    async def _refund(self, msg: dict) -> dict | None:
        request_id, source = msg["request_id"], msg["transition_id"]
        payment = msg.get("payment")
        if not payment:
            return None  # refunded before any charge settled: no money moved
        # A card dispute may already have taken part of it back: refund the rest.
        refunded = (payment.get("refunded") or {}).get("amount", 0)
        amount = payment["amount"]["amount"] - refunded
        if amount <= 0:
            return None
        currency = payment["amount"]["currency"]
        transaction = payment.get("provider_transaction_id") or payment["reference"]

        def failed(reason: str) -> dict:
            return {"outcome_id": outcome_id("refund_failed", source), "kind": "refund_failed", "request_id": request_id, "transition_id": source, "reason": reason}

        if payment.get("provider") == "stripe":
            if self._stripe is None:
                return failed("provider_error")
            try:
                refund = await self._stripe.refund(transaction, amount, f"refund-{source}", known_refunded=refunded)
            except StripeRefundUnconfirmed:
                return failed("refund_unconfirmed")
            except StripeError:
                return failed("provider_refused")
            except StripeUnavailable:
                return failed("provider_error")
        elif self._paystack is None:
            return failed("provider_error")
        else:
            try:
                refund = await self._paystack.refund(transaction, amount, f"refund-{source}", reference=payment["reference"], known_refunded=refunded)
            except PaystackRefundUnconfirmed:
                return failed("refund_unconfirmed")
            except PaystackError as exc:
                if "fully reversed" not in str(exc).lower() and "already" not in str(exc).lower():
                    return failed("provider_refused")
                refund = {}
            except PaystackUnavailable:
                return failed("provider_error")
        return {
            "outcome_id": outcome_id("refund_issued", source),
            "kind": "refund_issued",
            "request_id": request_id,
            "transition_id": source,
            "reference": payment["reference"],
            "provider_ref": str(refund.get("id", "")),
            "amount": money(amount, currency),
            "ledger": [{"account": "escrow", "amount": -amount}, {"account": "refund", "amount": amount}],
        }
