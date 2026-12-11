"""What real captures vary and the plain synthetic ones do not: clothes, poses, lenses and segmentation errors (numpy and OpenCV only).

Every function takes a numpy generator, so a subject is the same whatever process draws it. Everything here is SYNTHETIC and drawn from our own Anny
bodies; no real person's data is read.

- `draw_clothes` / `clothed`: fitted to loose tops and trousers, as an outward offset of the body's surface that fades smoothly at the hems.
- `draw_pose`: arms and legs at their own angles (front: arms 8 to 40 degrees out, legs apart; side: arms forward or back) and the body turned a few degrees.
- `draw_camera`: lens, distance and camera height.
- `silhouette`: the mesh as a person mask, then `degrade`: soft matting, wobbling edges, bites and blobs, hair.
"""

from dataclasses import dataclass

import cv2
import numpy as np

from benchmark.synth.render import Look, camera

FRAME = (720, 960)  # width, height of a person mask (3:4 portrait)
STYLES = ("skin", "fitted", "loose_top", "loose")
STYLE_WEIGHTS = (0.45, 0.4, 0.07, 0.08)  # the capture guide asks for fitted clothes: loose ones are the minority


@dataclass(frozen=True)
class Clothes:
    style: str
    top_cm: float  # outward offset of the top (trunk and upper arms) at the hem; the shoulders get less
    bottom_cm: float
    long_sleeves: bool
    long_trousers: bool


@dataclass(frozen=True)
class Pose:
    arm_deg: tuple[float, float]  # abduction of the left and right upper arm from the body's sides
    arm_forward_deg: tuple[float, float]  # swing forward (negative: back)
    elbow_bend_deg: tuple[float, float]  # the forearm swings this much further forward
    leg_deg: tuple[float, float]  # abduction of the left and right leg
    yaw_deg: float  # the body turned about the vertical from the view's axis


def draw_clothes(rng: np.random.Generator) -> Clothes:
    style = STYLES[int(rng.choice(len(STYLES), p=STYLE_WEIGHTS))]
    top, bottom = {
        "skin": (0.0, 0.0),
        "fitted": (rng.uniform(0.2, 0.8), rng.uniform(0.2, 0.8)),
        "loose_top": (rng.uniform(2.0, 7.0), rng.uniform(0.3, 1.2)),
        "loose": (rng.uniform(2.0, 7.0), rng.uniform(1.5, 6.0)),
    }[style]
    return Clothes(style, float(top), float(bottom), bool(rng.random() < 0.3 and style != "skin"), bool(rng.random() < 0.5 and style in ("fitted", "loose")))


def draw_pose(rng: np.random.Generator, view: str) -> Pose:
    if view == "front":
        arm = (float(rng.uniform(8, 40)), float(rng.uniform(8, 40)))
        forward = (float(rng.uniform(-4, 12)), float(rng.uniform(-4, 12)))
        legs = (float(rng.uniform(1, 12)), float(rng.uniform(1, 12)))
        yaw = float(rng.normal(0, 1.5))
    else:
        arm = (float(rng.uniform(2, 12)), float(rng.uniform(2, 12)))
        forward = (float(rng.uniform(-6, 10)), float(rng.uniform(-6, 10)))
        legs = (float(rng.uniform(-3, 3)), float(rng.uniform(-3, 3)))
        yaw = float(rng.normal(0, 2.5))
    return Pose(arm, forward, (float(rng.uniform(0, 10)), float(rng.uniform(0, 10))), legs, yaw)


def draw_camera(rng: np.random.Generator) -> Look:
    return Look(
        fill=float(rng.uniform(0.8, 0.94)),
        shift=(float(rng.uniform(-0.03, 0.03)), float(rng.uniform(-0.015, 0.015))),
        vfov_deg=float(rng.uniform(38.0, 75.0)),
        camera_height=float(rng.uniform(0.45, 0.95)),
    )


def vertex_normals(v: np.ndarray, faces: np.ndarray) -> np.ndarray:
    fn = np.cross(v[faces[:, 1]] - v[faces[:, 0]], v[faces[:, 2]] - v[faces[:, 0]])
    vn = np.zeros_like(v)
    for k in range(3):
        np.add.at(vn, faces[:, k], fn)
    return vn / (np.linalg.norm(vn, axis=1, keepdims=True) + 1e-12)


def smooth_field(values: np.ndarray, faces: np.ndarray, iterations: int = 6) -> np.ndarray:
    """A per-vertex field averaged with its neighbours, so an offset fades at a hem instead of stepping."""
    edges = np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]])
    edges = np.concatenate([edges, edges[:, ::-1]])
    degree = np.bincount(edges[:, 0], minlength=len(values)).clip(min=1)
    out = values.astype(float)
    for _ in range(iterations):
        acc = np.zeros_like(out)
        np.add.at(acc, edges[:, 0], out[edges[:, 1]])
        out = 0.5 * out + 0.5 * acc / degree
    return out


def clothed(vertices: np.ndarray, faces: np.ndarray, region: np.ndarray, limbs: dict[str, np.ndarray], clothes: Clothes, rng: np.random.Generator) -> np.ndarray:
    """The body's vertices pushed out along their normals where clothes lie. `region` is 0 skin, 1 top, 2 bottom; `limbs` holds the boolean per-vertex
    masks `lowerarm` and `lowerleg` (a long sleeve or trouser leg)."""
    if clothes.style == "skin":
        return vertices
    z = vertices[:, 2]
    z0, z1 = float(z.min()), float(z.max())
    stature = z1 - z0
    shoulder = z0 + 0.82 * stature
    top = (region == 1) | (limbs["lowerarm"] if clothes.long_sleeves else False)
    bottom = (region == 2) | (limbs["lowerleg"] if clothes.long_trousers else False)
    hang = np.clip((shoulder - z) / (0.25 * stature), 0.0, 1.0)  # loose tops stand off further at the belly than at the shoulders
    depth = np.zeros(len(vertices))
    depth[top] = clothes.top_cm / 100 * (0.35 + 0.65 * hang[top])
    depth[bottom] = clothes.bottom_cm / 100
    depth = smooth_field(depth, faces)
    wrinkle = smooth_field(rng.normal(0, 1, len(vertices)), faces, 12)
    depth = np.clip(depth * (1.0 + 0.3 * wrinkle / (wrinkle.std() + 1e-9)), 0.0, None)
    return vertices + vertex_normals(vertices, faces) * depth[:, None]


def turned(vertices: np.ndarray, yaw_deg: float) -> np.ndarray:
    """The vertices rotated about the vertical through the body's centre."""
    a = np.radians(yaw_deg)
    c = vertices[:, :2].mean(axis=0)
    r = np.array([[np.cos(a), -np.sin(a)], [np.sin(a), np.cos(a)]])
    out = vertices.copy()
    out[:, :2] = (vertices[:, :2] - c) @ r.T + c
    return out


def silhouette(vertices: np.ndarray, faces: np.ndarray, view: str, look: Look, size: tuple[int, int] = FRAME) -> np.ndarray:
    """The boolean person mask of a mesh seen by the phone camera `look`: every triangle filled, back faces too."""
    width, height = size
    cam = camera(vertices, view, look, size)
    px, py, _ = cam.project(vertices)
    tri = np.round(np.stack([px[faces], py[faces]], axis=2) * 16).astype(np.int32)
    img = np.zeros((height, width), np.uint8)
    for t in tri:  # one call per triangle: fillPoly over all of them would fill by the even-odd rule, and the body's front and back overlap
        cv2.fillConvexPoly(img, t, 255, lineType=cv2.LINE_8, shift=4)
    return img > 0


def degrade(mask: np.ndarray, rng: np.random.Generator, view: str = "front") -> np.ndarray:
    """A mask as a segmenter leaves it: soft edges thresholded, edges that wobble, small bites and blobs, hair on the head."""
    h, w = mask.shape
    scale = h / 960.0
    top = int(np.flatnonzero(mask.any(axis=1))[0])
    head_cols = np.flatnonzero(mask[top : top + int(0.05 * h)].any(axis=0))
    m = mask.astype(np.float32)
    if head_cols.size and rng.random() < 0.6:  # hair: a blob over the skull, sometimes a bun or a tail behind it
        cx, half = float((head_cols[0] + head_cols[-1]) / 2), float(head_cols[-1] - head_cols[0]) / 2 + 1
        axes = (int(half * rng.uniform(1.0, 1.45)), int(rng.uniform(0.02, 0.055) * h))
        cv2.ellipse(m, (int(cx), top + int(0.025 * h)), axes, 0, 0, 360, 1.0, -1)
        if rng.random() < 0.25:
            back = (-1 if view == "side" else rng.choice([-1, 1])) * half * 1.3
            cv2.circle(m, (int(cx + back), top + int(0.03 * h)), int(half * rng.uniform(0.3, 0.6)), 1.0, -1)
    m = cv2.GaussianBlur(m, (0, 0), float(rng.uniform(0.6, 2.4)) * scale)
    amp = float(rng.uniform(0.2, 2.4)) * scale
    for_x, for_y = (cv2.resize(rng.normal(0, 1, (6, 5)).astype(np.float32), (w, h), interpolation=cv2.INTER_CUBIC) * amp for _ in range(2))
    gx, gy = np.meshgrid(np.arange(w, dtype=np.float32), np.arange(h, dtype=np.float32))
    m = cv2.remap(m, gx + for_x, gy + for_y, cv2.INTER_LINEAR, borderValue=0)
    out = (m > float(rng.uniform(0.42, 0.58))).astype(np.uint8)
    if rng.random() < 0.5:
        k = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (int(rng.integers(1, 4)) * 2 + 1,) * 2)
        out = cv2.morphologyEx(out, cv2.MORPH_OPEN if rng.random() < 0.5 else cv2.MORPH_CLOSE, k)
    edge = np.argwhere(out - cv2.erode(out, np.ones((3, 3), np.uint8)))
    if edge.size and rng.random() < 0.6:
        for _ in range(int(rng.integers(1, 6))):
            y, x = edge[int(rng.integers(len(edge)))]
            r = max(1, int(rng.uniform(2, 7) * scale))
            cv2.circle(out, (int(x), int(y)), r, int(rng.random() < 0.45), -1)  # a blob added or a bite taken
    return out > 0
