"""The fitted Anny body: phenotype parameters to a mesh, its tape measures and its files (.obj, .glb).

The tape is benchmark/body_truth.py, the same code that tapes the synthetic truth, on a body posed with its arms out at the
angle the front photo shows. The mesh files are the rest pose, which is what a garment is draped on.
Needs torch and anny (requirements-benchmark.txt); the default topology only (ruling C5).
"""

from dataclasses import dataclass
from pathlib import Path

import numpy as np

from benchmark.body_truth import BodyTape, MeasureError
from benchmark.synth.anny_body import AnnyBodies, Body, arm_pose

# Parameters the fit predicts (the height is solved from the stature, the gender comes from the template's sex).
FITTED = ("age", "muscle", "weight", "proportions", "cupsize", "firmness", "african", "asian")
GENDER = {"women": 0.95, "men": 0.05}
RANGES = {"age": (0.0, 1.0), "muscle": (0.0, 1.0), "weight": (0.0, 3.0), "proportions": (0.0, 1.0), "cupsize": (0.0, 1.0), "firmness": (0.0, 1.0)}


@dataclass
class FittedBody:
    params: dict[str, float]  # every Anny phenotype parameter, the height included: enough to rebuild the body
    stature_cm: float
    body: Body  # posed as the front photo
    tape: BodyTape | None  # None when the body could not be taped

    def measures(self, sex: str) -> dict[str, float] | None:
        if self.tape is None:
            return None
        try:
            return self.tape.measure(sex).cm
        except MeasureError:
            return None


class BodyBuilder:
    def __init__(self) -> None:
        self.bodies = AnnyBodies(phenotypes="all")

    def phenotype(self, sex: str, fitted: dict[str, float]) -> dict[str, float]:
        """The full parameter set for a sex from the fitted ones: clipped to the model's trained ranges, race shares summing to one."""
        p = {"gender": GENDER[sex], "height": 0.5}
        for k in ("age", "muscle", "weight", "proportions", "cupsize", "firmness"):
            lo, hi = RANGES[k]
            p[k] = float(np.clip(fitted[k], lo, hi))
        race = np.clip([fitted["african"], fitted["asian"], 1.0 - fitted["african"] - fitted["asian"]], 0.0, None)
        race = race / race.sum() if race.sum() > 0 else np.full(3, 1 / 3)
        p["african"], p["asian"], p["caucasian"] = (float(x) for x in race)
        return p

    def build(self, sex: str, fitted: dict[str, float], stature_cm: float, front_deg: float) -> FittedBody:
        params = self.bodies.fit_height(self.phenotype(sex, fitted), stature_cm)
        body = self.bodies.build(params, arm_pose(self.bodies, params, front_deg))
        try:
            tape = self.bodies.tape(body)
        except Exception:  # a body the waist ring cannot be read on: no tape, the caller falls back
            tape = None
        return FittedBody(params, float(np.ptp(body.vertices[:, 2]) * 100), body, tape)

    def rest(self, params: dict[str, float]) -> tuple[np.ndarray, np.ndarray]:
        """The rest-pose mesh (vertices in metres, z up, the front facing -y; triangle faces) of a parameter set."""
        body = self.bodies.build(params)
        return body.vertices, self._triangles()

    def posed(self, params: dict[str, float], abduction_deg: float) -> np.ndarray:
        return self.bodies.build(params, arm_pose(self.bodies, params, abduction_deg)).vertices

    def _triangles(self) -> np.ndarray:
        faces = self.bodies.faces
        return faces if faces.shape[1] == 3 else np.concatenate([faces[:, [0, 1, 2]], faces[:, [0, 2, 3]]])


def write_obj(path: Path, vertices: np.ndarray, faces: np.ndarray) -> None:
    lines = [f"v {x:.5f} {y:.5f} {z:.5f}" for x, y, z in vertices] + [f"f {a + 1} {b + 1} {c + 1}" for a, b, c in faces]
    Path(path).write_text("\n".join(lines) + "\n", encoding="utf-8")


def write_glb(path: Path, vertices: np.ndarray, faces: np.ndarray) -> None:
    """A binary glTF, y up as glTF requires (the body's z up is rotated, the front then faces +z)."""
    import trimesh

    v = np.stack([vertices[:, 0], vertices[:, 2], -vertices[:, 1]], axis=1)
    mesh = trimesh.Trimesh(vertices=v, faces=faces, process=False)
    Path(path).write_bytes(trimesh.exchange.gltf.export_glb(trimesh.Scene(mesh)))
