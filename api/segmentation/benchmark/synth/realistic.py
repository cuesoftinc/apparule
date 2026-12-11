"""Training arrays from synthetic Anny captures that vary like real ones: body shapes of every build, clothes, poses, lenses and segmentation errors.

    python -m benchmark.synth.realistic OUT.npz --count 20000 --seed 20261209 [--workers 8] [--photo-fraction 0.25] [--start 0]

Each subject is one Anny body (taped with the arms hanging, the truth) drawn over the widest shapes the estimator's BodyBuilder allows, posed for a front
and a side view (arms and legs at their own angles, the body turned a little), dressed (skin tight to loose), seen by its own lens, camera height and
distance, and turned into the two views' features: either a person mask degraded like a segmenter's, whose landmarks MediaPipe reads off the silhouette
(the way the BodyM harness reads them), or a shaded photo through the service's own pose detection and segmentation (`--photo-fraction` of the subjects).
The body's mass is stored beside the truth, the weight a person would type. Shards of 500 subjects are written beside OUT.npz so an interrupted run resumes.
Needs torch, anny and mediapipe (requirements-benchmark.txt). Everything written is SYNTHETIC; the arrays live outside the repository.
"""

import argparse
import sys
import time
from dataclasses import replace
from pathlib import Path

import numpy as np
import torch

from anny_fit.body import ARM_BONES, rotation_matrices
from anny_fit.dataset import PARAMS, SEXES, Arrays
from anny_fit.features import raw_features
from benchmark.body_truth import MeasureError
from benchmark.fields import ALL_NAMES, out_of_range
from benchmark.synth import variety as V
from benchmark.synth.generate import TRAIN_WIDE, Profile, hanging_pose, sample_params
from benchmark.synth.render import Look, render

PROFILE = replace(TRAIN_WIDE, name="train-real", bmi=(13.5, 46.0), weight=(0.0, 3.3), slack=0.6)
LIMB_BONES = (*ARM_BONES, "upperleg01.L", "lowerleg01.L", "upperleg01.R", "lowerleg01.R")
CHAINS = {"arm": ("upperarm01", "lowerarm01", "wrist"), "leg": ("upperleg01", "lowerleg01", "foot")}
SHARD = 500
REFINE_EVERY = 5  # one subject in this many keeps its masks and landmarks, for the residual ceiling
PHOTO_SIZE = (960, 1280)
_W: dict = {}


def direction(side: str, abduction_deg: float, forward_deg: float = 0.0) -> np.ndarray:
    """A limb's unit direction in the body's frame (x its left, front -y, z up), `abduction_deg` out sideways and `forward_deg` swung forward."""
    a, f = np.radians(abduction_deg), np.radians(forward_deg)
    d = np.array([(1 if side == "L" else -1) * np.sin(a), -np.sin(f), -np.cos(a) * np.cos(f)])
    return d / np.linalg.norm(d)


def limb_pose(model, shape: dict[str, torch.Tensor], pose: V.Pose, steps: int = 40) -> dict[str, torch.Tensor]:
    """Rotations that put both arms and both legs on the directions of `pose` (each upper segment, then the forearm a little further forward)."""
    _, pheno, loc, facial = model.get_tensor_inputs(None, shape, None, None)
    with torch.no_grad():
        bones = model.get_rest_model(model._get_phenotype_blendshape_coefficients(pheno, loc, facial))["rest_bone_poses"]
    targets, chains = [], []
    for k, side in enumerate("LR"):
        for limb, (up, low, end) in CHAINS.items():
            chains.append([model.bone_labels.index(f"{b}.{side}") for b in (up, low, end)])
            if limb == "arm":
                upper = direction(side, pose.arm_deg[k], pose.arm_forward_deg[k])
                lower = direction(side, pose.arm_deg[k], pose.arm_forward_deg[k] + pose.elbow_bend_deg[k])
            else:
                upper = lower = direction(side, pose.leg_deg[k])
            targets.append((upper, lower))
    t = torch.tensor(np.array(targets), dtype=torch.float32)  # (limbs, 2, 3)
    rv = torch.zeros(bones.shape[0], len(LIMB_BONES), 3, requires_grad=True)
    opt = torch.optim.Adam([rv], lr=0.08)
    for _ in range(steps):
        opt.zero_grad()
        mats = dict(zip(LIMB_BONES, rotation_matrices(rv).unbind(dim=1), strict=True))
        _, poses = model.get_bone_transforms(mats, bones)
        loss = 0.0
        for c, (idx, tgt) in enumerate(zip(chains, t, strict=True)):
            heads = poses[:, idx, :3, 3]
            for seg, want in ((heads[:, 1] - heads[:, 0], tgt[0]), (heads[:, 2] - heads[:, 1], tgt[1])):
                loss = loss + (1 - torch.cosine_similarity(seg, want.expand_as(seg), dim=-1)).sum()
        loss.backward()
        opt.step()
    return dict(zip(LIMB_BONES, rotation_matrices(rv.detach()).unbind(dim=1), strict=True))


def limb_masks(bodies) -> dict[str, np.ndarray]:
    """Per vertex: True when most of its skinning weight is on a forearm (`lowerarm`) or a shin (`lowerleg`)."""
    w, idx = bodies.model.vertex_bone_weights.numpy(), bodies.model.vertex_bone_indices.numpy()
    out = {}
    for name, part in (("lowerarm", ("lowerarm", "wrist", "finger", "metacarpal")), ("lowerleg", ("lowerleg", "foot", "toe"))):
        is_part = np.array([any(p in lab for p in part) for lab in bodies.labels])
        out[name] = (w * is_part[idx]).sum(axis=1) > 0.5
    return out


def detection_of_silhouette(landmarker, mask: np.ndarray):
    """MediaPipe's landmarks read off the mask drawn black on white, as the BodyM harness does; None when it finds nobody."""
    import mediapipe as mp

    from pose.detector import Detection, Landmark

    img = np.where(mask, 0, 255).astype(np.uint8)
    res = landmarker.detect(mp.Image(image_format=mp.ImageFormat.SRGB, data=np.stack([img] * 3, -1)))
    if not res.pose_landmarks:
        return None
    h, w = mask.shape
    lms = [Landmark(float(p.x), float(p.y), float(p.z), float(p.visibility or 0.0)) for p in res.pose_landmarks[0]]
    return Detection(w, h, len(res.pose_landmarks), lms, mask)


def _init(seed: int, photo_fraction: float, refine_dir: str | None = None) -> None:
    from mediapipe.tasks import python
    from mediapipe.tasks.python import vision

    from benchmark.synth.anny_body import AnnyBodies
    from pose.detector import PoseAnalyzer

    torch.set_num_threads(1)
    here = Path(__file__).resolve().parent.parent.parent
    _W["bodies"] = bodies = AnnyBodies(phenotypes="all")
    _W["limbs"] = limb_masks(bodies)
    _W["landmarker"] = vision.PoseLandmarker.create_from_options(
        vision.PoseLandmarkerOptions(base_options=python.BaseOptions(model_asset_path=str(here / "pose_landmarker.task")), running_mode=vision.RunningMode.IMAGE, num_poses=2)
    )
    _W["analyzer"] = PoseAnalyzer(str(here / "pose_landmarker.task"), str(here / "selfie_segmenter.tflite"))
    _W["seed"], _W["photo"], _W["refine"] = seed, photo_fraction, refine_dir


def draw_body(rng: np.random.Generator, template: str, profile: Profile = PROFILE):
    """One body that can be taped and reads inside the vault's advisory range: (params, stature, truth cm, mass kg), or None after 40 draws."""
    bodies = _W["bodies"]
    for _ in range(40):
        params, stature = sample_params(rng, template, profile)
        params = bodies.fit_height(params, stature)
        rest = bodies.build(params)
        with torch.no_grad():
            bmi = float(bodies.anthro(torch.tensor(rest.vertices, dtype=torch.float32)[None])["bmi"][0])
        if not profile.bmi[0] <= bmi <= profile.bmi[1]:
            continue
        try:
            tape = bodies.tape(bodies.build(params, hanging_pose(bodies, params)))
            truth = tape.measure(template)
        except MeasureError:
            continue
        if out_of_range(truth.cm, profile.slack):
            continue
        mass = float(bodies.anthro.mass(torch.tensor(rest.vertices, dtype=torch.float32)[None])[0])
        return params, tape.stature * 100, truth.cm, mass
    return None


def save_refine_inputs(folder: Path, dets) -> None:
    """The two masks and the landmarks of a subject, so the training can fit the body to them (anny_fit.evaluate reads them back with `saved_detections`)."""
    import cv2

    folder.mkdir(parents=True, exist_ok=True)
    for view, det in zip(("front", "side"), dets, strict=True):
        cv2.imwrite(str(folder / f"{view}.png"), det.mask.astype(np.uint8) * 255)
    np.savez_compressed(folder / "landmarks.npz", **{v: np.array([[p.x, p.y, p.z, p.visibility] for p in d.landmarks]) for v, d in zip(("front", "side"), dets, strict=True)})


def one(i: int):
    """Subject number i: (id, sex, stature, raw features, measures, params, arm_deg, mass) or None when the subject could not be drawn or read."""
    seed, bodies = _W["seed"], _W["bodies"]
    template = "women" if i % 2 == 0 else "men"
    rng = np.random.default_rng([seed, i])
    drawn = draw_body(rng, template)
    if drawn is None:
        return None
    params, stature, cm, mass = drawn
    clothes = V.draw_clothes(rng)
    photo = rng.random() < _W["photo"]
    dets, arm_deg = [], []
    for view in ("front", "side"):
        pose = V.draw_pose(rng, view)
        body = bodies.build(params, limb_pose(bodies.model, bodies._shape(params), pose))
        verts = V.turned(V.clothed(body.vertices, bodies.faces, bodies.region, _W["limbs"], clothes, rng), pose.yaw_deg)
        look = V.draw_camera(rng)
        if photo:
            skin, top, bottom = (tuple(int(c) for c in rng.integers(40, 235, 3)) for _ in range(3))
            look = replace(look, skin_bgr=skin, top_bgr=top, bottom_bgr=bottom, noise_sigma=float(rng.uniform(1, 5)))
            image = render(verts, bodies.faces, view, bodies.region, look, PHOTO_SIZE, int(rng.integers(1 << 31)))
            det = _W["analyzer"].analyze(image)
            if det.people == 0 or det.mask is None or not det.mask.any():
                return None
        else:
            mask = V.degrade(V.silhouette(verts, bodies.faces, view, look), rng, view)
            if not mask.any():
                return None
            det = detection_of_silhouette(_W["landmarker"], mask)
            if det is None:
                return None
        dets.append(det)
        arm_deg.append(float(np.mean(pose.arm_deg)))
    name = f"{'p' if photo else 's'}{i:06d}_{template}"
    if _W["refine"] and not photo and i % REFINE_EVERY == 0:
        save_refine_inputs(Path(_W["refine"]) / name, dets)
    return (
        name,
        SEXES.index(template),
        stature,
        raw_features(*dets),
        [float(cm.get(n, np.nan)) for n in ALL_NAMES],
        [float(params[k]) for k in PARAMS],
        arm_deg,
        mass,
    )


def shard(indices: list[int]) -> Arrays:
    rows = [r for r in map(one, indices) if r is not None]
    return Arrays(
        [r[0] for r in rows], np.array([r[1] for r in rows]), np.array([r[2] for r in rows]), np.stack([r[3] for r in rows]),
        np.array([r[4] for r in rows]), np.array([r[5] for r in rows]), np.array([r[6] for r in rows]), np.array([r[7] for r in rows]),
    )  # fmt: skip


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("out", type=Path)
    ap.add_argument("--count", type=int, default=2000)
    ap.add_argument("--start", type=int, default=0)
    ap.add_argument("--seed", type=int, default=20261209)
    ap.add_argument("--workers", type=int, default=4)
    ap.add_argument("--photo-fraction", type=float, default=0.25)
    args = ap.parse_args(argv)
    folder = args.out.with_suffix("")
    folder.mkdir(parents=True, exist_ok=True)
    jobs = [(s, min(s + SHARD, args.start + args.count)) for s in range(args.start, args.start + args.count, SHARD)]
    todo = [j for j in jobs if not (folder / f"shard_{j[0]:07d}.npz").exists()]
    started = time.time()
    import multiprocessing as mp

    with mp.get_context("spawn").Pool(args.workers, _init, (args.seed, args.photo_fraction, str(folder / "refine"))) as pool:
        for job, res in zip(todo, pool.imap(_shard_to_file, [(j, str(folder)) for j in todo])):
            print(f"shard {job[0]}: {res} subjects, {time.time() - started:.0f} s", file=sys.stderr, flush=True)
    parts = [Arrays.load(folder / f"shard_{j[0]:07d}.npz") for j in jobs]
    Arrays.join(parts).save(args.out)
    print(f"{sum(len(p) for p in parts)} subjects of {args.count} drawn into {args.out}", file=sys.stderr)
    return 0


def _shard_to_file(arg: tuple[tuple[int, int], str]) -> int:
    (start, stop), folder = arg
    arrays = shard(list(range(start, stop)))
    arrays.save(Path(folder) / f"shard_{start:07d}.npz")
    return len(arrays)


if __name__ == "__main__":
    raise SystemExit(main())
