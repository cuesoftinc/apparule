"""Push titles, summaries and emails are written in the recipient's language from the catalog api/common owns
(contract/i18n/messages.json); English stays exactly what it was."""

import copy

import pytest

from notify import Notifier, composer, i18n
from notify.layout import Layout
from tests.conftest import CONTRACT_DIR, example

COMPOSER = composer(str(CONTRACT_DIR), "https://apparule.com")
CATALOG = i18n.Catalog(CONTRACT_DIR)
LAYOUT = Layout(CONTRACT_DIR)


class FakeFCM:
    def __init__(self):
        self.sent: list[dict] = []

    async def send(self, tokens, title=None, body=None, data=None):
        self.sent.append({"title": title, "body": body})
        return len(tokens)

    async def aclose(self):
        pass


class FakeBrevo:
    def __init__(self):
        self.sent: list[tuple] = []

    async def send(self, to_email, to_name, subject, text, html):
        self.sent.append((subject, text, html))
        return True


def _msg(language: str | None, **changes) -> dict:
    msg = copy.deepcopy(example("notifications.created")["data"])
    msg.update(changes)
    msg["recipient"]["email"] = "tolu@example.com"
    if language:
        msg["recipient"]["language"] = language
    return msg


@pytest.mark.parametrize(
    ("lang", "title", "eyebrow", "button"),
    [
        ("fr", "Nouveau devis", "Nouveau devis", "Voir le devis"),
        ("pt", "Novo orçamento", "Novo orçamento", "Ver orçamento"),
        ("sw", "Nukuu mpya", "Nukuu Mpya", "Tazama Nukuu"),
        ("ar", "عرض سعر جديد", "عرض سعر جديد", "عرض عرض السعر"),
        ("en", "New quote", "New Quote", "View Quote"),
        (None, "New quote", "New Quote", "View Quote"),
        ("de", "New quote", "New Quote", "View Quote"),
    ],
)
async def test_push_title_and_email_follow_the_recipients_language(lang, title, eyebrow, button):
    fcm, brevo = FakeFCM(), FakeBrevo()
    await Notifier(fcm, brevo, COMPOSER).deliver(_msg(lang))
    assert fcm.sent[0]["title"] == title
    [(subject, text, html)] = brevo.sent
    assert subject == title
    slots = COMPOSER.slots(_msg(lang))
    assert slots["eyebrow"] == eyebrow and slots["button"]["label"] == button
    assert button in text and "https://apparule.com/dashboard/orders/" in html


def test_a_right_to_left_email_says_so_and_english_carries_no_extra_slots():
    ar = COMPOSER.slots(_msg("ar"))
    assert (ar["lang"], ar["dir"]) == ("ar", "rtl") and ar["footer"]["privacy"] == "الخصوصية"
    html, text = LAYOUT.render(ar)
    assert '<html lang="ar" dir="rtl"' in html and "الخصوصية" in html and "Privacy" not in text
    en = COMPOSER.slots(_msg("en"))
    assert not {"lang", "dir", "footer"} & set(en)
    assert '<html lang="en" dir="ltr"' in LAYOUT.render(en)[0]


async def test_a_summary_push_is_written_in_the_language_of_the_window():
    fcm = FakeFCM()
    notifier = Notifier(fcm, None, COMPOSER, window_seconds=300)
    for n in range(3):
        msg = _msg("fr", kind="follow", ref={"kind": "account", "id": "a1"}, notification_id=f"f-{n}")
        msg.pop("money")
        await notifier.deliver(msg)
    assert [s["title"] for s in fcm.sent] == ["Nouvel abonné"]  # the first goes at once
    await notifier.flush_due(force=True)
    assert fcm.sent[-1] == {"title": "Nouvel abonné", "body": "2 nouveaux abonnés"}


def test_the_plural_forms_follow_cldr():
    assert [i18n.plural("fr", n) for n in (0, 1, 2)] == ["one", "one", "other"]
    assert [i18n.plural("pt", n) for n in (0, 1, 2)] == ["one", "one", "other"]
    assert [i18n.plural("sw", n) for n in (0, 1, 2)] == ["other", "one", "other"]
    assert [i18n.plural("en", n) for n in (0, 1, 2)] == ["other", "one", "other"]
    assert [i18n.plural("ar", n) for n in (0, 1, 2, 3, 10, 11, 99, 100, 103, 111)] == [
        "other",
        "one",
        "two",
        "few",
        "few",
        "many",
        "many",
        "other",
        "few",
        "many",
    ]
    assert CATALOG.tn("ar", "push.summary.like", 2) == "إعجابان جديدان"
    assert CATALOG.tn("fr", "push.summary.like", 0) == "0 nouveau j’aime"
    assert CATALOG.tn("en", "push.summary.like", 3) == "3 new likes"


def test_every_key_the_composer_names_is_in_the_catalog_in_all_five_languages():
    kinds = ["quote", "status_change", "payout", "payout_ready", "ad_ended", "default"]
    keys = [f"mail.{part}.{kind}" for part in ("eyebrow", "lede", "reason") for kind in kinds]
    keys += [f"mail.button.{b}" for b in ("quote", "request", "campaign", "account")]
    keys += [f"push.title.{k}" for k in ("quote", "status_change", "payout", "payout_ready", "like", "follow", "comment", "default")]
    keys += ["mail.amount", "mail.hi", "mail.footer.privacy", "mail.footer.terms", "mail.footer.questions"]
    for key in keys:
        assert CATALOG.has(key), key
        for lang in i18n.LANGUAGES:
            assert CATALOG.t(lang, key).strip() and CATALOG.t(lang, key) != key, (key, lang)
