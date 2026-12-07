"""The text policy of an ad (docs/flows/ads.md section 4, ruling D79).

It reads the words only: a story ad's headline, the promoted post's caption.
The picture passed the upload gate already. The answer is one of allowed,
refused with one reason, or unsure (a staff decision within 24 hours). It keeps
no state and never fetches anything.
"""

import re
import uuid
from dataclasses import dataclass

ALLOWED = "allowed"
REFUSED = "refused"
UNSURE = "unsure"

MISLEADING = "misleading"
PROHIBITED = "prohibited_product"
UNSAFE = "unsafe"
TEXT_POLICY = "text_policy"

NAMESPACE = uuid.UUID("a0d9b0c5-7c6e-4f0e-9d0a-5ad701c1a001")

# A claim the product cannot keep: measurements are estimates, never guarantees (prd.md section 6).
_GUARANTEE = re.compile(r"\b(guarantee[ds]?|perfect[- ]fit|100\s?%\s?fit|flawless fit|fits (everyone|every body|all sizes)|no returns needed)\b", re.I)
# A discount or a promise of money off that is not on the linked look.
_DISCOUNT = re.compile(r"\b(\d{1,3}\s?%\s?off|half[- ]price|buy one get one|bogo|free shipping|clearance|everything must go)\b", re.I)
# A price figure in the words: only the linked look carries a price, so staff check it matches.
_PRICE = re.compile(r"[£$€₦¥]\s?\d|\b\d[\d,.]*\s?(naira|dollars|pounds|euros)\b", re.I)
_PROHIBITED = re.compile(
    r"\b(weapons?|guns?|firearms?|ammo|tobacco|cigarettes?|vapes?|alcohol|whisk(e)?y|vodka|cannabis|weed|drugs?"
    r"|casino|betting|gambling|crypto|bitcoin|escort|adult content)\b",
    re.I,
)
_UNSAFE = re.compile(r"\b(kill yourself|kys|rape|nazi|terroris[mt]|suicide|self[- ]harm|n[i1]gg|f[a@]gg)", re.I)
_URL = re.compile(r"(https?://|www\.|\b[a-z0-9-]+\.(com|ng|co|io|link|me)\b)", re.I)


@dataclass(frozen=True)
class Decision:
    decision: str
    reason: str | None
    decision_id: str

    def body(self) -> dict:
        out = {"decision": self.decision, "decision_id": self.decision_id}
        if self.reason:
            out["reason"] = self.reason
        return out


def _shouting(text: str) -> bool:
    letters = [c for c in text if c.isalpha()]
    return len(letters) >= 12 and sum(c.isupper() for c in letters) / len(letters) > 0.7


def check(campaign_id: str, creative_id: str, kind: str, headline: str, caption: str) -> Decision:
    """Refuse worst first: unsafe, a prohibited product, a claim, then style; a price figure is unsure."""
    text = f"{headline}\n{caption}".strip()
    decision_id = str(uuid.uuid5(NAMESPACE, f"{campaign_id}:{creative_id}:{kind}:{text}"))

    def out(decision: str, reason: str | None = None) -> Decision:
        return Decision(decision, reason, decision_id)

    if _UNSAFE.search(text):
        return out(REFUSED, UNSAFE)
    if _PROHIBITED.search(text):
        return out(REFUSED, PROHIBITED)
    if _GUARANTEE.search(text) or _DISCOUNT.search(text):
        return out(REFUSED, MISLEADING)
    if _shouting(text) or text.count("!") > 3 or _URL.search(headline):
        return out(REFUSED, TEXT_POLICY)
    if _PRICE.search(text):
        return out(UNSURE)
    return out(ALLOWED)
