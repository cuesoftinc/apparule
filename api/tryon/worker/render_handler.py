"""render_requested -> render_result: one photo-realistic picture of a shopper, made by `tryon.render.handle_render`.

Purpose try_on puts a post's garment on them; purpose portrait puts the stock fitted base clothing on their own photo.

The shopper's picture and the garment picture are read into memory and handed to the provider; the picture that comes back goes to
`<env prefix>/media/tryon-render/<account id>/<job id>.jpg`, a portrait cut out of its backdrop as `.png` (one that cannot be cut out fails;
its opaque picture is never stored). Nothing of the shopper is written to disk and no key, url or provider key is logged. The reasons sent are the
messages of `RenderError` or fixed sentences, never an exception's own text. A rendered picture waits in memory until it is uploaded, so a store fault
never pays the provider twice; a result already in the store is only republished.

A shopper with no photo of their own is never dressed as a drawn mannequin: their 3D body is drawn from the job's measures and look, photographed once by
the provider as a real person of that build (`Provider.stand_in`), and kept at `<prefix>/media/tryon-render/<account id>/standin-<digest>.png`
(the digest names the measures, the look and `STAND_IN_VERSION`), so every later look on the same body is dressed on the same person at one credit.
"""

from __future__ import annotations

import asyncio
import hashlib
import io
import json
import logging
import re
import time
from collections import OrderedDict
from collections.abc import Callable
from pathlib import Path

from .bounded import JobTimeout, run_bounded
from .config import Config, ConfigError
from .handler import GARMENT_PICTURE, MAX_PICTURE_BYTES, JobRefused, media_prefix, wearer_picture
from .keys import is_under
from .ports import ObjectMissing, ObjectStore, ObjectTooLarge, Producer
from .results import looks_transient
from .topics import RENDER_RESULT

log = logging.getLogger("tryon.worker")

SAFE_STEM = re.compile(r"^[A-Za-z0-9_-]{1,80}$")
OUT_OF_CREDITS_LOG = "render provider out of credits"  # matched by the Datadog monitors in cuesoft-iac; change both together
GAVE_UP = "The render service could not finish this picture; try again later."
GENERIC = "The picture could not be made."
NETWORK = "The render service connection failed."
TOO_LONG = "The picture took too long to make."
MISSING = "A picture for this look was not found."
NO_LOOK = "Your body look is not set yet."
CUT_OUT = "The picture could not be finished; try again."  # never transient: the paid render is not asked for twice in one job
KEEP_RENDERED = 8
BASE_CLOTHING = Path(__file__).resolve().parents[1] / "assets" / "base-clothing"
PNG_MAGIC = b"\x89PNG\r\n\x1a\n"
# The Measure portrait's stock base clothing for each wearer: `assets/base-clothing/<wearer>.jpg`, the provider's category for it, and its own
# provider settings. Each stock picture is one outfit laid flat, top above bottom, so it goes as one-pieces (two garments side by side were drawn as
# a dress: a folded tee beside loose shorts for men, a bodysuit beside leggings for women). Female is the bodysuit with the leggings over its waist;
# male a fitted crew-neck tee above fitted shorts, and FASHN takes the man's own clothes off first, or a trouser leg stays under the shorts.
# Changing a picture or a setting here also bumps `portraitClothing` in api/common, so old portraits are drawn again.
PORTRAIT_CLOTHING = {
    "female": {"category": "one-pieces", "options": None},
    "male": {"category": "one-pieces", "options": {"segmentation_free": False}},
}
# The Unisex body has no set (owner ruling 14 Dec, N215): its portrait is the shopper's own photo as taken, cut out of its backdrop, with no
# clothing swapped in and nothing asked of the provider.
AS_PHOTOGRAPHED = "unisex"
PORTRAIT_WEARERS = (*PORTRAIT_CLOTHING, AS_PHOTOGRAPHED)


def render_result(job: dict, status: str, image_key: str | None = None, reason: str | None = None) -> dict:
    return {"job_id": job["job_id"], "post_id": job["post_id"], "account_id": job["account_id"], "status": status, "image_key": image_key, "reason": reason}


class _Guard:
    """Wraps the provider and the picture callables: a RenderError passes through with its message, anything else is logged by type and becomes a fixed sentence."""

    def __init__(self, provider, job_id: str, category: str | None = None, options: dict | None = None):
        self._provider = provider
        self._category = category
        self._options = options
        self._job_id = job_id
        self.messages: set[str] = set()
        self.name = provider.name
        self.cost_usd = provider.cost_usd

    def call(self, fn: Callable, *args):
        from tryon.render import OutOfCredits, RenderError

        try:
            return fn(*args)
        except OutOfCredits as exc:
            # The one provider failure that needs a person: the balance has to be topped up. The message is stable so a log monitor can match it.
            log.error(OUT_OF_CREDITS_LOG, extra={"job_id": self._job_id, "provider": self.name, "reason": str(exc), "trigger": "render"})
            self.messages.add(str(exc))
            raise
        except RenderError as exc:
            self.messages.add(str(exc)[:200])
            raise
        except (OSError, TimeoutError) as exc:  # urllib's errors are OSErrors: the network or the provider's gateway
            log.warning("render call failed", extra={"job_id": self._job_id, "error": type(exc).__name__})
            self.messages.add(NETWORK)
            raise RenderError(NETWORK) from None
        except Exception as exc:
            log.warning("render step raised", extra={"job_id": self._job_id, "error": type(exc).__name__})
            self.messages.add(GENERIC)
            raise RenderError(GENERIC) from None

    def render(self, person: bytes, garment: bytes, category: str = "auto", hints: dict | None = None) -> bytes:
        if self._options:
            return self.call(lambda *a: self._provider.render(*a, options=self._options), person, garment, self._category or category, hints)
        return self.call(self._provider.render, person, garment, self._category or category, hints)


class _Ports:
    """The `Store` handle_render wants, over bytes already in memory: reads the shopper's picture, keeps the picture it is given to put."""

    def __init__(self, person_key: str, person: bytes | None):
        self._key, self._person = person_key, person
        self.picture: bytes | None = None

    def get(self, key: str) -> bytes:
        if key != self._key or self._person is None:
            raise KeyError("not preloaded")
        return self._person

    def put(self, key: str, data: bytes, content_type: str) -> None:
        self.picture = data


def default_person_body(job: dict) -> bytes:
    """A front portrait of the shopper's 3D body, built from the job's measures for their own sex and drawn in their skin tone and hair (needs Anny and torch)."""
    from tryon import render, service

    m, look = job["measures"], job["look"]
    v, f = service.default_body_for({k: float(m[k]) for k in ("height", "bust", "waist", "hips")}, look["sex"])
    wrap = look["hair"] in render.WRAPS
    hair_hex = (render.WRAP_HEX if wrap else render.HAIR_HEX).get(look["hair_colour"])
    return render.body_portrait(v, f, skin_hex=render.SKIN_HEX[look["skin_tone"]], hair_hex=hair_hex, hair_style=look["hair"])


def look_hints(job: dict) -> dict | None:
    """What a prompt-taking provider is told about the person of a drawn body: the shopper's own look."""
    look = job.get("look")
    if not look:
        return None
    return {"sex": "woman" if look["sex"] == "female" else "man", "skin_tone": look["skin_tone"], "hair": look["hair"], "hair_colour": look["hair_colour"]}


def _usable_look(look: object) -> bool:
    from tryon import render

    return isinstance(look, dict) and look.get("sex") in ("female", "male") and look.get("skin_tone") in render.SKIN_HEX


def make_provider(config: Config):
    from tryon import render

    if config.render_provider == "fake":
        return render.FakeProvider()
    if not config.fashn_api_key:
        raise ConfigError("FASHN_API_KEY is required for TRYON_RENDER_PROVIDER=fashn")
    return render.FashnProvider(config.fashn_api_key)


class RenderHandler:
    result_event = RENDER_RESULT

    def __init__(
        self,
        store: ObjectStore,
        producer: Producer,
        provider,
        local_dir: str | Path,
        environment_prefix: str,
        render_timeout: float = 300.0,
        transient_wait: float = 10.0,
        cancel_grace: float = 20.0,
        person_body: Callable[[dict], bytes] = default_person_body,
        base_clothing_dir: str | Path = BASE_CLOTHING,
        cut_out: Callable[[bytes], bytes | None] | None = None,
    ):
        if cut_out is None:
            from tryon.cutout import cut_out as default_cut_out

            cut_out = default_cut_out
        self._cut_out = cut_out
        self._store = store
        self._producer = producer
        self._provider = provider
        self._local = Path(local_dir)
        self._environment = environment_prefix
        self._timeout = render_timeout
        self._transient_wait = transient_wait
        self._cancel_grace = cancel_grace
        self._person_body = person_body
        self._base_clothing = Path(base_clothing_dir)
        self._rendered: OrderedDict[str, bytes] = OrderedDict()  # pictures waiting for their upload
        self._stand_ins: OrderedDict[str, bytes] = OrderedDict()  # photographed bodies waiting for their upload
        self._failed: OrderedDict[str, str] = OrderedDict()

    # -- the dispatcher's entry points

    async def handle(self, data: dict, request_id: str | None) -> None:
        job_id = data["job_id"]
        try:
            prefix = self._environment.strip("/") if data["purpose"] == "portrait" else media_prefix([data["garment_image_key"]], self._environment)
            if not prefix:
                raise JobRefused("The picture is outside this environment.")
            if data["purpose"] == "portrait" and (data["person"]["kind"] != "photo" or data.get("wearer") not in PORTRAIT_WEARERS):
                raise JobRefused("The request was not valid.")  # a portrait is drawn from a photo, never a body, for a known wearer
            if data["person"]["kind"] == "body" and not _usable_look(data.get("look")):
                raise JobRefused(NO_LOOK)  # a drawn body without the shopper's look would be someone else
            person = data["person"]
            if person["kind"] == "photo" and not is_under(person["key"], prefix):
                raise JobRefused("The picture is outside this environment.")
        except JobRefused as exc:
            log.warning("render refused", extra={"job_id": job_id, "request_id": request_id})
            await self._answer(render_result(data, "failed", reason=str(exc)), request_id)
            return
        stem = f"{prefix}/media/tryon-render/{data['account_id']}/{job_id}"
        for made in (f"{stem}.png", f"{stem}.jpg"):
            if await self._store.exists(made):
                log.info("render already made; result sent again", extra={"job_id": job_id, "request_id": request_id})
                await self._answer(render_result(data, "ready", made), request_id)
                return
        if job_id in self._failed:
            await self._answer(render_result(data, "failed", reason=self._failed[job_id]), request_id)
            return
        if job_id not in self._rendered:
            reason = await self._make(data, request_id, prefix)
            if reason is not None:
                self._remember(self._failed, job_id, reason)
                await self._answer(render_result(data, "failed", reason=reason), request_id)
                return
        picture = self._rendered[job_id]
        cut = picture.startswith(PNG_MAGIC)  # a portrait cut out of its backdrop is a PNG with alpha
        image_key = f"{stem}.png" if cut else f"{stem}.jpg"
        await self._store.put(image_key, picture, "image/png" if cut else "image/jpeg")
        self._rendered.pop(job_id, None)
        await self._answer(render_result(data, "ready", image_key), request_id)
        log.info("render ready", extra={"job_id": job_id, "request_id": request_id})

    async def fail(self, data: dict, request_id: str | None, reason: str = GAVE_UP) -> None:
        await self._answer(render_result(data, "failed", reason=reason), request_id)

    @staticmethod
    def invalid_result(data: dict, reason: str) -> dict | None:
        import uuid

        def uid(v):
            try:
                return str(uuid.UUID(v)) if isinstance(v, str) else None
            except ValueError:
                return None

        job, post, account = (uid(data.get(k)) for k in ("job_id", "post_id", "account_id"))
        return render_result({"job_id": job, "post_id": post, "account_id": account}, "failed", reason=reason) if job and account else None

    # -- steps

    async def _answer(self, result: dict, request_id: str | None) -> None:
        await self._producer.send(RENDER_RESULT, result["job_id"], result, request_id)

    @staticmethod
    def _remember(cache: OrderedDict, key: str, value) -> None:
        cache[key] = value
        while len(cache) > KEEP_RENDERED * 8:
            cache.popitem(last=False)

    async def _read(self, key: str) -> bytes | None:
        try:
            return await self._store.get(key, MAX_PICTURE_BYTES)
        except (ObjectMissing, ObjectTooLarge):
            return None

    async def _make(self, data: dict, request_id: str | None, prefix: str) -> str | None:
        """Renders into self._rendered and answers None, or answers the plain reason it failed."""
        job_id = data["job_id"]
        started = time.monotonic()
        person = None
        if data["person"]["kind"] == "photo":
            person = await self._read(data["person"]["key"])
            if person is None:
                return MISSING
        if data["purpose"] == "portrait" and data["wearer"] == AS_PHOTOGRAPHED:
            picture, reason = await asyncio.to_thread(self._portrait_cut_out, person, job_id)
            if picture is None:
                return reason
            self._remember(self._rendered, job_id, picture)
            return None
        if data["purpose"] == "portrait":
            garment = await asyncio.to_thread(self._stock_picture, data["wearer"], data["job_id"])
            cleaned, passes = None, ["auto"]
        else:
            garment = await self._read(data["garment_image_key"])
            cleaned = await self._garment_picture(data.get("garment_glb_key"), prefix, data.get("wearer"))
            from tryon.render import category_passes, covers_torso

            design = await self._design(data.get("garment_glb_key"), prefix)
            passes = category_passes(design)
            data = {**data, "clear_clothes": covers_torso(design)}  # the shopper's own clothes come off first, or a grey short shows under the skirt
        if garment is None:
            return MISSING if data["purpose"] != "portrait" else GENERIC
        deadline = started + self._timeout
        try:
            if data["person"]["kind"] == "body":
                key, person, reason = await self._stand_in(data, prefix, deadline)
                if person is None:
                    log.warning("stand-in failed", extra={"job_id": job_id, "request_id": request_id, "published": reason})
                    return reason
                data = {**data, "person": {"kind": "photo", "key": key}}  # dressed like a photo from here: the drawn body is never the picture
            job = {**data, "garment_image_key": data["garment_image_key"] or f"{prefix}/media/portrait"}  # handle_render derives a key from it; the result is stored at ours
            picture, reason = await self._attempt(job, person, garment, cleaned, deadline, passes)
            if picture is None and looks_transient(reason):
                log.warning("render failed on something transient; trying once more", extra={"job_id": job_id, "request_id": request_id})
                await asyncio.sleep(min(self._transient_wait, max(0.0, deadline - time.monotonic())))
                picture, reason = await self._attempt(job, person, garment, cleaned, deadline, passes)
        except JobTimeout:
            log.error("render timed out", extra={"job_id": job_id, "request_id": request_id, "limit_s": self._timeout})
            return TOO_LONG
        if picture is None:
            log.warning("render failed", extra={"job_id": job_id, "request_id": request_id, "published": reason})
            return reason
        self._remember(self._rendered, job_id, picture)
        return None

    @staticmethod
    def stand_in_key(data: dict, prefix: str) -> str:
        """Where the photographed stand-in of a job's body is kept: under the account's own Try On folder, named by its measures and look."""
        from tryon.render import STAND_IN_VERSION

        named = json.dumps({"v": STAND_IN_VERSION, "measures": data["measures"], "look": data["look"]}, sort_keys=True)
        return f"{prefix}/media/tryon-render/{data['account_id']}/standin-{hashlib.sha256(named.encode()).hexdigest()[:32]}.png"

    async def _stand_in(self, data: dict, prefix: str, deadline: float) -> tuple[str, bytes | None, str | None]:
        """(key, the photographed stand-in of the job's body, None), or (key, None, reason). One kept in the store is reused, so the provider is paid
        once per body and look; a new one is stored before the try-on is asked for, and held in memory until it is, so a store fault never pays twice."""
        key = self.stand_in_key(data, prefix)
        began = time.monotonic()
        picture = self._stand_ins.get(key) or await self._read(key)
        if picture is None:
            picture, reason = await run_bounded(self._stand_in_once, (data,), deadline - time.monotonic(), None, self._cancel_grace)
            if picture is None and looks_transient(reason):
                # A second try is a second paid photograph: say so, with how long the first took, or a slow provider reads as a hang.
                waited = round(time.monotonic() - began, 1)
                log.warning("stand-in failed on something transient; trying once more", extra={"job_id": data["job_id"], "published": reason, "elapsed_s": waited})
                await asyncio.sleep(min(self._transient_wait, max(0.0, deadline - time.monotonic())))
                picture, reason = await run_bounded(self._stand_in_once, (data,), deadline - time.monotonic(), None, self._cancel_grace)
            if picture is None:
                return key, None, reason
            self._remember(self._stand_ins, key, picture)
        if key in self._stand_ins:
            await self._store.put(key, picture, "image/png")
            self._stand_ins.pop(key, None)
            log.info("stand-in photographed", extra={"job_id": data["job_id"], "elapsed_s": round(time.monotonic() - began, 1)})
        return key, picture, None

    def _stand_in_once(self, data: dict) -> tuple[bytes | None, str | None]:
        """In a worker thread: the drawn body, photographed by the provider as a real person. Answers (picture, None) or (None, reason)."""
        from tryon.render import RenderError, stand_in_prompt

        guard = _Guard(self._provider, data["job_id"])
        try:
            began = time.monotonic()
            body = guard.call(self._person_body, data)
            drawn = time.monotonic()
            picture = guard.call(self._provider.stand_in, body, stand_in_prompt(look_hints(data) or {}))
            log.info("stand-in made", extra={"job_id": data["job_id"], "draw_s": round(drawn - began, 1), "provider_s": round(time.monotonic() - drawn, 1)})
            return picture, None
        except RenderError as exc:
            return None, str(exc) if str(exc) in guard.messages else GENERIC

    def _portrait_cut_out(self, picture: bytes, job_id: str) -> tuple[bytes | None, str | None]:
        """The portrait cut out of its backdrop, tried twice. The provider's own picture is never stored in its place: it shows the room behind the
        person, so a portrait that cannot be cut out fails and the app offers Try Again (a new job)."""
        for attempt in (1, 2):
            cut = self._cut_out(picture)
            if cut is not None and cut.startswith(PNG_MAGIC):
                return cut, None
            if attempt == 1:
                log.warning("portrait cut-out failed; trying once more", extra={"job_id": job_id})
        log.error("portrait cut-out failed twice; nothing stored", extra={"job_id": job_id})
        return None, CUT_OUT

    def _stock_picture(self, wearer: str, job_id: str) -> bytes | None:
        """The stock fitted base clothing picture for a portrait: `<TRYON_BASE_CLOTHING_DIR>/<wearer>.jpg`."""
        path = self._base_clothing / f"{wearer}.jpg"
        if not path.is_file():
            log.error("base clothing picture missing", extra={"job_id": job_id, "wearer": wearer})
            return None
        return path.read_bytes()

    async def _garment_picture(self, glb_key: str | None, prefix: str, wearer: str | None = None) -> bytes | None:
        """The picture the garment job cut out of a group photo, in the store beside the glb, when there is one (worker/isolate.py): the one of the shopper's
        own sex (`<glb key without .glb>.garment.<wearer>.jpg`) when the post shows a man and a woman, else the one wearer's `.garment.jpg`. A garment drawn
        from a picture of one person has none, and the post photo is used as it is."""
        if not glb_key or not glb_key.endswith(".glb") or not is_under(glb_key, prefix) or not SAFE_STEM.match(Path(glb_key).name.removesuffix(".glb")):
            return None
        stem = glb_key.removesuffix(".glb")
        if wearer in ("female", "male"):
            own = await self._read(f"{stem}.{wearer_picture(wearer)}")
            if own is not None:
                return own
        return await self._read(f"{stem}.{GARMENT_PICTURE}")

    async def _design(self, glb_key: str | None, prefix: str) -> dict | None:
        """The garment's reading, `<glb key without .glb>.design.json` beside the glb, for the provider category; None when it is not there or not readable."""
        if not glb_key or not glb_key.endswith(".glb") or not is_under(glb_key, prefix) or not SAFE_STEM.match(Path(glb_key).name.removesuffix(".glb")):
            return None
        raw = await self._read(f"{glb_key.removesuffix('.glb')}.design.json")
        try:
            design = json.loads(raw) if raw else None
        except ValueError:
            return None
        return design if isinstance(design, dict) else None

    async def _attempt(
        self, data: dict, person: bytes | None, garment: bytes, cleaned: bytes | None, deadline: float, passes: list[str] | None = None
    ) -> tuple[bytes | None, str | None]:
        return await run_bounded(self._render_once, (data, person, garment, cleaned, passes), deadline - time.monotonic(), None, self._cancel_grace)

    def _render_once(self, data: dict, person: bytes | None, garment: bytes, cleaned: bytes | None, passes: list[str] | None = None) -> tuple[bytes | None, str | None]:
        """In a worker thread: handle_render over in-memory ports. Answers (picture, None) or (None, reason)."""
        from PIL import Image

        from tryon import render

        # A cloth worn over the torso and a skirt takes the shopper's own clothes off first, or their grey shorts show through (a gown is left as it was).
        clothing = (
            PORTRAIT_CLOTHING[data["wearer"]]
            if data["purpose"] == "portrait"
            else {"category": None, "options": {"segmentation_free": False} if data.get("clear_clothes") else None}
        )
        guard = _Guard(self._provider, data["job_id"], clothing["category"], clothing["options"])
        ports = _Ports(data["person"]["key"], person)

        def garment_image(job: dict) -> bytes:
            photo = Image.open(io.BytesIO(garment))
            return render.garment_picture(photo, Image.open(io.BytesIO(cleaned)) if cleaned else None, job["colour_hex"])

        result = render.handle_render(data, ports, guard, lambda job: guard.call(garment_image, job), lambda job: guard.call(self._person_body, job), look_hints, passes)
        if result["status"] == "ready" and ports.picture is not None:
            if data["purpose"] == "portrait":
                return self._portrait_cut_out(ports.picture, data["job_id"])
            return ports.picture, None
        reason = result.get("reason")
        return None, reason if reason in guard.messages else GENERIC
