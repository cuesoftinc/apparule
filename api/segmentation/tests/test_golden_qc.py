"""Golden capture-QC set (docs/capture-qc.md section 6): synthetic photos in tests/fixtures/qc, one pair per case, run through the production pipeline.

The photos are files, so the image rows (decode, resolution, lighting, blur) run on real pixels; the pose model is stood in for by the detection each
photo's recipe describes. Each case's expected answer is what the QC tables say, and is checked three ways: against the pipeline, against table order
over the faults the recipe carries, and by healing the reported fault one at a time and watching the next one in table order take its place.
"""

import json
from collections import Counter
from pathlib import Path

import pytest

from kafka import topics
from pipeline import CapturePipeline
from tests.conftest import CONTRACT_DIR, FakeAnalyzer, example
from tests.fixtures.qc import generate as golden

DIR = Path(__file__).resolve().parent / "fixtures" / "qc"
MANIFEST = json.loads((DIR / "manifest.json").read_text(encoding="utf-8"))
CASES = {c["id"]: c for c in MANIFEST["cases"]}

# The codes the production pipeline's QC tables can answer. The schema also names not_measurable (the Anny estimator's refusal, tests/test_anny_fit.py)
# and pipeline_busy (common's sweep, api/common/internal/sweep): neither comes from a photo.
NOT_FROM_A_PHOTO = {"not_measurable", "pipeline_busy"}
BEFORE_DETECTION = {"undecodable_image", "low_resolution"}


async def run_pair(store, front: dict, side: dict, *, from_files: bool = False) -> dict:
    """The pipeline on a pair of recipes: the photos as bytes in the store (the committed files, or a fresh render), the detector standing in for the pose model."""
    msg = example("capture.ready")["data"]
    queue = []
    for pose, r in (("front", front), ("side", side)):
        photo = (DIR / golden.file_name(pose, r)).read_bytes() if from_files else golden.render(r)
        store.objects[msg["poses"][pose]["object"]["key"]] = photo
        if not set(golden.faults_of(pose, r)) & BEFORE_DETECTION:
            queue.append(golden.detection(r))
    return await CapturePipeline(store, FakeAnalyzer(*queue)).run(msg)


@pytest.mark.parametrize("case_id", CASES)
async def test_the_pipeline_answers_what_the_qc_tables_say(case_id, store, contract):
    case = CASES[case_id]
    result = await run_pair(store, case["front"], case["side"], from_files=True)
    contract.validate_data(topics.CAPTURE_MEASURED, result)
    expect = case["expect"]
    assert result["status"] == expect["status"], case["note"]
    assert result["poses"] == expect["poses"], case["note"]
    assert result.get("qc") == expect.get("qc"), case["note"]
    if expect["status"] == "measured":
        assert [m["name"] for m in result["measurements"]] == [m["name"] for m in example("capture.ready")["data"]["measures"]]


@pytest.mark.parametrize("case_id", CASES)
def test_the_expected_answer_is_the_first_fault_in_table_order(case_id):
    """The manifest's answer is the table's: the first fault in table order, the front photo read before the side one."""
    case = CASES[case_id]
    found = {p: golden.faults_of(p, case[p]) for p in golden.POSES}
    for faults in found.values():
        assert faults == sorted(faults, key=MANIFEST["order"].index)
    first = next(((found[p][0], p) for p in golden.POSES if found[p]), None)
    assert case["expect"].get("qc") == ({"code": first[0], "pose": first[1]} if first else None)
    assert case["expect"]["poses"] == {p: "failed" if found[p] else "accepted" for p in golden.POSES}


@pytest.mark.parametrize("pose", golden.POSES)
@pytest.mark.parametrize("case_id", [c for c in CASES if "-first" in c or "-before-" in c or "-row-wins" in c])
async def test_healing_the_reported_fault_reveals_the_next_in_table_order(case_id, pose, store):
    """First-failure-only reporting: a photo with several faults reports one, and fixing it reports the next, down to a photo that passes."""
    r = CASES[case_id][pose]
    if not golden.faults_of(pose, r):
        pytest.skip("this case's other photo carries the faults")
    other, kept = golden.good("side" if pose == "front" else "front"), "side" if pose == "front" else "front"
    steps = 0
    while True:
        remaining = golden.faults_of(pose, r)
        result = await run_pair(store, *((r, other) if pose == "front" else (other, r)))
        if not remaining:
            assert result["status"] == "measured" and steps >= 1
            return
        assert result["qc"] == {"code": remaining[0], "pose": pose}, (case_id, remaining)
        assert result["poses"][pose] == "failed" and result["poses"][kept] == "accepted"
        r, steps = golden.heal(pose, r, remaining[0]), steps + 1


def test_every_fail_code_has_a_photo_for_each_pose_it_applies_to():
    schema = json.loads((Path(CONTRACT_DIR) / "defs.schema.json").read_text(encoding="utf-8"))
    codes = set(schema["$defs"]["qc_code"]["enum"]) - NOT_FROM_A_PHOTO
    assert codes == set(golden.ORDER), "a QC code was added or removed: the golden set and its table order must follow"
    for pose, never in (("front", "not_side_profile"), ("side", "not_frontal")):
        carried = {c["expect"]["qc"]["code"] for c in CASES.values() if c["expect"].get("qc", {}).get("pose") == pose}
        applies = set(golden.ORDER) - {never}
        assert carried >= applies, f"{pose}: no fixture for {sorted(applies - carried)}"


def test_there_are_five_passing_photos_per_pose_and_each_is_a_different_photo():
    passing = [c for c in CASES.values() if c["expect"]["status"] == "measured"]
    for pose in golden.POSES:
        assert len({json.dumps(c[pose], sort_keys=True) for c in passing}) >= 5, pose
        assert all(c["expect"]["poses"][pose] == "accepted" for c in passing)


def test_a_failing_second_photo_leaves_the_first_accepted_and_the_reverse():
    for case_id, kept, failed in (("side-too_far", "front", "side"), ("front-too_far", "side", "front")):
        expect = CASES[case_id]["expect"]
        assert expect["poses"][kept] == "accepted" and expect["poses"][failed] == "failed"
        assert expect["qc"]["pose"] == failed


def test_the_set_holds_exactly_the_files_the_manifest_names_and_says_where_they_came_from():
    named = {golden.file_name(p, c[p]) for c in CASES.values() for p in golden.POSES}
    on_disk = {p.name for p in DIR.iterdir() if p.suffix in {".jpg", ".png", ".bin"}}
    assert named == on_disk
    readme = (DIR / "README.md").read_text(encoding="utf-8").lower()
    assert "synthetic" in readme and "no real person" in readme and "licence" in readme
    kinds = Counter(c["expect"]["status"] for c in CASES.values())
    assert kinds["measured"] >= 5 and kinds["failed_qc"] >= len(golden.ORDER)


def test_the_committed_manifest_is_what_the_generator_writes():
    assert json.dumps(golden.cases(), sort_keys=True) == json.dumps(MANIFEST["cases"], sort_keys=True)
