"""Photo-realistic Try On (R59): a diffusion virtual try-on puts the post's garment on the shopper.

The model sits behind `Provider`; the default is FASHN `tryon-v1.6` (hosted, commercial licence, $0.075 per image, see ASSET-LICENSES.md).
The open models (CatVTON, IDM-VTON, OOTDiffusion) are non-commercial, so none runs here. Everything else in this module is local:
the garment picture sent to the provider (the post photo with background and skin removed, recoloured for a colour switch),
the body portrait used when the shopper has no photo of themselves, and the job handler.
"""

from __future__ import annotations

import base64
import colorsys
import io
import json
import re
import time
import urllib.error
import urllib.request
from collections.abc import Callable
from typing import Protocol

import numpy as np
from PIL import Image

CATEGORIES = ("auto", "tops", "bottoms", "one-pieces")
# The FASHN inputs a picture may set beside its category. segmentation_free False makes FASHN remove what the person wears
# first, so a long trouser leg does not stay under a pair of shorts.
PROVIDER_OPTIONS = ("segmentation_free",)
FASHN_URL = "https://api.fashn.ai/v1"
FASHN_COST_USD = 0.075  # one credit per output image
USER_AGENT = "apparule-tryon/1"


class RenderError(RuntimeError):
    """The provider could not make the picture; the message is safe to show as a reason."""


# The reason sent when the provider's balance is empty: a stable code the apps turn into words, never retried (the money has to be added first).
OUT_OF_CREDITS = "render_provider_out_of_credits"
LOW_CREDITS = 50  # the daily balance check warns below this many credits


class OutOfCredits(RenderError):
    """FASHN answered 429 with `{"error": "OutOfCredits"}`: not a rate limit, nothing improves by asking again."""

    def __init__(self) -> None:
        super().__init__(OUT_OF_CREDITS)


# The eight skin tones, light to deep (sRGB of each tone's skin albedo, as the apps draw them), and the hair and head wrap colours.
SKIN_HEX = {
    "very_light": "#ebc5b0",
    "light": "#d2ab94",
    "light_medium": "#b99279",
    "medium": "#9c765c",
    "medium_deep": "#825e44",
    "deep": "#68462e",
    "very_deep": "#51331d",
    "ebony": "#3e2310",
}
HAIR_HEX = {"black": "#14100e", "dark_brown": "#2e1e16", "brown": "#4e3422", "auburn": "#68301c", "burgundy": "#4a1622", "blonde": "#b08852", "grey": "#969492", "white": "#dedcd6"}
WRAP_HEX = {"ivory": "#d6cec0", "black": "#222123", "navy": "#263252", "sage": "#84947c", "terracotta": "#b0624c", "dusty_rose": "#c49290"}
WRAPS = ("hijab", "head_wrap")
BIG_HAIR = ("afro", "twists", "locs", "braids")


class Provider(Protocol):
    name: str
    cost_usd: float

    def render(self, person: bytes, garment: bytes, category: str = "auto", hints: dict | None = None, options: dict | None = None) -> bytes:
        """JPEG or PNG bytes of the person wearing the garment.

        `hints` says who the person is when the person picture is a drawn body, not a photo: {sex: 'woman'|'man', skin_tone, hair, hair_colour}.
        A provider that takes a prompt turns it into text (see `PromptProvider`); one that works from the pictures alone ignores it.
        `options` are the picture's own provider settings (`PROVIDER_OPTIONS`); a provider ignores those it does not have."""

    def stand_in(self, body: bytes, prompt: str) -> bytes:
        """A photograph of a real person standing as the drawn `body` does, with its build, described by `prompt` (`stand_in_prompt`): the person a
        shopper with no photo of their own is dressed on, so the Try On picture is photo-real and never a drawn mannequin."""


def out_of_credits(body: bytes) -> bool:
    """Whether a provider error body says the balance is empty."""
    try:
        answer = json.loads(body)
    except ValueError:
        return False
    return isinstance(answer, dict) and answer.get("error") == "OutOfCredits"


def _data_uri(b: bytes) -> str:
    im = Image.open(io.BytesIO(b))
    mime = "image/png" if im.format == "PNG" else "image/jpeg"
    return f"data:{mime};base64,{base64.b64encode(b).decode()}"


class FashnProvider:
    """FASHN try-on API: POST /run, then poll /status/<id> until it completes (about 8 s in the default mode)."""

    name = "fashn-tryon-v1.6"
    cost_usd = FASHN_COST_USD

    def __init__(
        self,
        api_key: str,
        mode: str = "quality",
        timeout: float = 120.0,
        http: Callable[..., dict] | None = None,
        fetch: Callable[[str], bytes] | None = None,
        sleep: Callable[[float], None] = time.sleep,
    ):
        self._key, self._mode, self._timeout = api_key, mode, timeout
        self._http, self._fetch, self._sleep = http or self._call, fetch or self._download, sleep

    def _call(self, method: str, path: str, body: dict | None = None) -> dict:
        req = urllib.request.Request(
            FASHN_URL + path, json.dumps(body).encode() if body is not None else None, {"Authorization": f"Bearer {self._key}", "Content-Type": "application/json"}, method=method
        )
        try:
            with urllib.request.urlopen(req, timeout=60) as r:  # noqa: S310
                return json.loads(r.read())
        except urllib.error.HTTPError as exc:
            # FASHN answers an empty balance with HTTP 429 and {"error": "OutOfCredits"}, the status of a rate limit: only the body tells them apart.
            if out_of_credits(exc.read(4096)):
                raise OutOfCredits() from None
            raise

    def credits(self) -> int:
        """The balance in credits (GET /credits answers {"credits": {"total", "subscription", "on_demand"}}; one credit is one picture)."""
        total = (self._http("GET", "/credits").get("credits") or {}).get("total")
        if isinstance(total, bool) or not isinstance(total, (int, float)):
            raise RenderError("provider answered with no credit balance")
        return int(total)

    @staticmethod
    def _download(url: str) -> bytes:
        if not url.startswith("https://"):
            raise RenderError("provider answered with a non-https picture url")
        # The output host (a Cloudflare edge) refuses urllib's default agent with 403 (error 1010), which failed every render.
        with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": USER_AGENT}), timeout=60) as r:  # noqa: S310
            return r.read(20 << 20)

    def render(self, person: bytes, garment: bytes, category: str = "auto", hints: dict | None = None, options: dict | None = None) -> bytes:
        # FASHN try-on is image-conditioned and takes no prompt: `hints` is ignored on purpose. The person's identity (skin tone, build) comes from the
        # person picture, which for a no-photo render is the photographed stand-in of the shopper's body (`stand_in`).
        if category not in CATEGORIES:
            raise ValueError(category)
        extra = {k: v for k, v in (options or {}).items() if k in PROVIDER_OPTIONS}
        inputs = {"model_image": _data_uri(person), "garment_image": _data_uri(garment), "category": category, "mode": self._mode, "num_samples": 1, **extra}
        return self._run("tryon-v1.6", inputs)

    def stand_in(self, body: bytes, prompt: str) -> bytes:
        # FASHN model-create: the drawn body is the reference for pose and build, the prompt says who stands there. Fast mode at 1k is one credit
        # (https://docs.fashn.ai/api-reference/model-create); the handler keeps the picture, so a body is photographed once, not once per look.
        inputs = {"prompt": prompt, "image_reference": _data_uri(body), "generation_mode": "fast", "resolution": "1k", "output_format": "png", "num_images": 1}
        return self._run("model-create", inputs)

    def _run(self, model: str, inputs: dict) -> bytes:
        """POST /run, then poll /status until the picture is made; its bytes."""
        started = self._http("POST", "/run", {"model_name": model, "inputs": inputs})
        job = started.get("id")
        if not job:
            raise RenderError("provider did not accept the job")
        deadline = time.monotonic() + self._timeout
        while time.monotonic() < deadline:
            st = self._http("GET", f"/status/{job}")
            if st.get("status") == "completed" and st.get("output"):
                return self._fetch(st["output"][0])
            if st.get("status") == "failed":
                raise RenderError("provider could not render this look")
            self._sleep(2.0)
        raise RenderError("provider timed out")


SKIN_WORDS = {
    "very_light": "very light-skinned",
    "light": "light-skinned",
    "light_medium": "light-medium-skinned",
    "medium": "medium-skinned",
    "medium_deep": "medium-deep-skinned",
    "deep": "deep-skinned",
    "very_deep": "very deep-skinned",
    "ebony": "ebony-skinned",
}


def _words(identifier: str) -> str:
    return identifier.replace("_", " ")


def _article(word: str) -> str:
    return "an" if word[:1].lower() in ("a", "e", "i", "o", "u") else "a"


STAND_IN_VERSION = "1"  # a change to `stand_in_prompt` or the stand-in settings: bodies are photographed again


def stand_in_prompt(hints: dict) -> str:
    """What FASHN model-create is asked for when a shopper has no photo: a real person of their sex, skin tone and hair, in the Measure body's fitted grey
    tee and shorts, standing as the drawn body stands, with its build. The drawn body (`body_portrait`) is its pose and silhouette reference."""
    tone = str(hints.get("skin_tone") or "")
    adjective = SKIN_WORDS.get(tone) or "medium-skinned"
    sex = "woman" if hints.get("sex") == "woman" else "man"
    hair, colour = str(hints.get("hair") or ""), _words(str(hints.get("hair_colour") or "black"))
    if hair == "bald":
        look = "a clean-shaven head"
    elif hair in WRAPS:
        look = f"{_article(colour)} {colour} {_words(hair)}"
    elif hair:
        look = f"{colour} {_words(hair)} hair"
    else:
        look = f"short {colour} hair"
    return (
        f"Full-body studio photograph of a real {adjective} {sex} with {look}, wearing a plain fitted light grey crew-neck t-shirt and fitted grey "
        "shorts, barefoot, standing straight and facing the camera with the arms held a little away from the body as in the reference. Plain light grey "
        "studio backdrop, soft even light, the whole body in frame from head to feet. Keep the exact body silhouette, proportions, height and build of "
        "the reference figure. Photorealistic, natural skin texture."
    )


class PromptProvider:
    """A base for providers that take a text prompt next to the pictures (a hosted image editor, Vertex): `render` builds the prompt from the hints
    and hands it to `generate`. Nothing here is a provider by itself."""

    name = "prompt"
    cost_usd = 0.0

    @staticmethod
    def prompt(hints: dict | None) -> str | None:
        """'a deep-skinned woman with black bob hair, keep this person's skin tone, gender and build'; None without hints."""
        if not hints:
            return None
        tone = str(hints.get("skin_tone") or "")
        adjective = SKIN_WORDS.get(tone) or (_words(tone) + " skin tone" if tone else "")
        who = f"{_article(adjective or 'person')} {adjective + ' ' if adjective else ''}{hints.get('sex') or 'person'}"
        hair, colour = str(hints.get("hair") or ""), _words(str(hints.get("hair_colour") or ""))
        if hair == "bald":
            look = " with a shaved head"
        elif hair in WRAPS:
            look = f" wearing {_article(colour)} {colour} {_words(hair)}"
        elif hair:
            look = f" with {colour} {_words(hair)} hair".replace("with  ", "with ")
        else:
            look = ""
        return f"{who}{look}, keep this person's skin tone, gender and build"

    def render(self, person: bytes, garment: bytes, category: str = "auto", hints: dict | None = None, options: dict | None = None) -> bytes:
        return self.generate(person, garment, category, self.prompt(hints))

    def generate(self, person: bytes, garment: bytes, category: str, prompt: str | None) -> bytes:
        raise NotImplementedError


class FakeProvider(PromptProvider):
    """For tests and local runs: returns the person picture with a tint, and records its calls and hints."""

    name = "fake"
    cost_usd = 0.0

    def __init__(self, fail: str | None = None):
        self.calls: list[tuple[int, int, str]] = []
        self.hints: list[dict | None] = []
        self.options: list[dict | None] = []
        self.prompts: list[str | None] = []
        self.stand_ins: list[str] = []
        self._fail = fail

    def render(self, person: bytes, garment: bytes, category: str = "auto", hints: dict | None = None, options: dict | None = None) -> bytes:
        self.hints.append(hints)
        self.options.append(options)
        return super().render(person, garment, category, hints, options)

    def stand_in(self, body: bytes, prompt: str) -> bytes:
        self.stand_ins.append(prompt)
        if self._fail:
            raise RenderError(self._fail)
        im = Image.open(io.BytesIO(body)).convert("RGB")
        out = io.BytesIO()
        Image.blend(im, Image.new("RGB", im.size, (200, 170, 150)), 0.3).save(out, format="PNG")
        return out.getvalue()

    def generate(self, person: bytes, garment: bytes, category: str, prompt: str | None) -> bytes:
        self.calls.append((len(person), len(garment), category))
        self.prompts.append(prompt)
        if self._fail:
            raise RenderError(self._fail)
        im = Image.open(io.BytesIO(person)).convert("RGB")
        out = io.BytesIO()
        Image.blend(im, Image.open(io.BytesIO(garment)).convert("RGB").resize(im.size), 0.4).save(out, format="JPEG")
        return out.getvalue()


def recolour(image: Image.Image, hex_colour: str, strength: float = 1.0) -> Image.Image:
    """The garment picture in another colour, keeping its light and shade: hue and saturation come from `hex_colour`, value from the picture."""
    r, g, b = (int(hex_colour[i : i + 2], 16) / 255 for i in (1, 3, 5))
    h, s, _ = colorsys.rgb_to_hsv(r, g, b)
    a = np.asarray(image.convert("RGB"), float) / 255
    k = np.array(colorsys.hsv_to_rgb(h, s, 1.0))  # the new hue and saturation at full value
    out = a.max(2)[..., None] * k  # the picture's own value (light and shade) on top
    mixed = a * (1 - strength) + out * strength
    return Image.fromarray(np.clip(mixed * 255, 0, 255).astype(np.uint8))


def garment_picture(photo: Image.Image, cleaned: Image.Image | None, colour_hex: str | None) -> bytes:
    """What the provider is given as the garment: the cleaned photo when the draping kept one, else the post photo, recoloured for a colour switch."""
    im = cleaned or photo
    if colour_hex:
        im = recolour(im, colour_hex)
    buf = io.BytesIO()
    im.convert("RGB").save(buf, format="JPEG", quality=92)
    return buf.getvalue()


def _rgb(hex_colour: str) -> tuple[int, int, int]:
    return tuple(int(hex_colour[i : i + 2], 16) for i in (1, 3, 5))  # type: ignore[return-value]


def body_portrait(
    body_v: np.ndarray,
    body_f: np.ndarray,
    size: tuple[int, int] = (768, 1152),
    skin_hex: str | None = None,
    hair_hex: str | None = None,
    hair_style: str | None = None,
) -> bytes:
    """A front picture of a body mesh (cm, y up, +z front): the person image when the shopper has no photo.

    The body is drawn in `skin_hex` (a neutral studio tone without it), so the provider is handed the shopper's own skin tone; a cap-shaped block of
    `hair_hex` marks the hair (`hair_style` 'bald' draws none, an afro-type style a fuller one, a hijab or head wrap a covering one)."""
    from PIL import ImageDraw

    w, h = size
    v = body_v - np.array([0.0, body_v[:, 1].min(), 0.0])
    sc = 0.92 * h / (v[:, 1].max())
    cx = (v[:, 0].min() + v[:, 0].max()) / 2
    xy = np.stack([(v[:, 0] - cx) * sc + w / 2, h * 0.96 - v[:, 1] * sc], 1)
    p0, p1, p2 = (v[body_f[:, i]] for i in range(3))
    n = np.cross(p1 - p0, p2 - p0)
    n /= np.linalg.norm(n, axis=1, keepdims=True) + 1e-12
    shade = 0.45 + 0.55 * np.clip(np.abs(n @ np.array([0.2, 0.4, 0.9])), 0, 1)
    z = (p0[:, 2] + p1[:, 2] + p2[:, 2]) / 3
    img = Image.new("RGB", size, (236, 236, 238))
    dr = ImageDraw.Draw(img)
    skin = np.array(_rgb(skin_hex) if skin_hex else (196, 160, 136))
    for i in np.argsort(z):
        c = tuple(int(x) for x in skin * shade[i])
        dr.polygon([tuple(xy[j]) for j in body_f[i]], fill=c)
    if hair_hex and hair_style != "bald":
        _hair_cap(dr, v, sc, cx, size, hair_hex, hair_style or "")
    out = io.BytesIO()
    img.save(out, format="JPEG", quality=92)
    return out.getvalue()


def _hair_cap(dr, v: np.ndarray, sc: float, cx: float, size: tuple[int, int], hair_hex: str, style: str) -> None:
    """A dome of hair colour on the head: its width from the head's own vertices, its hairline a little below the crown."""
    w, h = size
    top = v[:, 1].max()
    height = top - v[:, 1].min()
    head = v[v[:, 1] > top - 0.10 * height]
    half = (head[:, 0].max() - head[:, 0].min()) / 2
    centre = (head[:, 0].max() + head[:, 0].min()) / 2
    wide, rise, drop = (1.3, 0.02, 0.05) if style in BIG_HAIR else (1.12, 0.012, 0.075) if style in WRAPS else (0.98, 0.004, 0.045)
    crown, hairline = top + rise * height, top - drop * height
    x0, x1 = (centre - half * wide - cx) * sc + w / 2, (centre + half * wide - cx) * sc + w / 2
    y_crown, y_line = h * 0.96 - crown * sc, h * 0.96 - hairline * sc
    dr.pieslice([x0, y_crown, x1, y_line + (y_line - y_crown)], 180, 360, fill=_rgb(hair_hex))


class Store(Protocol):
    def get(self, key: str) -> bytes: ...
    def put(self, key: str, data: bytes, content_type: str) -> None: ...


SET_WORDS = re.compile(r"\b(suit|tuxedo|two-?piece|2-?piece|co-?ord|twinset|set|paired with|consisting of|matching)\b", re.I)


# An outer cloth worn over the torso and down past the waist (a kente cloth, a toga, a sari): "shoulder-draped", "draped over the shoulders", "open cloth".
# Never a head-tie, a turban or a short scarf, which a set can wear beside its blouse and skirt and which stay a top then a bottom.
BODY_CLOTH = re.compile(
    r"\b(shoulder|body|torso|chest|open)[- ](draped|wrapped|cloth|robe)\b"
    r"|\b(draped|wrapped) (over|across|around|from) (the |her |his |one )?(shoulders?|torso|body|chest)\b"
    r"|\b(toga|saree|sari)\b",
    re.I,
)
SMALL_CLOTH = re.compile(r"\b(gele|geles|turban|head[- ]?(tie|wrap|scarf|cloth)|headwrap|headscarf|ipele|sash|scarf|scarves|fascinator)\b", re.I)


def is_couple(design: dict | None) -> bool:
    """The post shows a man and a woman in a matching outfit: the reading kept a picture of the other sex beside the main wearer's. Its summary and `sells`
    describe the main wearer's garment only (and move between readings: staging a602b93e came back as an outfit, then as 'a long sleeveless top'), so they
    do not say what the shopper of either sex wears."""
    return isinstance(design, dict) and bool(design.get("wearer_pictures"))


def covers_torso(design: dict | None) -> bool:
    """The outfit is drawn as one piece with the shopper's own clothes off first: an outer cloth worn over the torso and down past the waist (kente over a
    wrapped skirt, not a gele or a short sash) in the reading's summary, or a couple's matching outfit."""
    if is_couple(design):
        return True
    summary = str(design.get("summary") or "") if isinstance(design, dict) else ""
    return bool(BODY_CLOTH.search(summary)) and not SMALL_CLOTH.search(summary)


def category_passes(design: dict | None) -> list[str]:
    """The provider categories to draw a garment with, in order; each pass dresses the picture the one before made.

    Left to `auto`, FASHN drew a two-piece set (a top and a long skirt) as one long robe and a mermaid gown as flared trousers under a bodice. A top is drawn
    as `tops`, a bottom as `bottoms`, a dress, gown or jumpsuit as `one-pieces`, and a set (two pieces in the reading, or a suit or set in its summary) as
    `tops` then `bottoms`, so each piece is its own garment on the body.
    A cloth draped over the torso and down past the waist, over a skirt (kente), stays one outfit, `one-pieces`; a gele or a short shoulder sash does not.
    Without a reading (or one that says nothing of it) the answer is `auto`, as before."""
    if not isinstance(design, dict):
        return ["auto"]
    if covers_torso(design):  # a cloth over a skirt, or a couple's outfit: one outfit, whatever `sells` says
        return ["one-pieces"]
    sells = design.get("sells")
    if sells == "top":
        return ["tops"]
    if sells == "bottom":
        return ["bottoms"]
    reading = design.get("design") if isinstance(design.get("design"), dict) else {}
    pieces = reading.get("pieces")
    roles = {p.get("role") for p in pieces if isinstance(p, dict)} if isinstance(pieces, list) else set()
    summary = str(design.get("summary") or "")
    if {"top", "bottom"} <= roles or SET_WORDS.search(summary):
        return ["tops", "bottoms"]
    if sells == "outfit":
        return ["one-pieces"]
    return ["auto"]


def handle_render(
    job: dict,
    store: Store,
    provider: Provider,
    garment_image: Callable[[dict], bytes],
    person_body: Callable[[dict], bytes],
    look_hints: Callable[[dict], dict | None] | None = None,
    passes: list[str] | None = None,
) -> dict:
    """tryon.render_requested to a tryon.render_result payload.

    `garment_image(job)` gives the garment picture for the job (the cleaned post photo, recoloured for a colour switch);
    `person_body(job)` gives a portrait of the shopper's 3D body from the job's measures. The shopper's picture is read and used
    in memory only; the result is stored under the account's own prefix and never logged.
    """
    base = {"job_id": job["job_id"], "post_id": job["post_id"], "account_id": job["account_id"]}
    try:
        person = store.get(job["person"]["key"]) if job["person"]["kind"] == "photo" else person_body(job)
        garment = garment_image(job)
        hints = look_hints(job) if look_hints and job["person"]["kind"] == "body" else None
        picture = person
        for category in passes or ["auto"]:  # a set is drawn piece by piece, each on the picture the last one made
            picture = provider.render(picture, garment, category, hints)
        prefix = job["garment_image_key"].split("/media/", 1)[0]
        key = f"{prefix}/media/tryon-render/{job['account_id']}/{job['job_id']}.jpg"
        store.put(key, picture, "image/jpeg")
        return {**base, "status": "ready", "image_key": key, "reason": None}
    except RenderError as e:
        return {**base, "status": "failed", "image_key": None, "reason": str(e)[:200]}
    except Exception as e:  # noqa: BLE001
        return {**base, "status": "failed", "image_key": None, "reason": f"{type(e).__name__}"[:200]}
