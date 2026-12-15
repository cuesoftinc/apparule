"""flows/ads.md §7: the money invariant holds across charge, spend and refund,
and a replayed or duplicated spend batch never spends past the budget."""

import asyncio

from hypothesis import given, settings
from hypothesis import strategies as st

from payments import ads, settle
from tests.test_ads_money import _batch, _charge, _refund_request, _stripe

counts = st.integers(min_value=0, max_value=50_000_000)
prices = st.integers(min_value=0, max_value=5_000)
budgets = st.integers(min_value=1_000, max_value=10_000_000)


def _same(a: dict, b: dict) -> bool:
    return {k: v for k, v in a.items() if k != "as_of"} == {k: v for k, v in b.items() if k != "as_of"}


@settings(deadline=None)
@given(feed=counts, story=counts, feed_cpm=prices, story_cpm=prices, budget=budgets)
def test_spend_never_passes_the_budget_and_a_replay_changes_nothing(feed, story, feed_cpm, story_cpm, budget):
    batch = _batch(feed=feed, story=story, budget=budget, cpm={"feed": feed_cpm, "story": story_cpm})
    first = ads.spend(batch)
    assert 0 <= first["spent"]["total"]["amount"] <= budget
    assert first["spent"]["total"]["amount"] == first["spent"]["feed"] + first["spent"]["story"]
    assert _same(first, ads.spend(dict(batch)))  # the duplicated batch decides the same state
    assert (first["state"] == "budget_used") == (first["spent"]["total"]["amount"] >= budget)
    # impressions are cumulative: a later batch never spends less than an earlier one
    later = ads.spend(_batch(feed=feed + 1_000, story=story, budget=budget, cpm={"feed": feed_cpm, "story": story_cpm}))
    assert later["spent"]["total"]["amount"] >= first["spent"]["total"]["amount"]


@settings(deadline=None, max_examples=60)
@given(
    budget=st.integers(min_value=10_000, max_value=5_000_000),
    top_up=st.integers(min_value=0, max_value=2_000_000),
    feed=st.integers(min_value=0, max_value=40_000_000),
    vat_bp=st.sampled_from([0, 500, 750, 2000]),
)
def test_what_was_charged_is_spent_or_refunded_and_never_both(budget, top_up, feed, vat_bp):
    charged = []
    for n, amount in enumerate([budget, top_up], start=1):
        if amount == 0:
            continue
        vat = amount * vat_bp // 10_000
        out = settle.decide(
            _charge(
                payment={"amount": amount, "currency": "USD"},
                vat={"amount": vat, "currency": "USD"},
                reference=f"adc_a_{n}",
                payload={"amount": amount + vat, "reference": f"adc_a_{n}"},
            ),
            1000,
        )
        assert sum(line["amount"] for line in out["ledger"]) == 0
        charged.append({"reference": f"adc_a_{n}", "provider": "stripe", "provider_ref": f"pi_{n}", "budget_minor": amount, "vat_minor": vat, "refunded_minor": 0})
    paid = sum(c["budget_minor"] for c in charged)
    request = _refund_request(charged, feed=feed)
    spent = ads.recognised(request, paid)[0]
    outcomes = asyncio.run(ads.refund(request, None, _stripe([])))
    refunded = sum(o["ad_amount"]["amount"] for o in outcomes)
    assert refunded + spent == paid
    for o in outcomes:
        assert sum(line["amount"] for line in o["ledger"]) == 0
    for c in charged:
        mine = sum(o.get("ad_vat", {}).get("amount", 0) for o in outcomes if o["reference"] == c["reference"])
        assert 0 <= mine <= c["vat_minor"]
