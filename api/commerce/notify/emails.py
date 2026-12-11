"""One designed email from one notification: the notification's own line is the headline, and the layout (layout.py) draws
everything else. The subject stays the notification's title, so inboxes group an email with its push."""

from pathlib import Path

from notify.layout import Layout
from notify.money import Money

# The small label over the headline: interface chrome, so Title Case.
EYEBROWS = {
    "quote": "New Quote",
    "status_change": "Order Update",
    "payout": "Payout Released",
    "payout_ready": "Payouts Are On",
    "ad_ended": "Ad Update",
}
# What the message says about the recipient's own account.
LEDES = {
    "quote": "a designer sent you a quote. Open it to review.",
    "status_change": "here is the latest on your order.",
    "payout": "here is an update on your payout.",
    "payout_ready": "your payout account is ready.",
    "ad_ended": "your ad has ended.",
}
REASONS = {
    "quote": "You get this email because a designer sent you a quote on Apparule.",
    "status_change": "You get this email because it is about money on your Apparule order.",
    "payout": "You get this email because it is about a payout on your Apparule account.",
    "payout_ready": "You get this email because payouts were turned on for your Apparule account.",
    "ad_ended": "You get this email because it is about the budget of your Apparule ad.",
}
DEFAULT_REASON = "You get this email because it is about your Apparule account."
# The button: the page the notification's reference opens, by notification kind first and reference kind second.
BUTTONS = {
    "quote": ("View Quote", "/dashboard/orders/{id}"),
    "request": ("View Order", "/dashboard/orders/{id}"),
    "campaign": ("View Ad", "/dashboard/ads/{id}"),
    "account": ("View Earnings", "/dashboard/earnings"),
}


class Composer:
    """Turns a notifications.created message into the subject, the HTML part and the plain-text part of its email."""

    def __init__(self, contract_dir: str | Path, web_url: str, subjects: dict[str, str], fallback_subject: str):
        self._layout = Layout(contract_dir)
        self._money = Money(contract_dir)
        self._web_url = web_url.rstrip("/")
        self._subjects = subjects
        self._fallback = fallback_subject

    def slots(self, msg: dict) -> dict:
        kind = msg["kind"]
        name = msg["recipient"].get("display_name", "")
        lede = LEDES.get(kind, "here is an update on your account.")
        text = msg.get("text", "")
        out: dict = {
            "title": self._subjects.get(kind, self._fallback),
            "preheader": text,
            "eyebrow": EYEBROWS.get(kind, "Account Update"),
            "headline": text,
            "paragraphs": [f"Hi {name}, {lede}" if name else lede[0].upper() + lede[1:]],
        }
        if msg.get("money"):
            out["rows"] = [{"label": "Amount", "value": self._money.format(msg["money"]["amount"], msg["money"]["currency"])}]
        ref = msg.get("ref") or {}
        label, path = BUTTONS.get(kind) or BUTTONS.get(ref.get("kind"), (None, None))
        if label and ref.get("id"):
            out["button"] = {"label": label, "href": self._web_url + path.format(id=ref["id"])}
        out["reason"] = REASONS.get(kind, DEFAULT_REASON)
        return out

    def compose(self, msg: dict) -> tuple[str, str, str]:
        slots = self.slots(msg)
        html, text = self._layout.render(slots)
        return slots["title"], html, text
