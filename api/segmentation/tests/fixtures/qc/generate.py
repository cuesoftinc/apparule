"""The golden capture-QC set (docs/capture-qc.md section 6): synthetic photos and the detections the pose model is taken to return for them.

Run `make golden-qc` to rewrite the images and manifest.json beside this file. Every case is a pair of photos, front and side, each a recipe: the image
(size, brightness, blur, format) and what the detector finds in it (the pose it shows, how many people, which pose faults). The faults a recipe carries are
derived from it, so a fixture is never hand-labelled; `expect` is what the QC tables (capture-qc.md section 1 and 2) say the pipeline answers.
"""

import copy
import dataclasses
import json
import sys
import zlib
from pathlib import Path

import cv2
import numpy as np

ROOT = Path(__file__).resolve().parents[3]
HERE = Path(__file__).resolve().parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from pose.detector import Detection  # noqa: E402
from tests.conftest import person  # noqa: E402

POSES = ("front", "side")

# Table order, capture-qc.md section 1 then 2: the first fault a photo carries is the one reported.
ORDER = (
    "undecodable_image",
    "low_resolution",
    "poor_lighting",
    "blurry",
    "no_body",
    "multiple_bodies",
    "partial_body",
    "not_frontal",
    "not_side_profile",
    "camera_tilt",
    "arms_position",
    "too_far",
)

# Landmark index to (x, y), as a fraction of the image: nose 0, wrists 15 and 16, ankles 27 and 28.
FAULT_MOVES: dict[tuple[str, str], dict[str, list[float]]] = {
    ("front", "partial_body"): {"27": [0.58, 1.01], "28": [0.42, 1.01]},
    ("front", "camera_tilt"): {"0": [0.86, 0.12]},
    ("front", "arms_position"): {"15": [0.58, 0.53], "16": [0.42, 0.53]},
    ("front", "too_far"): {"27": [0.58, 0.40], "28": [0.42, 0.40]},
    ("side", "partial_body"): {"27": [0.57, 1.01], "28": [0.43, 1.01]},
    ("side", "camera_tilt"): {"0": [0.97, 0.12]},
    ("side", "arms_position"): {"15": [0.85, 0.53]},
    ("side", "too_far"): {"27": [0.57, 0.40], "28": [0.43, 0.40]},
}
POSE_FAULTS = ("partial_body", "camera_tilt", "arms_position", "too_far")


def recipe(shows: str, *, people: int = 1, faults=(), size=(600, 960), luma: int = 128, blur: bool = False, ext: str = "jpg", undecodable: bool = False, moves=None) -> dict:
    return {
        "shows": shows,
        "people": people,
        "faults": list(faults),
        "moves": moves or {},
        "image": {"size": list(size), "luma": luma, "blur": blur, "ext": ext, "undecodable": undecodable},
    }


def faults_of(pose: str, r: dict) -> list[str]:
    """The QC codes the photo carries for `pose`, in table order."""
    img, found = r["image"], []
    if img["undecodable"]:
        return ["undecodable_image"]
    if min(img["size"]) < 480:
        return ["low_resolution"]  # nothing after the resolution row runs
    if not 40 <= img["luma"] <= 215 and r["people"]:
        found.append("poor_lighting")
    if img["blur"] and r["people"]:
        found.append("blurry")
    if r["people"] == 0:
        found.append("no_body")
    if r["people"] > 1:
        found.append("multiple_bodies")
    found += [f for f in r["faults"] if f == "partial_body"]
    if r["shows"] != pose:
        found.append("not_frontal" if pose == "front" else "not_side_profile")
    found += [f for f in r["faults"] if f in ("camera_tilt", "arms_position", "too_far")]
    return sorted(found, key=ORDER.index)


def heal(pose: str, r: dict, fault: str) -> dict:
    """The recipe with `fault` gone and nothing else changed."""
    r = copy.deepcopy(r)
    img = r["image"]
    if fault == "undecodable_image":
        img["undecodable"] = False
    elif fault == "low_resolution":
        img["size"] = [600, 960]
    elif fault == "poor_lighting":
        img["luma"] = 128
    elif fault == "blurry":
        img["blur"] = False
    elif fault == "no_body" or fault == "multiple_bodies":
        r["people"] = 1
    elif fault in ("not_frontal", "not_side_profile"):
        r["shows"] = pose
    else:
        r["faults"].remove(fault)
    return r


def detection(r: dict) -> Detection:
    w, h = r["image"]["size"]
    if r["people"] == 0:
        return Detection(w, h, 0, [], None)
    moves: dict[str, list[float]] = {}
    for fault in r["faults"]:
        moves.update(FAULT_MOVES[(r["shows"], fault)])
    moves.update(r["moves"])
    d = person(r["shows"], size=(w, h), **{k: tuple(v) for k, v in moves.items()})
    return dataclasses.replace(d, people=r["people"])


def file_name(pose: str, r: dict) -> str:
    """The same picture is the same file, so the set holds each distinct photo once."""
    img = r["image"]
    if img["undecodable"]:
        return "not-an-image.bin"
    w, h = img["size"]
    scene = "landscape" if r["people"] == 0 else r["shows"]
    return f"{scene}-{w}x{h}-luma{img['luma']}{'-blurred' if img['blur'] else ''}.{img['ext']}"


def render(r: dict) -> bytes:
    img = r["image"]
    if img["undecodable"]:
        return b"This is not an image.\n"
    w, h = img["size"]
    rng = np.random.default_rng(zlib.crc32(json.dumps(img, sort_keys=True).encode()) ^ (r["people"] << 8))
    if r["people"] == 0:
        sky = np.linspace(190, 90, h)[:, None, None] * np.ones((1, w, 3))
        pic = np.clip(sky + rng.integers(-6, 6, size=(h, w, 3)), 0, 255).astype(np.uint8)
    else:
        mask = detection(r).mask
        texture = np.clip(img["luma"] + rng.integers(-40, 40, size=(h, w, 3)), 0, 255).astype(np.uint8)
        # A wall as bright as the person when that is out of range, so blur cannot pull the person back into range.
        pic = np.full((h, w, 3), 200 if 40 <= img["luma"] <= 215 else img["luma"], dtype=np.uint8)
        pic[mask] = texture[mask]
    if img["blur"]:
        pic = cv2.GaussianBlur(pic, (51, 51), 20)
    ok, buf = cv2.imencode("." + img["ext"], pic, [cv2.IMWRITE_JPEG_QUALITY, 75] if img["ext"] == "jpg" else [])
    assert ok
    return buf.tobytes()


def case(case_id: str, front: dict, side: dict, note: str) -> dict:
    """A capture and the answer the QC tables give it: the first fault in table order, front before side."""
    found = {p: faults_of(p, r) for p, r in zip(POSES, (front, side), strict=True)}
    first = next(((found[p][0], p) for p in POSES if found[p]), None)
    expect = {
        "status": "failed_qc" if first else "measured",
        "poses": {p: "failed" if found[p] else "accepted" for p in POSES},
    }
    if first:
        expect["qc"] = {"code": first[0], "pose": first[1]}
    return {"id": case_id, "note": note, "front": front, "side": side, "expect": expect}


def good(pose: str, **kw) -> dict:
    return recipe(pose, **kw)


def cases() -> list[dict]:
    f, s = good("front"), good("side")
    out: list[dict] = []

    # One photo per fail code, the other photo good: the good pose is reported accepted and left alone.
    out += [
        case("front-undecodable_image", recipe("front", undecodable=True), s, "a file that is no picture"),
        case("side-undecodable_image", f, recipe("side", undecodable=True), "a file that is no picture"),
        case("front-low_resolution", recipe("front", size=(300, 400)), s, "short edge 300 px, under 480"),
        case("side-low_resolution", f, recipe("side", size=(360, 480)), "short edge 360 px, under 480"),
        case("front-poor_lighting-dark", recipe("front", luma=12), s, "the person is far too dark"),
        case("front-poor_lighting-bright", recipe("front", luma=248), s, "the person is blown out"),
        case("side-poor_lighting-dark", f, recipe("side", luma=12), "the person is far too dark"),
        case("side-poor_lighting-bright", f, recipe("side", luma=248), "the person is blown out"),
        case("front-blurry", recipe("front", blur=True), s, "a soft photo"),
        case("side-blurry", f, recipe("side", blur=True), "a soft photo"),
        case("front-no_body", recipe("front", people=0), s, "a landscape with nobody in it"),
        case("side-no_body", f, recipe("side", people=0), "a landscape with nobody in it"),
        case("front-multiple_bodies", recipe("front", people=2), s, "two people in the frame"),
        case("side-multiple_bodies", f, recipe("side", people=2), "two people in the frame"),
        case("front-partial_body", recipe("front", faults=["partial_body"]), s, "the feet are out of frame"),
        case("side-partial_body", f, recipe("side", faults=["partial_body"]), "the feet are out of frame"),
        case("front-not_frontal", recipe("front") | {"shows": "side"}, s, "a side-on photo where the front one belongs"),
        case("side-not_side_profile", f, recipe("side") | {"shows": "front"}, "a face-on photo where the side one belongs"),
        case("front-camera_tilt", recipe("front", faults=["camera_tilt"]), s, "the camera is tipped past 15 degrees"),
        case("side-camera_tilt", f, recipe("side", faults=["camera_tilt"]), "the camera is tipped past 15 degrees"),
        case("front-arms_position", recipe("front", faults=["arms_position"]), s, "the arms are against the body"),
        case("side-arms_position", f, recipe("side", faults=["arms_position"]), "the near arm is held away from the hip"),
        case("front-too_far", recipe("front", faults=["too_far"]), s, "the body fills under 40% of the frame height"),
        case("side-too_far", f, recipe("side", faults=["too_far"]), "the body fills under 40% of the frame height"),
    ]

    # Several faults in one photo: the first in table order is the one reported.
    out += [
        case("front-first-image-row-wins", recipe("front", size=(300, 400), luma=12, blur=True), s, "low resolution hides every later row"),
        case(
            "front-blurry-before-pose-rows",
            recipe("front", blur=True, faults=["partial_body", "camera_tilt", "arms_position"]) | {"shows": "side"},
            s,
            "blurry outranks every pose fault",
        ),
        case("front-lighting-before-pose-rows", recipe("front", luma=248, faults=["partial_body", "arms_position"]), s, "poor lighting outranks every pose fault"),
        case("front-multiple_bodies-before-partial", recipe("front", people=2, faults=["partial_body", "camera_tilt", "arms_position"]), s, "two people outrank the pose faults"),
        case(
            "front-partial_body-first",
            recipe("front", faults=["partial_body", "camera_tilt", "arms_position"]) | {"shows": "side"},
            s,
            "partial_body, not_frontal, camera_tilt and arms_position at once",
        ),
        case("front-not_frontal-first", recipe("front", faults=["camera_tilt", "arms_position"]) | {"shows": "side"}, s, "not_frontal, camera_tilt and arms_position at once"),
        case("front-camera_tilt-first", recipe("front", faults=["camera_tilt", "arms_position"]), s, "camera_tilt and arms_position at once"),
        case("front-arms_position-first", recipe("front", faults=["arms_position", "too_far"]), s, "arms_position and too_far at once"),
        case(
            "side-blurry-before-pose-rows",
            f,
            recipe("side", blur=True, faults=["partial_body", "camera_tilt", "arms_position"]) | {"shows": "front"},
            "blurry outranks every pose fault",
        ),
        case(
            "side-partial_body-first",
            f,
            recipe("side", faults=["partial_body", "camera_tilt", "arms_position"]) | {"shows": "front"},
            "partial_body, not_side_profile, camera_tilt and arms_position at once",
        ),
        case(
            "side-not_side_profile-first",
            f,
            recipe("side", faults=["camera_tilt", "arms_position"]) | {"shows": "front"},
            "not_side_profile, camera_tilt and arms_position at once",
        ),
        case("side-camera_tilt-first", f, recipe("side", faults=["camera_tilt", "arms_position"]), "camera_tilt and arms_position at once"),
        case("side-arms_position-first", f, recipe("side", faults=["arms_position", "too_far"]), "arms_position and too_far at once"),
    ]

    # Both photos fail: the front one is reported, and both are marked failed so either can be retaken.
    out += [
        case("both-fail-front-reported", recipe("front", faults=["arms_position"]), recipe("side", faults=["too_far"]), "front arms_position and side too_far: front is reported"),
        case("both-fail-front-image-row-reported", recipe("front", blur=True), recipe("side", people=0), "front blurry and side no_body: front is reported"),
        case(
            "both-fail-front-read-first",
            recipe("front", faults=["too_far"]),
            recipe("side", size=(300, 400)),
            "front too_far outranks side low_resolution because the front is read first",
        ),
    ]

    # Five passing pairs, each different: size, brightness, framing, hips, arms.
    out += [
        case("pass-1-reference", f, s, "the reference figure"),
        case("pass-2-small-dim", good("front", size=(480, 768), luma=70), good("side", size=(480, 768), luma=70, moves={"15": [0.56, 0.53]}), "smallest accepted size, dim light"),
        case("pass-3-bright", good("front", luma=190), good("side", luma=190, moves={"0": [0.55, 0.12]}), "bright light, head a little forward"),
        case(
            "pass-4-wide-hips",
            good("front", size=(540, 864), moves={"23": [0.60, 0.52], "24": [0.40, 0.52], "0": [0.56, 0.12]}),
            good("side", size=(540, 864), moves={"0": [0.62, 0.12], "15": [0.59, 0.53]}),
            "hips wide for the shoulders, nose off centre, still under the tilt limit",
        ),
        case(
            "pass-5-narrow-hips-png",
            good("front", size=(500, 800), luma=100, ext="png", moves={"23": [0.565, 0.52], "24": [0.435, 0.52], "15": [0.75, 0.53], "16": [0.25, 0.53]}),
            good("side", size=(500, 800), luma=100, ext="png", moves={"15": [0.575, 0.53]}),
            "narrow hips, arms wide, PNG files",
        ),
    ]
    return out


def main() -> None:
    all_cases = cases()
    files: dict[str, bytes] = {}
    for c in all_cases:
        for pose in POSES:
            files.setdefault(file_name(pose, c[pose]), render(c[pose]))
    for old in HERE.glob("*"):
        if old.suffix in {".jpg", ".png", ".bin", ".json"}:
            old.unlink()
    for name, data in files.items():
        (HERE / name).write_bytes(data)
    manifest = {"schema": 1, "order": list(ORDER), "cases": all_cases}
    (HERE / "manifest.json").write_text(json.dumps(manifest, indent=1, sort_keys=False) + "\n", encoding="utf-8")
    print(f"{len(all_cases)} cases, {len(files)} images, {sum(map(len, files.values())) // 1024} KiB")


if __name__ == "__main__":
    main()
