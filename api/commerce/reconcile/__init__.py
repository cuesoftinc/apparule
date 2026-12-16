"""apparule.ledger.reconcile_requested -> mismatches for a human (§6.4).

The window's ledger movements (from common) are compared with Paystack's
successful transactions, transfers and refunds by provider ID and reference.
Paystack dates an item by its own clock and the ledger by when the outcome
arrived, so both sides are searched over `lookup` (the window widened on both
sides), and only items inside the window with a mismatch are reported. Every
disagreement becomes a payments.outcome of kind mismatch; commerce never
"fixes" the ledger itself.
"""

from datetime import UTC, datetime, timedelta

from payments import money, outcome_id, settled_amount
from paystack import Paystack

# A transfer that is not `success` this long after the ledger booked it is stuck. Live payouts are automatic but
# land the next working day, so 72 hours (a weekend) is normal; one waiting for an OTP, or failed, is flagged at once.
# Paystack's final statuses of a transfer that sent no money. `abandoned` is a transfer held for an OTP that no one
# entered before the window expired: it is dead, not waiting.
FINAL_NOT_SENT = ("failed", "reversed", "abandoned", "rejected", "blocked")
TRANSFER_GRACE = timedelta(hours=72)


def _transfer_problem(status: object, at: datetime | None) -> str | None:
    """Why a payout the ledger booked is not final at Paystack; None when it is, or when Paystack names no status."""
    if not status or str(status).lower() == "success":
        return None
    status = str(status).lower()
    if status == "otp":
        return "transfer_otp_required"
    if status in FINAL_NOT_SENT:
        return "transfer_failed"
    if at is None or datetime.now(UTC) - at >= TRANSFER_GRACE:
        return "transfer_not_final"
    return None


async def compare(paystack: Paystack, msg: dict) -> list[dict]:
    start, end = msg["window"]["from"], msg["window"]["to"]
    lookup = msg.get("lookup") or msg["window"]
    window = (_parse(start), _parse(end))
    # Primary id -> (kind, amount, currency, created); references alias ids.
    provider: dict[str, tuple[str, int, str, datetime | None]] = {}
    aliases: dict[str, str] = {}
    provider_references: dict[str, str] = {}
    transfer_status: dict[str, object] = {}
    for t in await paystack.transactions(lookup["from"], lookup["to"]):
        # Paystack credentials are shared across products. Only Apparule's
        # checkout namespace belongs in Apparule's missing-ledger report.
        reference = str(t.get("reference", ""))
        if not reference.startswith("apr_"):
            continue
        key = str(t.get("id"))
        # A customer who bears the fees is charged more than the ledger holds.
        provider[key] = ("charge", _charged(t), str(t.get("currency", "NGN")), _created(t))
        aliases[reference] = key
        provider_references[key] = reference
    for t in await paystack.transfers(lookup["from"], lookup["to"]):
        key = str(t.get("transfer_code"))
        provider[key] = ("payout", int(t.get("amount", 0)), str(t.get("currency", "NGN")), _created(t))
        aliases[str(t.get("reference"))] = key
        provider_references[key] = str(t.get("reference", ""))
        transfer_status[key] = t.get("status")
    for r in await paystack.refunds(lookup["from"], lookup["to"]):
        key = str(r.get("id"))
        provider[key] = ("refund", int(r.get("amount", 0)), str(r.get("currency", "NGN")), _created(r))
        provider_references[key] = str(r.get("reference", ""))

    out: list[dict] = []
    seen: set[str] = set()
    label = f"{start}/{end}"
    for m in msg["movements"]:
        ref, amount = m["reference"], m["amount"]
        provider_ref = str(m.get("provider_ref") or "")
        key = provider_ref if provider_ref in provider else None
        reference_key = aliases.get(ref) if m["kind"] in ("charge", "payout") else None
        if provider_ref and key is None and reference_key is not None:
            # The checkout/payout reference identifies a provider item, but
            # its recorded provider ID disagrees with that item's actual ID.
            seen.add(reference_key)
            if _inside(_parse(m["at"]) if "at" in m else None, window):
                out.append(_mismatch(label, m, "provider_reference_mismatch"))
            continue
        if not provider_ref:
            key = ref if ref in provider else aliases.get(ref)
        if key is not None:
            seen.add(key)
        if not _inside(_parse(m["at"]) if "at" in m else None, window):
            continue  # matched for the other side only; its own window reports it
        if key is None:
            out.append(_mismatch(label, m, "missing_in_provider"))
        elif provider_ref and m["kind"] == "charge" and provider_references.get(key) and provider_references[key] != ref:
            out.append(_mismatch(label, m, "reference_mismatch"))
        elif provider[key][1] != amount["amount"] or provider[key][2] != amount["currency"]:
            out.append(_mismatch(label, m, "amount_mismatch"))
        elif m["kind"] == "payout" and (problem := _transfer_problem(transfer_status.get(key), _parse(m["at"]) if "at" in m else None)):
            out.append(_mismatch(label, m, problem))
    # Paystack money the ledger never recorded.
    for key in sorted(provider.keys() - seen):
        kind, amount, currency, created = provider[key]
        if not _inside(created, window):
            continue
        out.append(
            {
                "outcome_id": outcome_id("mismatch", f"{label}:{key}"),
                "kind": "mismatch",
                "reference": key,
                "provider_ref": key,
                "amount": money(amount, currency),
                "reason": "missing_in_ledger",
            }
        )
    return out


def _charged(t: dict) -> int:
    """What the ledger holds for a charge: requested_amount when it fits the charge, else the raw amount (a mismatch)."""
    settled = settled_amount(t)
    return settled if settled is not None else int(t.get("amount", 0))


def _parse(value: str) -> datetime:
    at = datetime.fromisoformat(value)
    return at if at.tzinfo else at.replace(tzinfo=UTC)


def _created(item: dict) -> datetime | None:
    value = item.get("createdAt") or item.get("created_at")
    try:
        return _parse(str(value)) if value else None
    except ValueError:
        return None


def _inside(at: datetime | None, window: tuple[datetime, datetime]) -> bool:
    """An item without a time is judged in every window it is found in."""
    return at is None or window[0] <= at < window[1]


def _mismatch(window: str, m: dict, reason: str) -> dict:
    return {
        "outcome_id": outcome_id("mismatch", f"{window}:{m['reference']}"),
        "kind": "mismatch",
        "request_id": m["request_id"],
        "reference": m["reference"],
        "amount": m["amount"],
        "reason": reason,
    }
