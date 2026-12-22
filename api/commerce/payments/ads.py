"""Ad money decisions (flows/ads.md §5, D76, C67): an ad charge settles into
escrow with its VAT apart, the spend is recognised from the impressions served,
and the unspent remainder is refunded to the original method with its share of
the VAT; what an App Store purchase or promotion credit paid for comes back as
promotion credit instead (R112). Every decision goes back to common as a payments.outcome (or an
ads.campaign_state), stored as made; the messages carry everything needed, so
nothing here keeps state."""

import time
from datetime import UTC, datetime

from payments import money, outcome_id, settled_amount
from paystack import REFUND_START_SECONDS, Paystack, PaystackError, PaystackUnavailable
from paystack import RefundUnconfirmed as PaystackRefundUnconfirmed
from stripe import RefundUnconfirmed as StripeRefundUnconfirmed
from stripe import Stripe, StripeError, StripeUnavailable

# A budget charge settles an approved campaign; a top-up settles a paid one.
CREDIT_PROVIDERS = {"apple_iap", "promo_credit"}
PAYABLE = {"approved", "scheduled", "active", "paused", "budget_used"}


def charge(msg: dict) -> dict | None:
    """apparule.payments.provider_event for an adc_ reference -> an outcome."""
    ad = msg.get("ad_charge")
    if not ad:
        return None  # an unknown reference names no campaign: nothing to decide
    data = msg["payload"]
    campaign = ad["campaign_id"]
    budget, currency = ad["payment"]["amount"], ad["payment"]["currency"]
    vat = (ad.get("vat") or {}).get("amount", 0)
    source = str(data.get("id", msg["provider_event_id"]))
    base = {"provider_event_id": msg["provider_event_id"], "campaign_id": campaign, "reference": str(data.get("reference", "")), "ad_amount": money(budget, currency)}

    def reject(reason: str) -> dict:
        return {**base, "outcome_id": outcome_id("ad_charge_rejected", source), "kind": "ad_charge_rejected", "reason": reason}

    if data.get("status") != "success":
        return reject("provider_error")
    if base["reference"] != ad.get("reference", base["reference"]):
        return reject("reference_mismatch")
    if data.get("currency") != currency:
        return reject("currency_mismatch")
    if settled_amount(data) != budget + vat:
        return reject("amount_mismatch")
    if ad["campaign_status"] not in PAYABLE:
        return reject("order_not_payable")
    # A charge the promotion credit pays comes out of the credit liability, not out of money received.
    source_account = "ad_credit" if msg.get("provider") == "promo_credit" else "customer_funds"
    ledger = [{"account": source_account, "amount": -(budget + vat)}, {"account": "ad_escrow", "amount": budget}]
    out = {
        **base,
        "outcome_id": outcome_id("ad_charge_settled", source),
        "kind": "ad_charge_settled",
        "provider_ref": str(data.get("provider_ref") or data.get("id", "")),
        "ledger": ledger,
    }
    if vat:
        out["ad_vat"] = money(vat, currency)
        ledger.append({"account": "vat_payable", "amount": vat})
    return out


def state_after_charge(msg: dict, outcome: dict) -> dict:
    """The campaign is live: ads.campaign_state `active`, with the spend so far
    (zero for a first charge) so a top-up never lowers it."""
    ad = msg["ad_charge"]
    spent = ad.get("spent") or {}
    currency = outcome["ad_amount"]["currency"]
    return {
        "campaign_id": ad["campaign_id"],
        "state": "active",
        "spent": {"total": money(spent.get("total", 0), currency), "feed": spent.get("feed", 0), "story": spent.get("story", 0)},
        "as_of": _now(),
    }


def recognised(msg: dict, budget: int) -> tuple[int, int, int]:
    """(total, feed, story) minor units recognised from the impressions at the
    frozen prices, rounded down per placement and never past the budget."""
    imp = msg["impressions"]
    cpm = msg.get("cpm_minor") or {}
    feed = imp["feed"] * cpm.get("feed", 0) // 1000
    story = imp["story"] * cpm.get("story", 0) // 1000
    feed = min(feed, budget)
    story = min(story, budget - feed)
    return feed + story, feed, story


def spend(msg: dict) -> dict | None:
    """apparule.ads.spend_batch -> ads.campaign_state. A batch with no budget
    (from before the budget was sent) decides nothing."""
    budget = msg.get("budget_minor")
    if not budget:
        return None
    total, feed, story = recognised(msg, budget)
    return {
        "campaign_id": msg["campaign_id"],
        "state": "budget_used" if total >= budget else "active",
        "spent": {"total": money(total, msg["currency"]), "feed": feed, "story": story},
        "batch_id": msg["batch_id"],
        "as_of": _now(),
    }


async def refund(msg: dict, paystack: Paystack | None, stripe: Stripe | None) -> list[dict]:
    """apparule.ads.refund_requested -> one outcome per charge refunded. The
    remainder is what was paid for the budget less what was recognised; it
    comes back from the newest charge first, with that charge's share of VAT."""
    campaign, currency = msg["campaign_id"], msg["currency"]
    post_by = time.monotonic() + REFUND_START_SECONDS
    charges = msg.get("charges") or []
    paid = sum(c["budget_minor"] for c in charges)
    spent, _, _ = recognised(msg, paid) if paid else (0, 0, 0)
    left = paid - spent - sum(c["refunded_minor"] for c in charges)
    outcomes: list[dict] = []
    for c in reversed(charges):
        if left <= 0:
            break
        take = min(left, c["budget_minor"] - c["refunded_minor"])
        if take <= 0:
            continue
        left -= take
        if c["provider"] in CREDIT_PROVIDERS:
            # What the App Store collected, or credit paid, never goes back as money: it goes back as credit.
            source = f"{campaign}:{c['reference']}:{c['refunded_minor']}"
            outcomes.append(
                {
                    "campaign_id": campaign,
                    "reference": c["reference"],
                    "ad_amount": money(take, currency),
                    "outcome_id": outcome_id("ad_credit_issued", source),
                    "kind": "ad_credit_issued",
                    "ledger": [{"account": "ad_escrow", "amount": -take}, {"account": "ad_credit", "amount": take}],
                }
            )
            continue
        vat_part = take * c["vat_minor"] // c["budget_minor"]
        # The key names what the charge had given back before, so a later refund of the same charge is a new one.
        source = f"{campaign}:{c['reference']}:{c['refunded_minor']}" if c["refunded_minor"] else f"{campaign}:{c['reference']}"
        base = {"campaign_id": campaign, "reference": c["reference"], "ad_amount": money(take, currency)}

        def failed(reason: str, _base: dict = base, _source: str = source) -> dict:
            return {**_base, "outcome_id": outcome_id("ad_refund_failed", _source), "kind": "ad_refund_failed", "reason": reason}

        provider_ref = c.get("provider_ref")
        if not provider_ref:
            outcomes.append(failed("provider_reference_mismatch"))
            continue
        # What this charge already gave back, VAT share included, as the provider counts it (one minor unit of rounding allowed).
        known = c["refunded_minor"] + c["refunded_minor"] * c["vat_minor"] // c["budget_minor"] + (1 if c["refunded_minor"] else 0)
        try:
            if c["provider"] == "stripe":
                if stripe is None:
                    outcomes.append(failed("provider_error"))
                    continue
                result = await stripe.refund(provider_ref, take + vat_part, "ad-refund-" + source, known_refunded=known)
            else:
                if paystack is None:
                    outcomes.append(failed("provider_error"))
                    continue
                result = await paystack.refund(provider_ref, take + vat_part, "ad-refund-" + source, reference=c["reference"], known_refunded=known, post_by=post_by)
        except (PaystackRefundUnconfirmed, StripeRefundUnconfirmed):
            outcomes.append(failed("refund_unconfirmed"))
            continue
        except (PaystackError, StripeError):
            outcomes.append(failed("provider_refused"))
            continue
        except (PaystackUnavailable, StripeUnavailable):
            outcomes.append(failed("provider_error"))
            continue
        ledger = [{"account": "ad_escrow", "amount": -take}, {"account": "ad_refund", "amount": take + vat_part}]
        out = {**base, "outcome_id": outcome_id("ad_refund_issued", source), "kind": "ad_refund_issued", "provider_ref": str(result.get("id", "")), "ledger": ledger}
        if vat_part:
            out["ad_vat"] = money(vat_part, currency)
            ledger.insert(1, {"account": "vat_payable", "amount": -vat_part})
        outcomes.append(out)
    return outcomes


def _now() -> str:
    return datetime.now(UTC).isoformat().replace("+00:00", "Z")
