import cv2
import numpy as np
import pytest

from kafka import topics
from pipeline import CapturePipeline
from tests.conftest import FakeAnalyzer, example, person


def _photo() -> bytes:
    rng = np.random.default_rng(7)
    img = np.clip(128 + rng.integers(-40, 40, size=(1600, 1000, 3)), 0, 255).astype(np.uint8)
    return cv2.imencode(".jpg", img)[1].tobytes()


def _ready(store, *, poses=("front", "side")) -> dict:
    msg = example("capture.ready")["data"]
    for pose in poses:
        store.objects[msg["poses"][pose]["object"]["key"]] = _photo()
    return msg


async def test_measures_every_template_measure(store, contract):
    msg = _ready(store)
    result = await CapturePipeline(store, FakeAnalyzer(person("front"), person("side"))).run(msg)
    contract.validate_data(topics.CAPTURE_MEASURED, result)
    assert result["status"] == "measured"
    assert result["poses"] == {"front": "accepted", "side": "accepted"}
    assert [m["name"] for m in result["measurements"]] == [m["name"] for m in msg["measures"]]
    assert result["attempt"] == msg["attempt"] and result["method"] == "mediapipe_2d_v2"


async def test_side_failure_keeps_the_front_pose(store, contract):
    msg = _ready(store)
    result = await CapturePipeline(store, FakeAnalyzer(person("front"), person("front"))).run(msg)
    contract.validate_data(topics.CAPTURE_MEASURED, result)
    assert result["status"] == "failed_qc"
    assert result["qc"] == {"code": "not_side_profile", "pose": "side"}
    assert result["poses"] == {"front": "accepted", "side": "failed"}
    assert "measurements" not in result


async def test_front_failure_is_reported_first(store):
    msg = _ready(store)
    result = await CapturePipeline(store, FakeAnalyzer(person("side"), person("front"))).run(msg)
    assert result["qc"] == {"code": "not_frontal", "pose": "front"}
    assert result["poses"] == {"front": "failed", "side": "failed"}


async def test_undecodable_image_fails_its_pose(store):
    msg = _ready(store)
    store.objects[msg["poses"]["side"]["object"]["key"]] = b"garbage"
    result = await CapturePipeline(store, FakeAnalyzer(person("front"))).run(msg)
    assert result["qc"] == {"code": "undecodable_image", "pose": "side"}
    assert result["poses"]["front"] == "accepted"


async def test_missing_image_fails_without_qc(store, contract):
    msg = _ready(store, poses=("front",))
    result = await CapturePipeline(store, FakeAnalyzer()).run(msg)
    contract.validate_data(topics.CAPTURE_MEASURED, result)
    assert result["status"] == "failed" and result["error_code"] == "image_missing"


def test_a_capture_the_pipeline_kept_failing_on_gets_a_failed_result(store, contract):
    msg = example("capture.ready")["data"]
    result = CapturePipeline(store, FakeAnalyzer()).failed(msg)
    contract.validate_data(topics.CAPTURE_MEASURED, result)
    assert result["status"] == "failed" and result["error_code"] == "pipeline_error"
    assert (result["session_id"], result["attempt"]) == (msg["session_id"], msg["attempt"])


async def test_unknown_measure_is_skipped(store):
    msg = _ready(store)
    msg["measures"] = msg["measures"][:2] + [{"name": "wingspan_of_cape", "min": 1, "max": 2}]
    result = await CapturePipeline(store, FakeAnalyzer(person("front"), person("side"))).run(msg)
    assert [m["name"] for m in result["measurements"]] == [m["name"] for m in msg["measures"][:2]]


def _soft_photo() -> bytes:
    """Smooth enough that the Laplacian variance on any region is below the blur threshold."""
    img = cv2.GaussianBlur(np.clip(128 + np.random.default_rng(7).integers(-40, 40, size=(1600, 1000, 3)), 0, 255).astype(np.uint8), (51, 51), 20)
    return cv2.imencode(".jpg", img)[1].tobytes()


def _flat(d):
    """A pose with a silhouette under it that lies flat, 8% of the frame tall: what the pose model reports on some rocks."""
    for lm in d.landmarks:
        lm.y = 0.25 + (lm.y - 0.25) * 0.1
    return d


def _no_silhouette(d):
    d.mask = np.zeros_like(d.mask)
    return d


@pytest.mark.parametrize("scenery", [_flat, _no_silhouette], ids=["lying_flat", "no_silhouette"])
@pytest.mark.parametrize("pose", ["front", "side"])
async def test_scenery_where_the_detector_finds_a_figure_is_told_no_body_never_blurry_or_partial_body(store, scenery, pose):
    """The Valley, iMac Green and Beach Light wallpapers: a person-shaped pose in a smooth, silhouette-less or flat picture."""
    msg = _ready(store)
    store.objects[msg["poses"][pose]["object"]["key"]] = _soft_photo()
    views = (scenery(person("front")), person("side")) if pose == "front" else (person("front"), scenery(person("side")))
    result = await CapturePipeline(store, FakeAnalyzer(*views)).run(msg)
    assert result["status"] == "failed_qc" and result["qc"] == {"code": "no_body", "pose": pose}


async def test_a_real_person_who_is_blurry_or_cropped_still_gets_that_copy(store):
    msg = _ready(store)
    store.objects[msg["poses"]["front"]["object"]["key"]] = _soft_photo()
    blurry = await CapturePipeline(store, FakeAnalyzer(person("front"), person("side"))).run(msg)
    assert blurry["qc"] == {"code": "blurry", "pose": "front"}
    msg = _ready(store)
    cropped = person("front")
    cropped.landmarks[27].visibility = cropped.landmarks[28].visibility = 0.1
    partial = await CapturePipeline(store, FakeAnalyzer(cropped, person("side"))).run(msg)
    assert partial["qc"] == {"code": "partial_body", "pose": "front"}


async def test_a_result_without_weight_is_marked_and_one_with_weight_is_not(store, contract):
    without = await CapturePipeline(store, FakeAnalyzer(person("front"), person("side"))).run(_ready(store))
    contract.validate_data(topics.CAPTURE_MEASURED, without)
    assert without["meta"]["weight_missing"] is True
    msg = {**_ready(store), "weight_kg": 70.0}
    contract.validate_data(topics.CAPTURE_READY, msg)
    with_weight = await CapturePipeline(store, FakeAnalyzer(person("front"), person("side"))).run(msg)
    contract.validate_data(topics.CAPTURE_MEASURED, with_weight)
    assert with_weight["meta"]["weight_missing"] is False
    by_name = lambda r: {m["name"]: m["confidence"] for m in r["measurements"]}  # noqa: E731
    assert by_name(without)["waist"] < by_name(with_weight)["waist"]


FACE = {"3": (0.47, 0.11), "6": (0.53, 0.11), "7": (0.45, 0.115), "8": (0.55, 0.115), "9": (0.49, 0.14), "10": (0.51, 0.14)}


async def test_the_front_photos_skin_tone_is_reported_and_a_photo_with_no_reading_reports_none(store, contract):
    from body3d.params import SKIN_TONES

    msg = _ready(store)
    photo = cv2.imdecode(np.frombuffer(_photo(), np.uint8), cv2.IMREAD_COLOR)
    photo[128:272, 460:540] = SKIN_TONES["deep"][::-1]  # the head, in deep skin
    store.objects[msg["poses"]["front"]["object"]["key"]] = cv2.imencode(".jpg", photo)[1].tobytes()
    result = await CapturePipeline(store, FakeAnalyzer(person("front", **FACE), person("side"))).run(msg)
    contract.validate_data(topics.CAPTURE_MEASURED, result)
    assert result["status"] == "measured" and result["meta"]["skin_tone"] == "deep"

    # Noise over the face is no reading: the key is left out and the capture still measures.
    plain = await CapturePipeline(store, FakeAnalyzer(person("front"), person("side"))).run(_ready(store))
    contract.validate_data(topics.CAPTURE_MEASURED, plain)
    assert plain["status"] == "measured" and "skin_tone" not in plain["meta"]
