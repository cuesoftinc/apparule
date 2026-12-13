"""A hijab or a head wrap: cloth cut from the head's own surface, lifted off the skin with a little volume, so it fits any head.

The hijab leaves an oval of the face open, covers the hair, ears and neck and drapes over the shoulders and upper chest. The wrap
covers the crown from just above the brows (lower at the back) and leaves the ears and neck bare; it stands a little proud, as tied cloth does.
"""

from __future__ import annotations

import numpy as np

from .body import BodyGeometry, vertex_normals
from .garments import Garment, _compact, _corner_mesh, _hollow_fill, _smooth, clip_mesh, conform, subdivide
from .hair import azimuth, head_frame
from .noise import smoothstep


def build_headwear(geom: BodyGeometry, kind: str) -> Garment:
    """The cloth for `kind` ("hijab" or "head_wrap") on this body."""
    frame = head_frame(geom)
    faces = geom.faces[geom.part != 1]
    verts = geom.vertices
    normals = vertex_normals(verts, faces)
    fill = _hollow_fill(verts, faces, normals)
    s = frame.scale
    cx, cy, cz = frame.centre
    neck_y = float(geom.bone_heads["neck01"][1])
    hairline_y = frame.brow_y + 0.012 * s  # the edge rests just above the brows

    def hijab_field(v: np.ndarray) -> np.ndarray:
        x, y, z = v[:, 0], v[:, 1], v[:, 2]
        drape = 1.0 - np.hypot(x / 0.172, (y - neck_y) / 0.15)  # over the shoulders and down the chest
        lower = np.where(y >= neck_y, 0.06, drape)
        sides = 0.165 - np.abs(x)
        face_cy = 0.5 * (hairline_y + frame.chin_y)
        face = np.hypot(x / (0.062 * s), (y - face_cy) / (0.5 * (hairline_y - frame.chin_y) + 0.004 * s)) - 1.0
        opening = np.where(z > cz + 0.012, face, 1.0)  # the oval is open at the front only
        return np.minimum.reduce([lower, sides, opening * 0.05])

    def wrap_field(v: np.ndarray) -> np.ndarray:
        phi = np.abs(azimuth(frame, v))
        line = frame.brow_y + 0.034 * s - (0.05 * s) * smoothstep(1.55, 2.5, phi)  # high at the brow, down to the nape behind
        ears = np.where((np.abs(v[:, 0]) > 0.06 * s) & (v[:, 1] < frame.eye_y + 0.045 * s) & (phi < 2.3), -1.0, 1.0)  # the ears stay bare
        return np.minimum(v[:, 1] - line, ears * 0.05)

    field = hijab_field if kind == "hijab" else wrap_field
    band = 0.012
    f0 = field(verts)[faces]
    near = (f0.min(axis=1) < band) & (f0.max(axis=1) > -band)
    carried = np.concatenate([normals, fill[:, None]], axis=1)
    sv, sf_near, sn = subdivide(verts, faces[near], carried, rounds=2)
    sv, sf, sn = conform(sv, sn, faces[~near], sf_near, rounds=2)
    cv, cf, attrs, ff = clip_mesh(sv, sf, field(sv), {"normal": sn})
    cv, cf, carried_out, ff = _compact(cv, cf, attrs["normal"], ff)
    n, stretch = carried_out[:, :3], carried_out[:, 3]
    n = n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)
    tri = cv[cf]
    flip = np.einsum("ij,ij->i", np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0]), n[cf].mean(axis=1)) < 0
    cf[flip] = cf[flip][:, ::-1]
    edge = 1.0 - smoothstep(0.0, 0.012, ff)
    if kind == "hijab":
        below_head = smoothstep(0.0, 0.12, neck_y - cv[:, 1])  # cloth hangs clear of the shoulders and chest
        head_part = 1.0 - below_head
        ear = np.exp(-(((np.abs(cv[:, 0]) - 0.08 * s) / 0.03) ** 2 + ((cv[:, 1] - frame.eye_y) / 0.055) ** 2 + ((cv[:, 2] - (cz - 0.012)) / 0.05) ** 2))
        lift = 0.012 + 0.010 * head_part + 0.014 * below_head + 0.046 * ear + stretch + 0.0008 * edge  # over the hair and the ears, clear of the shoulders
    else:
        crown = smoothstep(frame.brow_y, frame.top_y, cv[:, 1])  # tied cloth is fuller on top
        lift = 0.014 + 0.040 * crown**1.2 + 0.5 * stretch + 0.0008 * edge
    skin = cv
    if kind == "hijab":
        # the ears stand 2 to 3 cm proud: under the cloth the head is the smooth shape round them
        ear_w = np.exp(-(((np.abs(cv[:, 0]) - 0.08 * s) / 0.035) ** 2 + ((cv[:, 1] - frame.eye_y) / 0.06) ** 2 + ((cv[:, 2] - (cz - 0.012)) / 0.055) ** 2))
        flat = _smooth(cv, cf, rounds=320, weight=0.6)
        cv = cv + (flat - cv) * ear_w[:, None]
    lifted = cv + n * lift[:, None]
    # cloth does not follow the ears, the nose bridge or the collar bones: smooth it, less towards its cut edge, and never into the skin
    soft = _smooth(lifted, cf, rounds=14, weight=0.5)
    cv = lifted + (soft - lifted) * (1.0 - edge)[:, None]
    clearance = np.einsum("ij,ij->i", cv - skin, n)
    cv = cv + n * np.clip(0.005 - clearance, 0.0, None)[:, None]
    n = vertex_normals(cv, cf)  # the shading follows the cloth, not the ears under it
    g = _corner_mesh(cv, n, cf, float(cz), ff, [])
    g.hem = (g.hem * (0.92 if kind == "hijab" else 1.0)).astype(np.float32)
    g.name = kind
    return g
