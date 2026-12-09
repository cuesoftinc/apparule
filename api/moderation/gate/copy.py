"""What people read when an upload is refused (docs/flows/upload-gate.md).

Plain words, one sentence of what happened and one of what to do. A safety
refusal never names the category it tripped, and says it the same way every
time.
"""

NOT_FASHION = "This doesn't look like a fashion {noun}. Apparule is for clothes, shoes, bags, jewellery, fabrics, hair and makeup looks, sketches and shows. Try another {noun}."
UNSURE = "We couldn't tell if this is a fashion {noun}. You can ask our team to take a look."
UNSAFE = "This {noun} can't be shared on Apparule. It may show nudity, violence or hateful symbols."
# A measurement photo is never shared, so its refusal says what to do instead.
CAPTURE_UNSAFE = "This photo can't be used for measuring. It may show nudity, violence or hateful symbols. Retake it in fitted clothes."


def message_for(outcome: str, media: str, kind: str = "") -> str | None:
    if kind == "capture" and outcome == "refused_unsafe":
        return CAPTURE_UNSAFE
    template = {"refused_not_fashion": NOT_FASHION, "refused_unsure": UNSURE, "refused_unsafe": UNSAFE}.get(outcome)
    return template.format(noun="video" if media == "video" else "photo") if template else None
