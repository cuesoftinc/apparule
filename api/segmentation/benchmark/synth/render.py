"""A software renderer for the synthetic photos: a shaded body on a plain wall, seen like a phone photo.

Pure numpy and OpenCV (no GPU, no extra renderer). A pinhole camera at chest height with a
level axis and the frame shifted so the body sits centred in a 3:4 portrait frame; the body
fills `fill` of the frame's height. Faces are drawn far to near with Lambert shading from
smoothed normals, at twice the size and then reduced for clean edges; the colour regions (skin, top, shorts) are blurred before the
colour is picked so their hems are smooth. Sensor noise is added
so the image has the fine detail of a real photo.
"""

from dataclasses import dataclass

import cv2
import numpy as np

SUPERSAMPLE = 2
VFOV_DEG = 60.0  # vertical field of view of the main phone camera in portrait
CAMERA_HEIGHT = 0.72  # chest height as a fraction of stature
HEM_SMOOTHING_PX = 5.5  # blur of the colour regions, in output pixels: smooths the hems of the top and shorts


@dataclass(frozen=True)
class Look:
    skin_bgr: tuple[int, int, int] = (150, 175, 215)
    top_bgr: tuple[int, int, int] = (120, 110, 90)  # a fitted top and shorts, drawn skin-tight on the body
    bottom_bgr: tuple[int, int, int] = (70, 62, 58)
    wall_bgr: tuple[int, int, int] = (226, 228, 230)
    fill: float = 0.80  # body height as a fraction of the frame height
    light: tuple[float, float] = (0.35, 0.55)  # light from the camera's right and above, as fractions of its distance
    ambient: float = 0.38
    noise_sigma: float = 3.0
    shift: tuple[float, float] = (0.0, 0.0)  # frame shift as a fraction of width and height
    vfov_deg: float = VFOV_DEG
    camera_height: float = CAMERA_HEIGHT


def _vertex_normals(v: np.ndarray, faces: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    fn = np.cross(v[faces[:, 1]] - v[faces[:, 0]], v[faces[:, 2]] - v[faces[:, 0]])
    vn = np.zeros_like(v)
    for k in range(3):
        np.add.at(vn, faces[:, k], fn)
    vn /= np.linalg.norm(vn, axis=1, keepdims=True) + 1e-12
    fn /= np.linalg.norm(fn, axis=1, keepdims=True) + 1e-12
    return vn, fn


def outward_faces(v: np.ndarray, faces: np.ndarray) -> np.ndarray:
    """The faces wound so the normals point out of the body (signed volume positive)."""
    p0, p1, p2 = v[faces[:, 0]], v[faces[:, 1]], v[faces[:, 2]]
    volume = np.einsum("ij,ij->i", p0, np.cross(p1, p2)).sum() / 6.0
    return faces if volume > 0 else faces[:, ::-1].copy()


@dataclass(frozen=True)
class Camera:
    cam: np.ndarray
    fwd: np.ndarray
    right: np.ndarray
    fpx: float
    cx: float
    cy: float

    def project(self, points: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
        """Image x, image y (pixels, y down) and depth of world points."""
        rel = np.atleast_2d(points) - self.cam
        depth = rel @ self.fwd
        return self.fpx * (rel @ self.right) / depth + self.cx, self.cy - self.fpx * rel[:, 2] / depth, depth


def camera(vertices: np.ndarray, view: str, look: Look, size: tuple[int, int]) -> Camera:
    """The phone camera for a view: chest height, level, stepped back until the body fills `look.fill` of the frame."""
    width, height = size
    z0, z1 = float(vertices[:, 2].min()), float(vertices[:, 2].max())
    stature = z1 - z0
    centre = np.array([0.0, float(vertices[:, 1].mean()), 0.0])
    if view == "front":  # the camera looks along +y; +x is the image's right
        fwd, right = np.array([0.0, 1.0, 0.0]), np.array([1.0, 0.0, 0.0])
    elif view == "side":  # the camera sits on the body's right (-x) and looks along +x; -y is the image's right
        fwd, right = np.array([1.0, 0.0, 0.0]), np.array([0.0, -1.0, 0.0])
    else:
        raise ValueError(view)
    fpx = (height / 2) / np.tan(np.radians(look.vfov_deg) / 2)
    dist = fpx * stature / (look.fill * height)
    cam = centre - fwd * dist
    cam[2] = z0 + look.camera_height * stature
    cx = width / 2 + look.shift[0] * width
    cy = height / 2 + fpx * (z0 + stature / 2 - cam[2]) / dist + look.shift[1] * height  # frame shifted so the body is centred
    return Camera(cam, fwd, right, float(fpx), float(cx), float(cy))


def render(vertices: np.ndarray, faces: np.ndarray, view: str, region: np.ndarray, look: Look = Look(), size: tuple[int, int] = (960, 1280), seed: int = 0) -> np.ndarray:
    """A BGR photo of the body, `view` front or side (the right side to the camera). `region` is per vertex 0 skin, 1 top, 2 bottom. size is (width, height)."""
    width, height = size
    faces = outward_faces(vertices, faces)
    cam = camera(vertices, view, look, size)
    fwd, right, up = cam.fwd, cam.right, np.array([0.0, 0.0, 1.0])
    px, py, depth = cam.project(vertices)
    sx, sy = px * SUPERSAMPLE, py * SUPERSAMPLE

    vn, fn = _vertex_normals(vertices, faces)
    light = -fwd + look.light[0] * right + look.light[1] * up
    light /= np.linalg.norm(light)
    face_n = vn[faces].mean(axis=1)
    face_n /= np.linalg.norm(face_n, axis=1, keepdims=True) + 1e-12
    shade = np.clip(look.ambient + (1 - look.ambient) * np.clip(face_n @ light, 0, 1), 0, 1)

    to_cam = cam.cam - vertices[faces].mean(axis=1)
    visible = np.einsum("ij,ij->i", fn, to_cam) > 0
    order = np.argsort(-depth[faces].mean(axis=1))
    order = order[visible[order]]

    h2, w2 = height * SUPERSAMPLE, width * SUPERSAMPLE
    tri = np.stack([sx[faces], sy[faces]], axis=2)  # (F, 3, 2)
    tri_fixed = np.round(tri * 16).astype(np.int32)
    face_region = np.round(region[faces].mean(axis=1)).astype(int)  # the majority region of the three vertices
    # One pass draws four planes: a one-hot plane per region (blurred below, so the hems of the top and shorts run smooth instead of
    # following the mesh's triangles) and the face's Lambert shade (never 0, so 0 means wall).
    planes = np.zeros((h2, w2, 4), dtype=np.uint8)
    shade_u8 = np.clip(np.round(shade * 254) + 1, 1, 255).astype(int)
    for i in order:
        value = [0, 0, 0, int(shade_u8[i])]
        value[face_region[i]] = 255
        cv2.fillConvexPoly(planes, tri_fixed[i], tuple(value), lineType=cv2.LINE_8, shift=4)
    sigma = HEM_SMOOTHING_PX * SUPERSAMPLE
    chosen = np.argmax(cv2.GaussianBlur(planes[:, :, :3], (0, 0), sigma), axis=2)
    palette = np.array([look.skin_bgr, look.top_bgr, look.bottom_bgr], dtype=np.float32)
    body = (palette[chosen] * ((planes[:, :, 3:4].astype(np.float32) - 1) / 254)).clip(0, 255)
    yy = np.linspace(1.0, 0.94, h2, dtype=np.float32)[:, None, None]  # the wall darkens slightly towards the floor
    wall = np.array(look.wall_bgr, dtype=np.float32) * yy
    img = np.where(planes[:, :, 3:4] > 0, body, wall).astype(np.uint8)
    img = cv2.resize(img, (width, height), interpolation=cv2.INTER_AREA)

    rng = np.random.default_rng(seed)
    noisy = img.astype(np.float32) + rng.normal(0.0, look.noise_sigma, img.shape).astype(np.float32)
    return noisy.clip(0, 255).astype(np.uint8)
