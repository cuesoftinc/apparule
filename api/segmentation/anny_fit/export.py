"""The fitted body as .obj and .glb files, for placing clothes on it."""

from pathlib import Path

import numpy as np


def triangles(faces: np.ndarray) -> np.ndarray:
    """Triangle faces from a mesh of triangles or quads."""
    return faces if faces.shape[1] == 3 else np.concatenate([faces[:, [0, 1, 2]], faces[:, [0, 2, 3]]])


def write_obj(path: Path, vertices: np.ndarray, faces: np.ndarray) -> None:
    lines = [f"v {x:.5f} {y:.5f} {z:.5f}" for x, y, z in vertices] + [f"f {a + 1} {b + 1} {c + 1}" for a, b, c in faces]
    Path(path).write_text("\n".join(lines) + "\n", encoding="utf-8")


def glb_bytes(vertices: np.ndarray, faces: np.ndarray) -> bytes:
    """A binary glTF, y up as glTF requires (the body's z up is rotated, the front then faces +z)."""
    import trimesh

    v = np.stack([vertices[:, 0], vertices[:, 2], -vertices[:, 1]], axis=1)
    mesh = trimesh.Trimesh(vertices=v, faces=faces, process=False)
    return trimesh.exchange.gltf.export_glb(trimesh.Scene(mesh))


def write_glb(path: Path, vertices: np.ndarray, faces: np.ndarray) -> None:
    Path(path).write_bytes(glb_bytes(vertices, faces))
