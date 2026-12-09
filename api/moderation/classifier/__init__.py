"""The model seam of the upload gate.

Everything the gate decides (thresholds, video frames, routing by upload
kind, copy, audit) is in `gate/`. The model's one job is this file's
`FashionClassifier`: score frames. To plug a real model in, write a module
with `create(settings) -> FashionClassifier` and run the service with
CLASSIFIER=package.module:create. `fake` is the deterministic stand-in for
tests and local TEST_MODE; the service refuses to serve it otherwise.
"""

import importlib
from collections.abc import Mapping, Sequence
from dataclasses import dataclass
from typing import TYPE_CHECKING, Protocol, runtime_checkable

import numpy as np

from app.config import UNSAFE_CATEGORIES

if TYPE_CHECKING:
    from app.config import Settings


@dataclass(frozen=True)
class FrameScores:
    """One frame's scores, each a probability in [0, 1].

    fashion: how likely the frame is fashion in the broad sense of ruling C25:
        clothes, shoes, bags, jewellery and accessories, fabrics and prints,
        hair and makeup looks, design sketches, runway and shows, tailoring and
        studio behind-the-scenes, including Nigerian fashion (ankara, aso oke,
        adire, agbada, kaftan, gele, iro and buba, lace, beadwork).
    unsafe: how likely the frame shows each category in UNSAFE_CATEGORIES
        (`nudity_sexual`, `gore_violence`, `hate_symbols`). Every key present.
        Users are 13+, so score strictly: a model unsure about nudity says high.
    """

    fashion: float
    unsafe: Mapping[str, float]
    # Nudity cut for the two measurement photos (`capture`), which show a
    # standing body: the same probability scale, with a lower raw threshold
    # (docs/flows/upload-gate.md section 7). None where the model has none;
    # the gate then uses `unsafe["nudity_sexual"]`.
    capture_nudity: float | None = None

    def checked(self) -> "FrameScores":
        if not 0.0 <= self.fashion <= 1.0 or set(self.unsafe) != set(UNSAFE_CATEGORIES) or not all(0.0 <= v <= 1.0 for v in self.unsafe.values()):
            raise ValueError("classifier returned scores outside the FashionClassifier contract")
        if self.capture_nudity is not None and not 0.0 <= self.capture_nudity <= 1.0:
            raise ValueError("classifier returned scores outside the FashionClassifier contract")
        return self


@runtime_checkable
class FashionClassifier(Protocol):
    """What a model implements.

    version: names the weights and prompts, e.g. "siglip-base-2026-12"; it is
        stored with every decision.
    warm_up(): load weights; called once at startup, before any request.
    classify(frames): `frames` are RGB uint8 arrays shaped (height, width, 3),
        already rotated upright, at most 2048 px on the long edge; the model
        does its own resizing. Return one FrameScores per frame, same order,
        same length. Deterministic for the same pixels. The service calls it
        from a worker thread, at most CLASSIFY_CONCURRENCY at a time.
    """

    version: str

    def warm_up(self) -> None: ...

    def classify(self, frames: Sequence[np.ndarray]) -> list[FrameScores]: ...


def load(settings: "Settings") -> FashionClassifier:
    spec = settings.classifier.strip()
    if not spec:
        raise RuntimeError("CLASSIFIER is not set: the gate fails closed without a model (use CLASSIFIER=fake with TEST_MODE=true for tests)")
    if spec == "fake":
        if not settings.test_mode:
            raise RuntimeError("CLASSIFIER=fake is for tests and local TEST_MODE only; set TEST_MODE=true or configure a real classifier")
        from classifier.fake import FakeClassifier

        return FakeClassifier()
    module, _, factory = spec.partition(":")
    if not module or not factory:
        raise RuntimeError("CLASSIFIER must be 'fake' or 'package.module:factory'")
    classifier = getattr(importlib.import_module(module), factory)(settings)
    if not isinstance(classifier, FashionClassifier):
        raise RuntimeError(f"{spec} did not return a FashionClassifier (version, warm_up, classify)")
    return classifier
