import pytest
from fastapi.testclient import TestClient

from app.main import app
from gate import ad_policy

REASONS = {"misleading", "prohibited_product", "unsafe", "text_policy"}


def check(headline="", caption="", kind="story_ad"):
    return ad_policy.check("c1", "k1", kind, headline, caption)


@pytest.mark.parametrize(
    "headline",
    ["New season, made to measure", "Wine red aso oke", "Ankara two-piece, ready in two weeks", ""],
)
def test_ordinary_fashion_copy_is_allowed(headline):
    got = check(headline)
    assert got.decision == "allowed" and got.reason is None


@pytest.mark.parametrize(
    "headline, caption, reason",
    [
        ("Guaranteed perfect fit", "", "misleading"),
        ("Tailored for you", "A 100% fit for everyone, guaranteed", "misleading"),
        ("50% off every gown", "", "misleading"),
        ("Free shipping this week", "", "misleading"),
        ("Vape cases and clutch bags", "", "prohibited_product"),
        ("Alcohol-free launch party dress", "", "prohibited_product"),
        ("kys", "", "unsafe"),
        ("BUY NOW BUY NOW BUY NOW", "", "text_policy"),
        ("Look!!!!", "", "text_policy"),
        ("Shop at www.example.com", "", "text_policy"),
    ],
)
def test_refusals_carry_one_reason(headline, caption, reason):
    got = check(headline, caption)
    assert got.decision == "refused" and got.reason == reason and reason in REASONS


def test_a_price_in_the_words_is_for_staff():
    got = check("Aso oke from ₦45,000")
    assert got.decision == "unsure" and got.reason is None


def test_the_worst_reason_wins_and_the_caption_is_read():
    assert check("Guaranteed fit", "kys").reason == "unsafe"
    assert check("Calm headline", "Guaranteed to fit you").reason == "misleading"


def test_the_decision_id_is_stable_per_text():
    assert check("A").decision_id == check("A").decision_id
    assert check("A").decision_id != check("B").decision_id


@pytest.fixture
def client():
    with TestClient(app) as c:
        yield c


def test_ad_policy_over_http(client):
    ok = client.post("/v1/ad-policy", json={"campaign_id": "c1", "creative_id": "k1", "kind": "story_ad", "headline": "New season"})
    assert ok.status_code == 200 and ok.json()["decision"] == "allowed" and "reason" not in ok.json()
    no = client.post("/v1/ad-policy", json={"campaign_id": "c1", "creative_id": "k1", "kind": "promoted_post", "caption": "Guaranteed fit"})
    assert no.json()["decision"] == "refused" and no.json()["reason"] == "misleading" and no.json()["decision_id"]
    assert client.post("/v1/ad-policy", json={"campaign_id": "c1", "creative_id": "k1", "kind": "banner"}).status_code == 422
