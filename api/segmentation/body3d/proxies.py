"""MakeHuman proxy meshes (hair, eyebrows, eyelashes, eyes) fitted to an Anny body.

A proxy is a plain mesh plus an `.mhclo` file giving, for each proxy vertex, three base-mesh
vertices, barycentric weights and an offset scaled by the body's local size. Anny shares the
MakeHuman base mesh, so the same files fit an Anny body of any shape.
"""

from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path

import numpy as np


@dataclass
class Proxy:
    name: str
    obj_vertices: np.ndarray
    uv: np.ndarray
    faces: np.ndarray  # (F, 3) into obj_vertices
    face_uv: np.ndarray  # (F, 3) into uv
    ref: np.ndarray  # (V, 3) int base vertex indices
    weights: np.ndarray  # (V, 3)
    offsets: np.ndarray  # (V, 3)
    scale_refs: dict[str, tuple[int, int, float]]
    material_file: str | None
    directory: Path


def parse_mhclo(path: Path) -> dict:
    scales: dict[str, tuple[int, int, float]] = {}
    refs, weights, offsets = [], [], []
    material = None
    obj_file = None
    in_verts = False
    for raw in path.read_text(encoding="utf-8", errors="replace").splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split()
        if not in_verts:
            if parts[0] in ("x_scale", "y_scale", "z_scale"):
                scales[parts[0][0]] = (int(parts[1]), int(parts[2]), float(parts[3]))
            elif parts[0] == "material":
                material = parts[1]
            elif parts[0] == "obj_file":
                obj_file = parts[1]
            elif parts[0] == "verts":
                in_verts = True
            continue
        if parts[0] in ("delete_verts", "delete", "z_depth", "max_pole", "subdivide"):
            break
        if len(parts) == 1:
            refs.append([int(parts[0])] * 3)
            weights.append([1.0, 0.0, 0.0])
            offsets.append([0.0, 0.0, 0.0])
        elif len(parts) >= 9:
            refs.append([int(parts[0]), int(parts[1]), int(parts[2])])
            weights.append([float(parts[3]), float(parts[4]), float(parts[5])])
            offsets.append([float(parts[6]), float(parts[7]), float(parts[8])])
    return {
        "scales": scales,
        "ref": np.array(refs, dtype=np.int64),
        "weights": np.array(weights, dtype=np.float64),
        "offsets": np.array(offsets, dtype=np.float64),
        "material": material,
        "obj_file": obj_file,
    }


def parse_obj(path: Path) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    verts, uvs, faces, face_uv = [], [], [], []
    for raw in path.read_text(encoding="utf-8", errors="replace").splitlines():
        if raw.startswith("v "):
            verts.append([float(x) for x in raw.split()[1:4]])
        elif raw.startswith("vt "):
            uvs.append([float(x) for x in raw.split()[1:3]])
        elif raw.startswith("f "):
            corners = []
            for token in raw.split()[1:]:
                pieces = token.split("/")
                corners.append((int(pieces[0]) - 1, int(pieces[1]) - 1 if len(pieces) > 1 and pieces[1] else 0))
            for k in range(1, len(corners) - 1):
                tri = (corners[0], corners[k], corners[k + 1])
                faces.append([c[0] for c in tri])
                face_uv.append([c[1] for c in tri])
    return np.array(verts), np.array(uvs).reshape(-1, 2), np.array(faces, dtype=np.int64), np.array(face_uv, dtype=np.int64)


def load_proxy(directory: Path, name: str) -> Proxy:
    clo = parse_mhclo(directory / f"{name}.mhclo")
    obj_path = directory / (clo["obj_file"] or f"{name}.obj")
    verts, uv, faces, face_uv = parse_obj(obj_path)
    return Proxy(name, verts, uv, faces, face_uv, clo["ref"], clo["weights"], clo["offsets"], clo["scales"], clo["material"], directory)


def fit_proxy(proxy: Proxy, base_native: np.ndarray) -> np.ndarray:
    """Positions of the proxy vertices on the body, in the same frame and units as base_native."""
    scale = np.ones(3)
    for axis, key in enumerate("xyz"):
        a, b, denom = proxy.scale_refs[key]
        scale[axis] = abs(base_native[a, axis] - base_native[b, axis]) / denom
    anchors = (
        base_native[proxy.ref[:, 0]] * proxy.weights[:, 0:1]
        + base_native[proxy.ref[:, 1]] * proxy.weights[:, 1:2]
        + base_native[proxy.ref[:, 2]] * proxy.weights[:, 2:3]
    )
    return anchors + proxy.offsets * scale
