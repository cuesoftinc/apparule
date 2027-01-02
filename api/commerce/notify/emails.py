"""One designed email from one notification: the notification's own line is the headline, and the layout (layout.py) draws
everything else. The subject stays the notification's title, so inboxes group an email with its push. Every word is the
catalog's (notify/i18n.py) in the recipient's language, English when the message names none."""

from pathlib import Path

from notify import i18n
from notify.layout import Layout
from notify.money import Money

# The button: the page the notification's reference opens, by notification kind first and reference kind second.
BUTTONS = {
    "quote": ("quote", "/dashboard/orders/{id}"),
    "request": ("request", "/dashboard/orders/{id}"),
    "campaign": ("campaign", "/dashboard/ads/{id}"),
    "account": ("account", "/dashboard/earnings"),
}
# Kinds with their own eyebrow, lede and footer reason in the catalog; any other kind reads the default.
OWN_WORDS = {"quote", "status_change", "payout", "payout_ready", "ad_ended"}


TERMS_URL = "https://terms.cuesoft.io/apparule/"


class Composer:
    """Turns a notifications.created message into the subject, the HTML part and the plain-text part of its email."""

    def __init__(self, contract_dir: str | Path, web_url: str, subjects: set[str]):
        self._layout = Layout(contract_dir)
        self._money = Money(contract_dir)
        self._catalog = i18n.Catalog(contract_dir)
        self._web_url = web_url.rstrip("/")
        self._subjects = subjects

    def subject(self, kind: str, lang: str | None) -> str:
        """The push title of a kind, or "Apparule" for a kind with none."""
        return self._catalog.t(lang, f"push.title.{kind if kind in self._subjects else 'default'}")

    def summary(self, kind: str, lang: str | None, n: int) -> str:
        """The "N new likes" push that closes a window of social notifications."""
        return self._catalog.tn(lang, f"push.summary.{kind}", n)

    def slots(self, msg: dict) -> dict:
        kind = msg["kind"]
        recipient = msg["recipient"]
        lang = i18n.of(recipient.get("language"))
        t = self._catalog.t
        name = recipient.get("display_name", "")
        own = kind if kind in OWN_WORDS else "default"
        lede = t(lang, f"mail.lede.{own}")
        text = msg.get("text", "")
        out: dict = {
            "title": self.subject(kind, lang),
            "preheader": text,
            "eyebrow": t(lang, f"mail.eyebrow.{own}"),
            "headline": text,
            "paragraphs": [t(lang, "mail.hi", name=name, lede=lede) if name else lede[0].upper() + lede[1:]],
        }
        if kind == "terms_update":  # a legal notice: its own words only, no greeting
            out["paragraphs"] = [t(lang, "mail.terms_update_body")]
            out["button"] = {"label": t(lang, "n.terms_update_link"), "href": TERMS_URL}
        if msg.get("money"):
            out["rows"] = [{"label": t(lang, "mail.amount"), "value": self._money.format(msg["money"]["amount"], msg["money"]["currency"])}]
        ref = msg.get("ref") or {}
        button, path = BUTTONS.get(kind) or BUTTONS.get(ref.get("kind"), (None, None))
        if button and ref.get("id"):
            out["button"] = {"label": t(lang, f"mail.button.{button}"), "href": self._web_url + path.format(id=ref["id"])}
        out["reason"] = t(lang, f"mail.reason.{own}")
        if lang != i18n.DEFAULT:
            out["lang"], out["dir"] = lang, i18n.direction(lang)
            out["footer"] = {
                "privacy": t(lang, "mail.footer.privacy"),
                "terms": t(lang, "mail.footer.terms"),
                "questions": t(lang, "mail.footer.questions"),
            }
        return out

    def compose(self, msg: dict) -> tuple[str, str, str]:
        slots = self.slots(msg)
        html, text = self._layout.render(slots)
        return slots["title"], html, text
