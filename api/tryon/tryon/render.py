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
import time
import urllib.request
from collections.abc import Callable
from typing import Protocol

import numpy as np
from PIL import Image

CATEGORIES = ("auto", "tops", "bottoms", "one-pieces")
FASHN_URL = "https://api.fashn.ai/v1"
FASHN_COST_USD = 0.075  # one credit per output image


class RenderError(RuntimeError):
    """The provider could not make the picture; the message is safe to show as a reason."""


class Provider(Protocol):
    name: str
    cost_usd: float

    def render(self, person: bytes, garment: bytes, category: str = "auto") -> bytes:
        """JPEG or PNG bytes of the person wearing the garment."""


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
        with urllib.request.urlopen(req, timeout=60) as r:  # noqa: S310
            return json.loads(r.read())

    @staticmethod
    def _download(url: str) -> bytes:
        if not url.startswith("https://"):
            raise RenderError("provider answered with a non-https picture url")
        with urllib.request.urlopen(url, timeout=60) as r:  # noqa: S310
            return r.read(20 << 20)

    def render(self, person: bytes, garment: bytes, category: str = "auto") -> bytes:
        if category not in CATEGORIES:
            raise ValueError(category)
        started = self._http(
            "POST",
            "/run",
            {
                "model_name": "tryon-v1.6",
                "inputs": {"model_image": _data_uri(person), "garment_image": _data_uri(garment), "category": category, "mode": self._mode, "num_samples": 1},
            },
        )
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


class FakeProvider:
    """For tests and local runs: returns the person picture with a tint, and records its calls."""

    name = "fake"
    cost_usd = 0.0

    def __init__(self, fail: str | None = None):
        self.calls: list[tuple[int, int, str]] = []
        self._fail = fail

    def render(self, person: bytes, garment: bytes, category: str = "auto") -> bytes:
        self.calls.append((len(person), len(garment), category))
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


def body_portrait(body_v: np.ndarray, body_f: np.ndarray, size: tuple[int, int] = (768, 1152)) -> bytes:
    """A front picture of a body mesh (cm, y up, +z front) in a neutral studio tone: the person image when the shopper has no photo."""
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
    for i in np.argsort(z):
        c = tuple(int(x) for x in np.array([196, 160, 136]) * shade[i])
        dr.polygon([tuple(xy[j]) for j in body_f[i]], fill=c)
    out = io.BytesIO()
    img.save(out, format="JPEG", quality=92)
    return out.getvalue()


class Store(Protocol):
    def get(self, key: str) -> bytes: ...
    def put(self, key: str, data: bytes, content_type: str) -> None: ...


def handle_render(job: dict, store: Store, provider: Provider, garment_image: Callable[[dict], bytes], person_body: Callable[[dict], bytes]) -> dict:
    """tryon.render_requested to a tryon.render_result payload.

    `garment_image(job)` gives the garment picture for the job (the cleaned post photo, recoloured for a colour switch);
    `person_body(job)` gives a portrait of the shopper's 3D body from the job's measures. The shopper's picture is read and used
    in memory only; the result is stored under the account's own prefix and never logged.
    """
    base = {"job_id": job["job_id"], "post_id": job["post_id"], "account_id": job["account_id"]}
    try:
        person = store.get(job["person"]["key"]) if job["person"]["kind"] == "photo" else person_body(job)
        picture = provider.render(person, garment_image(job), "auto")
        prefix = job["garment_image_key"].split("/media/", 1)[0]
        key = f"{prefix}/media/tryon-render/{job['account_id']}/{job['job_id']}.jpg"
        store.put(key, picture, "image/jpeg")
        return {**base, "status": "ready", "image_key": key, "reason": None}
    except RenderError as e:
        return {**base, "status": "failed", "image_key": None, "reason": str(e)[:200]}
    except Exception as e:  # noqa: BLE001
        return {**base, "status": "failed", "image_key": None, "reason": f"{type(e).__name__}"[:200]}
