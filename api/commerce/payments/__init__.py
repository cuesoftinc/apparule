"""Money decisions (S-6, system-design.md §6.3): does a charge settle an
order, what a payout is, and executing transfers and refunds. Every
decision goes back to common as an apparule.payments.outcome with the
ledger lines to append; common stores it as made."""

import logging
import uuid

log = logging.getLogger(__name__)

# Outcome ids are uuid5 of the decision's source, so the same decision made
# twice (a redelivered message) carries the same id and is stored once.
NAMESPACE = uuid.UUID("6f1c3a2e-9b4d-4e8f-a1c7-3d5b2e9f0a41")


def outcome_id(kind: str, source: str) -> str:
    return str(uuid.uuid5(NAMESPACE, f"{kind}:{source}"))


def money(amount: int, currency: str) -> dict:
    return {"amount": amount, "currency": currency}


def platform_fee(quote: int, bps: int) -> int:
    """A-1: the fee is a share of the quote, rounded to the kobo."""
    return (quote * bps + 5_000) // 10_000


def settled_amount(data: dict) -> int | None:
    """The amount a Paystack charge settles, to compare with what its checkout
    was started for: `requested_amount` when Paystack states it (a customer who
    bears the fees is charged requested_amount + fees), else `amount`. None when
    the charge does not fit: not a whole number, for less than was requested, or
    for more than requested plus the fees. The fee is for the books and is logged;
    it is Paystack's, so it never enters escrow."""

    def whole(v) -> bool:
        return isinstance(v, int) and not isinstance(v, bool)

    charged = data.get("amount")
    if not whole(charged):
        return None
    requested = data.get("requested_amount")
    if requested is None:
        return charged
    fees = data.get("fees")
    fees = 0 if fees is None else fees
    if not whole(requested) or not whole(fees) or requested <= 0 or fees < 0 or not requested <= charged <= requested + fees:
        return None
    if charged > requested:
        log.info("paystack fees borne by the customer", extra={"reference": str(data.get("reference", "")), "requested_amount": requested, "fees": fees, "amount": charged})
    return requested
