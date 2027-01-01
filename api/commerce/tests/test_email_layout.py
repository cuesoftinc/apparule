"""The Apparule email layout api/common owns (contract/email): this service must draw every fixture exactly as api/common's
Go package does, so the two cannot drift. golden/ is written by `make email-golden` and never by this service."""

import json

import pytest

from notify import composer
from notify.layout import Layout, _parse, _render
from notify.money import Money
from tests.conftest import CONTRACT_DIR

FOLDER = CONTRACT_DIR / "email"
FIXTURES = {f["id"]: f["slots"] for f in json.loads((FOLDER / "fixtures.json").read_text(encoding="utf-8"))["fixtures"]}
LAYOUT = Layout(CONTRACT_DIR)
COMPOSER = composer(str(CONTRACT_DIR), "https://apparule.com")

REF = "7a8b9c0d-1e2f-4a3b-8c4d-5e6f7a8b9c0d"
NGN = {"amount": 4500000, "currency": "NGN"}


def _msg(kind: str, text: str, ref_kind: str, ref_id: str, money: dict | None = None, name: str = "Tolu") -> dict:
    msg = {"notification_id": "n1", "kind": kind, "text": text, "ref": {"kind": ref_kind, "id": ref_id}, "recipient": {"display_name": name}}
    if money:
        msg["money"] = money
    return msg


# The notification behind each fixture this service owns; the fixtures api/common owns are common-*.
COMMERCE = {
    "commerce-new-quote": _msg("quote", "@adaeze.designs sent you a quote", "request", REF, NGN),
    "commerce-payment-received": _msg("status_change", "Payment received for order #1042", "request", REF, NGN),
    "commerce-order-funded": _msg("status_change", "Order #1042 is funded — start work", "request", REF, NGN),
    "commerce-order-refunded": _msg("status_change", "Order #1042 was refunded", "request", REF, NGN),
    "commerce-order-part-refunded": _msg("status_change", "Part of your payment for order #1042 was refunded", "request", REF, {"amount": 4250, "currency": "GBP"}),
    "commerce-payout-released": _msg("payout", "Payout released for order #1042", "request", REF, {"amount": 4050000, "currency": "NGN"}),
    "commerce-payouts-on": _msg("payout_ready", "Payouts are on. Your earnings will now be paid to your Stripe account.", "account", "1e2d3c4b-5a69-4788-9a0b-c1d2e3f4a5b6"),
    "commerce-ad-refund": _msg(
        "ad_ended", "$12.50 of unspent budget was refunded for Lace", "campaign", "c0ffee00-1e2f-4a3b-8c4d-5e6f7a8b9c0d", {"amount": 1250, "currency": "USD"}
    ),
}


@pytest.mark.parametrize("fixture_id", FIXTURES)
def test_every_fixture_renders_the_golden_the_go_package_wrote(fixture_id):
    html, text = LAYOUT.render(FIXTURES[fixture_id])
    assert html == (FOLDER / "golden" / f"{fixture_id}.html").read_text(encoding="utf-8")
    assert text == (FOLDER / "golden" / f"{fixture_id}.txt").read_text(encoding="utf-8")


def test_the_golden_folder_holds_only_fixtures():
    names = {p.name for p in (FOLDER / "golden").iterdir()}
    assert names == {f"{i}.{ext}" for i in FIXTURES for ext in ("html", "txt")}


@pytest.mark.parametrize("fixture_id", COMMERCE)
def test_each_notification_composes_into_its_fixture(fixture_id):
    assert COMPOSER.slots(COMMERCE[fixture_id]) == FIXTURES[fixture_id]


def test_every_commerce_fixture_has_a_notification_and_the_other_way_round():
    assert {i for i in FIXTURES if i.startswith("commerce-")} == set(COMMERCE)
    assert {i for i in FIXTURES if not i.startswith(("commerce-", "common-"))} == set()


def test_compose_returns_the_subject_the_html_and_the_text():
    subject, html, text = COMPOSER.compose(COMMERCE["commerce-payment-received"])
    assert subject == "Order update"
    assert "Payment received for order #1042" in html and "Payment received for order #1042" in text
    assert "Amount: ₦45,000" in text and "View Order: https://apparule.com/dashboard/orders/" + REF in text


def test_a_notification_without_a_name_money_or_reference_still_composes():
    slots = COMPOSER.slots({"kind": "payout_ready", "text": "Payouts are on.", "recipient": {}})
    assert slots["paragraphs"] == ["Your payout account is ready."]
    assert "rows" not in slots and "button" not in slots


def test_an_unknown_kind_composes_a_generic_account_email():
    slots = COMPOSER.slots(_msg("something_new", "Something happened", "thing", "x"))
    assert slots["eyebrow"] == "Account Update" and "button" not in slots and slots["reason"].endswith("your Apparule account.")
    assert COMPOSER.compose(_msg("something_new", "Something happened", "thing", "x"))[0] == "Apparule"


def test_the_button_follows_the_web_url_of_the_deployment():
    sandbox = composer(str(CONTRACT_DIR), "https://apparule.cuesoft.io/")
    assert sandbox.slots(COMMERCE["commerce-order-funded"])["button"]["href"] == f"https://apparule.cuesoft.io/dashboard/orders/{REF}"


def test_values_are_escaped_in_the_html_and_not_in_the_text():
    html, text = LAYOUT.render(
        {"title": 'A "t" & <b>', "headline": "<img src=x onerror=1>", "paragraphs": ["it's <i>"], "button": {"label": "Go", "href": "https://apparule.com/?a=1&b=2"}}
    )
    assert "<img src=x" not in html and "<i>" not in html
    for want in ("&lt;img src=x onerror=1&gt;", "it&#39;s &lt;i&gt;", "?a=1&amp;b=2", "A &quot;t&quot; &amp; &lt;b&gt;"):
        assert want in html
    assert "<img src=x onerror=1>" in text and "?a=1&b=2" in text


@pytest.mark.parametrize(
    "slots",
    [
        {"headline": "H"},
        {"title": "T"},
        {"title": "T", "headline": "H", "code": {}},
        {"title": "T", "headline": "H", "button": {"label": "Go", "href": "javascript:alert(1)"}},
        {"title": "T", "headline": "H", "button": {"label": "Go"}},
        {"title": "T", "headline": "H", "button": {"href": "https://apparule.com"}},
    ],
)
def test_the_layout_refuses_what_it_cannot_draw(slots):
    with pytest.raises(ValueError):
        LAYOUT.render(slots)


def test_the_mustache_subset_matches_the_go_engines_cases():
    data = {"a": "<", "o": {"k": "v"}, "l": ["x", "y", "z"], "e": [], "s": "str", "blank": "", "q": "\"'&"}
    cases = [
        ("{{a}}|{{{a}}}", "&lt;|<"),
        ("[{{nope}}][{{a.b.c}}]", "[][]"),
        ("{{o.k}}", "v"),
        ("{{#l}}{{^_first}},{{/_first}}{{.}}{{#_last}}.{{/_last}}{{/l}}", "x,y,z."),
        ("{{#e}}no{{/e}}{{^e}}yes{{/e}}", "yes"),
        ("{{#s}}<{{.}}>{{/s}}", "<str>"),
        ("{{#o}}{{k}}{{a}}{{/o}}", "v&lt;"),
        ("{{^blank}}empty{{/blank}}", "empty"),
        ("{{q}}", "&quot;&#39;&amp;"),
    ]
    for template, want in cases:
        out: list[str] = []
        _render(_parse(template), [(data, {})], True, out)
        assert "".join(out) == want, template
    for bad in ("{{#a}}", "{{/a}}", "{{#a}}{{/b}}"):
        with pytest.raises(ValueError):
            _parse(bad)


def test_money_formats_every_case_of_the_shared_golden_table():
    golden = json.loads((CONTRACT_DIR / "currency" / "golden.json").read_text(encoding="utf-8"))["format"]
    money = Money(CONTRACT_DIR)
    assert len(golden) > 300
    for case in golden:
        assert money.format(case["minor"], case["currency"], case["disambiguate"]) == case["want"], case


def test_the_terms_notice_is_mailed_in_its_own_words_only():
    for lang in ("en", "fr", "pt", "sw", "ar"):
        slots = COMPOSER.slots({"kind": "terms_update", "text": "First sentence.", "recipient": {"display_name": "Ada", "language": lang}})
        assert len(slots["paragraphs"]) == 1 and "Ada" not in slots["paragraphs"][0] and "mail." not in slots["paragraphs"][0]
        assert slots["title"] == slots["title"].rstrip(".") and "2027" in slots["title"]
        assert slots["button"]["href"] == "https://terms.cuesoft.io/apparule/"
