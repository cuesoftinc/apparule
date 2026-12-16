"""One wearer's garment out of a picture of several people: an image model redraws the picture with only that person, on a plain white ground.

A group photo (five bridesmaids in five cuts of one lace, a couple in a matching set) is not one garment. Read as it is, the reader mixed the cuts, the
photo's colour came from shadow and skin, and the try-on provider drew the neighbours' gowns as an open robe over a bodysuit with skin blotches. The
reader names the people in the picture and the box of the one it read (`worker.design`); this module asks Gemini's image model on Vertex AI for that
person alone. The picture it answers is read again, gives the garment's colour, and is what the try-on provider is given (`<job>.garment.jpg`).

A picture of one person is never sent here: its pixels stay the seller's own. A failure raises `IsolateError` and the garment fails (a requeue tries
again); the group photo is never used in its place.
"""

from __future__ import annotations

import base64
import io
import logging
import time
from collections.abc import Callable
from dataclasses import dataclass

from .llm import DEFAULT_LOCATION, SEED, Post, endpoint, google_credentials, requests_post

log = logging.getLogger("worker.isolate")

DEFAULT_MODEL = "gemini-3.1-flash-image"
MAX_SIDE = 1536  # the picture sent and the one kept
WAITS = (15.0, 30.0, 60.0)  # seconds between tries on a 429 or 5xx: the image model's per-minute quota is small
RETRY_STATUSES = (408, 429, 500, 502, 503, 504)
MIN_SIDE = 256  # an answer smaller than this is not a usable picture


class IsolateError(RuntimeError):
    """The wearer could not be cut out; the text is plain words."""


def prompt(box: list[int], where: str = "") -> str:
    """What the image model is told: which person to keep (the box and, when the reader gave one, where they stand), and to draw nothing the photo does not show.

    No garment detail goes in: not the caption, not the reader's summary. A caption's words ("one adire offcut") were drawn as a patch the photo never had."""
    who = f" ({where.strip().rstrip('.')})" if where.strip() else ""
    return (
        f"Edit this photo: keep only the one person in the box {box} ([ymin, xmin, ymax, xmax], 0-1000 coordinates){who} and the clothes that person wears "
        "exactly as the photo shows them: the same cloth, print, colour, neckline, straps, sleeves, hem and length. Remove every other person and object and put the person "
        "on a plain white studio background, standing, the whole garment in the frame. Draw nothing that is not visible in the photo: no patch, pattern, trim, "
        "fraying, pocket, button or other detail the photo does not show, and no change to the neckline or any other shape. A part the photo hides, such as the front "
        "of a person photographed from behind, stays plain cloth of the colour that is visible, or stays hidden. Do not change, restyle or redraw the garment."
    )


def _jpeg(data: bytes) -> bytes:
    from PIL import Image

    with Image.open(io.BytesIO(data)) as im:
        im = im.convert("RGB")
        if min(im.size) < MIN_SIDE:
            raise IsolateError("The cut-out picture was too small.")
        im.thumbnail((MAX_SIDE, MAX_SIDE))
        out = io.BytesIO()
        im.save(out, "JPEG", quality=92)
        return out.getvalue()


@dataclass
class GeminiIsolate:
    """`(picture bytes, box, where the person stands) -> JPEG bytes of the one wearer`: Gemini's image model on Vertex AI with the runtime's own service account."""

    model: str = DEFAULT_MODEL
    location: str = DEFAULT_LOCATION
    project: str = ""  # empty: the project of the runtime's credentials
    timeout: float = 120.0
    post: Post = requests_post
    credentials: Callable[[], tuple[str, Callable[[], str]]] = google_credentials
    sleep: Callable[[float], None] = time.sleep
    waits: tuple[float, ...] = WAITS

    def __call__(self, picture: bytes, box: list[int], where: str = "") -> bytes:
        try:
            adc_project, token = self.credentials()
            project = self.project or adc_project
        except Exception as exc:  # noqa: BLE001  no credentials: the garment fails, it is not drawn from the group photo
            raise IsolateError("The picture could not be prepared: no model credentials.") from exc
        if not project:
            raise IsolateError("The picture could not be prepared: no model project.")
        sent = {"inlineData": {"mimeType": "image/jpeg", "data": base64.b64encode(_sent(picture)).decode()}}
        body = {"contents": [{"role": "user", "parts": [sent, {"text": prompt(box, where)}]}], "generationConfig": {"responseModalities": ["IMAGE"], "seed": SEED}}
        url = endpoint(project, self.location, self.model)
        for attempt in range(len(self.waits) + 1):
            try:
                status, data = self.post(url, {"Authorization": f"Bearer {token()}", "Content-Type": "application/json"}, body, self.timeout)
            except (TimeoutError, OSError) as exc:
                status, data = 0, {}
                log.warning("isolate call failed", extra={"error": type(exc).__name__, "attempt": attempt + 1})
            if status == 200:
                try:
                    return _jpeg(self._image(data))
                except IsolateError:
                    raise
                except Exception as exc:  # noqa: BLE001  an answer that is not a picture
                    raise IsolateError("The model answered no usable picture of the garment.") from exc
            if status not in (0, *RETRY_STATUSES) or attempt == len(self.waits):
                break
            log.warning("isolate call answered %s; trying again", status, extra={"attempt": attempt + 1})
            self.sleep(self.waits[attempt])
        raise IsolateError("The one garment could not be cut out of a picture of several people; try again later.")

    @staticmethod
    def _image(data: dict) -> bytes:
        candidate = (data.get("candidates") or [{}])[0]
        for part in (candidate.get("content") or {}).get("parts") or []:
            inline = part.get("inlineData") or {}
            if str(inline.get("mimeType", "")).startswith("image/") and inline.get("data"):
                return base64.b64decode(inline["data"])
        raise IsolateError("The model answered no picture of the garment.")


def _sent(picture: bytes) -> bytes:
    """The picture as a JPEG no larger than MAX_SIDE: what the model is given."""
    from PIL import Image

    with Image.open(io.BytesIO(picture)) as im:
        im = im.convert("RGB")
        im.thumbnail((MAX_SIDE, MAX_SIDE))
        out = io.BytesIO()
        im.save(out, "JPEG", quality=92)
        return out.getvalue()
