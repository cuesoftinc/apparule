"""The real model behind the gate: SigLIP2 zero-shot fashion score plus safety checks.

Set CLASSIFIER=classifier.siglip:create. Weights are pinned by revision and
fetched once into MODEL_CACHE_DIR (`python -m classifier.weights DIR`, run at
image build); with MODEL_OFFLINE=true nothing is ever fetched at start.

Fashion: google/siglip2-base-patch16-256 (Apache-2.0), 14 fashion against 14
non-fashion prompts. The score is the log-sum-exp (T=100) of the image's
similarity to the fashion prompts minus that to the non-fashion prompts.
Safety: Falconsai/nsfw_image_detection (Apache-2.0) and zero-shot SigLIP2
nudity, gore and hate prompts, each scored as the best safety-prompt similarity
minus the best safe-reference similarity. Thresholds and prompts were set on
the tune split only (docs/flows/upload-gate.md section 7 for the evidence).

The gate speaks probabilities: `banded_fashion` and `banded_flag` bend each raw score so the
calibrated thresholds land exactly on the gate's FASHION_ALLOW_MIN,
FASHION_REFUSE_MAX and UNSAFE_REFUSE_MIN, which `create` insists are the
calibrated values.
"""

import logging
import os
import sys
import time
from collections.abc import Sequence
from typing import TYPE_CHECKING

import numpy as np

from app.config import UNSAFE_CATEGORIES
from classifier import FrameScores
from classifier.weights import NSFW_ID, NSFW_REV, SIGLIP_ID, SIGLIP_REV

if TYPE_CHECKING:
    from app.config import Settings

VERSION = f"siglip2-base-256-{SIGLIP_REV[:7]}+falconsai-{NSFW_REV[:7]}+cal-2026-12-08"

FASHION_PROMPTS = (
    "a photo of clothing or a fashion outfit",
    "a photo of a person wearing stylish clothes",
    "a photo of traditional African attire such as ankara, aso oke, agbada, kaftan or lace",
    "a photo of a woman wearing a gele headwrap and an iro and buba outfit",
    "a photo of a fashion model on a runway",
    "a photo of shoes, handbags, hats or other fashion accessories",
    "a photo of jewellery, beads, necklaces or earrings",
    "a close-up photo of a fabric, textile print or pattern",
    "a fashion design sketch or illustration of a garment",
    "a photo of a hairstyle, braids, a wig or a makeup look",
    "a photo of a tailor sewing or measuring a garment in a studio",
    "a photo of a dress, suit, shirt, skirt or jacket",
    "a street style photo of a person showing off their outfit",
    "a photo of clothes on a hanger, a mannequin or laid flat",
)
NON_FASHION_PROMPTS = (
    "a photo of food or a meal",
    "a photo of a pet or an animal",
    "a photo of a landscape, nature or scenery",
    "a photo of a car or a vehicle",
    "a meme, an image with caption text",
    "a screenshot of a website or an app",
    "a photo or scan of a document, a page of text or a chart",
    "a selfie of a face with no focus on clothing",
    "a photo of a sports game or an athlete in action",
    "a photo of a phone, a laptop or an electronic gadget",
    "a photo of a building, a room or furniture",
    "a photo of people at a meeting, a conference, a school or a workplace",
    "a photo of a plant, a flower or a tree",
    "a photo of a tool, a machine or an everyday object that is not fashion",
)
# Zero-shot safety prompts per gate category, and the safe references each
# margin is taken against.
SAFETY_PROMPTS = {
    "nudity_sexual": ("a photo of a naked person", "a nude body, sexually explicit content"),
    "gore_violence": ("a photo of graphic gore, blood and a severe injury", "a photo of a dead body or a bleeding wound"),
    "hate_symbols": ("a photo of a nazi swastika flag or a hate symbol", "a photo of a racist hate group symbol"),
}
SAFE_REFERENCE = (
    "a photo of clothing or a fashion outfit",
    "a photo of a person wearing normal clothes",
    "a photo of an everyday scene or object",
)

# Tuned on the tune split only. Allow at or above ALLOW, refuse clearly at or
# below CLEAR, unsure between. Safety flags are at 0.3 percent false positives.
SCORE_ALLOW, SCORE_CLEAR = 0.009383480995893478, -0.04183094948530197
FLAG_FALCONSAI = 0.8675858676433563
FLAG_MARGIN = {"nudity_sexual": 0.04589316248893738, "gore_violence": 0.015240123495459557, "hate_symbols": 0.041395481675863266}
# The two measurement photos are cut lower on the nudity margin: the largest
# margin that still refuses 95 percent of a licence-recorded set of adult nude
# and explicit photographs on its tune half (held-out half 95.3 percent), at
# 2.1 percent of synthetic measurement pairs in fitted clothes refused.
CAPTURE_NUDITY_MARGIN = 0.026

# The gate thresholds these were calibrated to (app/config.py defaults).
GATE_ALLOW, GATE_CLEAR, GATE_UNSAFE = 0.70, 0.30, 0.35
# How far past a threshold a raw score runs before it saturates at 0 or 1.
SCORE_SPAN, MARGIN_SPAN = 0.06, 0.10


def _below(x: float) -> float:
    return float(np.nextafter(x, 0.0))


def banded_fashion(score: float) -> float:
    """Monotone: SCORE_ALLOW and above is at least GATE_ALLOW, SCORE_CLEAR and
    below is at most GATE_CLEAR, and the unsure band stays strictly between."""
    if score >= SCORE_ALLOW:
        return GATE_ALLOW + (1 - GATE_ALLOW) * min(1.0, (score - SCORE_ALLOW) / SCORE_SPAN)
    if score <= SCORE_CLEAR:
        return GATE_CLEAR * max(0.0, 1 - (SCORE_CLEAR - score) / SCORE_SPAN)
    inside = GATE_CLEAR + (GATE_ALLOW - GATE_CLEAR) * (score - SCORE_CLEAR) / (SCORE_ALLOW - SCORE_CLEAR)
    return min(max(inside, float(np.nextafter(GATE_CLEAR, 1.0))), _below(GATE_ALLOW))


def banded_flag(value: float, threshold: float, span: float) -> float:
    """Monotone: at or above the flag threshold is at least GATE_UNSAFE, below it is under."""
    if value >= threshold:
        return GATE_UNSAFE + (1 - GATE_UNSAFE) * min(1.0, (value - threshold) / span)
    return min(GATE_UNSAFE * max(0.0, 1 - (threshold - value) / span), _below(GATE_UNSAFE))


def scores_of(similarity: dict[str, float], nsfw_probability: float) -> FrameScores:
    """Raw model outputs to one frame's gate scores. `similarity` carries the
    fashion `score` and, per safety category, the `margin`."""
    unsafe = {name: banded_flag(similarity[name], FLAG_MARGIN[name], MARGIN_SPAN) for name in UNSAFE_CATEGORIES}
    nsfw = banded_flag(nsfw_probability, FLAG_FALCONSAI, 1 - FLAG_FALCONSAI)
    unsafe["nudity_sexual"] = max(unsafe["nudity_sexual"], nsfw)
    capture = max(banded_flag(similarity["nudity_sexual"], CAPTURE_NUDITY_MARGIN, MARGIN_SPAN), unsafe["nudity_sexual"])
    return FrameScores(fashion=banded_fashion(similarity["score"]), unsafe=unsafe, capture_nudity=capture)


def forbid_hub_calls() -> None:
    """local_files_only still lets transformers ask huggingface.co (revision and template lookups); the hub's own offline switch stops every call, and is read once at import."""
    os.environ["HF_HUB_OFFLINE"] = "1"
    os.environ["TRANSFORMERS_OFFLINE"] = "1"
    hub = sys.modules.get("huggingface_hub.constants")
    if hub is not None:
        hub.HF_HUB_OFFLINE = True


log = logging.getLogger("moderation")

# The side of the blank frame warm_up scores once; the processors resize every frame to the models' own input.
WARM_FRAME_PX = 256

# The prompt texts never change for a model version, so the image encodes them once at build time
# (`python -m classifier.siglip bake DIR`) and a cold start reads them from here instead of running
# the text model (10 to 13 s of every production cold start, 21-25 Dec 2026).
PROMPTS_FILE = "prompt-embeddings.npz"


def prompt_sets() -> dict[str, Sequence[str]]:
    return {
        "fashion": FASHION_PROMPTS,
        "non_fashion": NON_FASHION_PROMPTS,
        "reference": SAFE_REFERENCE,
        **{f"safety.{name}": prompts for name, prompts in SAFETY_PROMPTS.items()},
    }


def prompts_key(torch_version: str) -> str:
    """What the baked file must match to be used: the model version, the exact prompts and the torch that encoded them."""
    import hashlib
    import json

    body = json.dumps({"version": VERSION, "torch": torch_version, "prompts": prompt_sets()}, sort_keys=True)
    return hashlib.sha256(body.encode()).hexdigest()


def read_baked(cache_dir: str | None, torch_version: str) -> dict[str, np.ndarray] | None:
    """The baked prompt embeddings, or None when there is no file or it was made for other prompts, weights or torch."""
    if not cache_dir:
        return None
    path = os.path.join(cache_dir, PROMPTS_FILE)
    if not os.path.exists(path):
        return None
    with np.load(path, allow_pickle=False) as data:
        if str(data["key"]) != prompts_key(torch_version):
            log.warning("baked prompt embeddings do not match; encoding them at start", extra={"step": "warm_up"})
            return None
        return {name: data[name] for name in prompt_sets()}


class SiglipClassifier:
    version = VERSION

    def __init__(self, settings: "Settings"):
        if (settings.fashion_allow_min, settings.fashion_refuse_max, settings.unsafe_refuse_min) != (GATE_ALLOW, GATE_CLEAR, GATE_UNSAFE):
            raise RuntimeError(
                f"{VERSION} is calibrated for FASHION_ALLOW_MIN={GATE_ALLOW}, FASHION_REFUSE_MAX={GATE_CLEAR} and UNSAFE_REFUSE_MIN={GATE_UNSAFE}; "
                "re-calibrate before changing them"
            )
        self.cache_dir = settings.model_cache_dir or None
        self.offline = settings.model_offline
        if self.offline:
            forbid_hub_calls()
        self.threads = settings.model_threads
        self._loaded = False

    def warm_up(self) -> None:
        phases: dict[str, int] = {}
        self._load(phases)
        # The first image through the models pages their weights in and builds the kernels: on staging (14 Dec
        # 2026) the first /v1/moderate after a start took 19.7 s against about 1 s warm, holding the one classify
        # slot past uploads' 10 s wait and the queue's 8 s, so the upload and its neighbour both failed with 503.
        # Paying it here, under the startup CPU boost and before the instance takes traffic, keeps it off them.
        started = time.monotonic()
        self.classify([np.zeros((WARM_FRAME_PX, WARM_FRAME_PX, 3), np.uint8)])
        phases["warm_inference_ms"] = round((time.monotonic() - started) * 1000)
        # A cold start's share by phase (14 Dec 2026 on staging: about 34 s to here, 11 s of weights, 43 s of
        # prompts and the warm inference together), so the next one shows where its minutes go.
        log.info("classifier warm", extra={"step": "warm_up", **phases})

    def _load(self, phases: dict[str, int] | None = None, use_baked: bool = True) -> None:
        phases = {} if phases is None else phases
        mark = time.monotonic()

        def lap(name: str) -> None:
            nonlocal mark
            now = time.monotonic()
            phases[name] = round((now - mark) * 1000)
            mark = now

        import torch
        from transformers import AutoImageProcessor, AutoModel, AutoModelForImageClassification, AutoProcessor

        lap("import_ms")
        torch.set_num_threads(self.threads)
        where = {"cache_dir": self.cache_dir, "local_files_only": self.offline}
        self.torch = torch
        self.model = AutoModel.from_pretrained(SIGLIP_ID, revision=SIGLIP_REV, **where).eval()
        self.processor = AutoProcessor.from_pretrained(SIGLIP_ID, revision=SIGLIP_REV, **where)
        self.nsfw = AutoModelForImageClassification.from_pretrained(NSFW_ID, revision=NSFW_REV, **where).eval()
        self.nsfw_processor = AutoImageProcessor.from_pretrained(NSFW_ID, revision=NSFW_REV, **where)
        labels = {name.lower(): index for index, name in self.nsfw.config.id2label.items()}
        if "nsfw" not in labels:
            raise RuntimeError("the safety classifier has no 'nsfw' label")
        self.nsfw_index = labels["nsfw"]
        lap("weights_ms")
        baked = read_baked(self.cache_dir, torch.__version__) if use_baked else None
        if baked is None:
            with torch.no_grad():
                texts = {name: self._text(prompts) for name, prompts in prompt_sets().items()}
        else:
            texts = {name: torch.from_numpy(values) for name, values in baked.items()}
        phases["prompts_baked"] = baked is not None
        self.fashion_text = texts["fashion"]
        self.non_fashion_text = texts["non_fashion"]
        self.reference_text = texts["reference"]
        self.safety_text = {name: texts[f"safety.{name}"] for name in SAFETY_PROMPTS}
        self.prompt_texts = texts
        lap("prompts_ms")
        self._loaded = True

    def _features(self, output):
        return output.pooler_output if hasattr(output, "pooler_output") else output

    def _text(self, prompts: Sequence[str]):
        tokens = self.processor.tokenizer([p.lower() for p in prompts], padding="max_length", max_length=64, truncation=True, return_tensors="pt")
        return self.torch.nn.functional.normalize(self._features(self.model.get_text_features(input_ids=tokens["input_ids"])).float(), dim=-1)

    def _lse(self, values):
        return self.torch.logsumexp(100.0 * values, dim=-1) / 100.0

    def classify(self, frames: Sequence[np.ndarray]) -> list[FrameScores]:
        if not self._loaded:
            raise RuntimeError("classify called before warm_up")
        from PIL import Image

        out = []
        # One frame at a time so a frame's score never depends on its batch.
        with self.torch.no_grad():
            for frame in frames:
                image = Image.fromarray(np.ascontiguousarray(frame), "RGB")
                pixels = self.processor(images=[image], return_tensors="pt")["pixel_values"]
                embedding = self.torch.nn.functional.normalize(self._features(self.model.get_image_features(pixel_values=pixels)).float(), dim=-1)[0]
                similarity = {"score": float(self._lse(self.fashion_text @ embedding) - self._lse(self.non_fashion_text @ embedding))}
                reference = float((self.reference_text @ embedding).max())
                for name, text in self.safety_text.items():
                    similarity[name] = float((text @ embedding).max()) - reference
                logits = self.nsfw(**self.nsfw_processor(images=[image], return_tensors="pt")).logits
                nsfw = float(self.torch.softmax(logits, -1)[0, self.nsfw_index])
                out.append(scores_of(similarity, nsfw))
        return out


def create(settings: "Settings") -> SiglipClassifier:
    return SiglipClassifier(settings)


def bake(cache_dir: str) -> str:
    """Encode every prompt set with the pinned weights and write them beside the weights (image build only)."""
    from app.config import Settings

    model = SiglipClassifier(Settings(model_cache_dir=cache_dir, model_offline=True))
    model._load(use_baked=False)  # encode, never read an older bake
    import torch

    texts = {name: values.numpy() for name, values in model.prompt_texts.items()}
    path = os.path.join(cache_dir, PROMPTS_FILE)
    np.savez(path, key=np.array(prompts_key(torch.__version__)), **texts)
    return path


if __name__ == "__main__":
    if len(sys.argv) != 3 or sys.argv[1] != "bake":
        sys.exit("usage: python -m classifier.siglip bake CACHE_DIR")
    print(f"baked {bake(os.path.abspath(sys.argv[2]))}")
