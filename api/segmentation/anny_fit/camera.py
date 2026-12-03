"""A pinhole camera in torch, looking at a body in Anny's frame (metres, z up, the front faces -y).

The front camera looks along +y with the image's right along +x (the body's left); the side camera sits on the
body's right and looks along +x with the image's right along -y. Per view the body is turned by `yaw` about the vertical
axis and seen from `distance` away, at `height` above the floor, with the camera pitched by `pitch`. The principal point
sits `ppx`, `ppy` (fractions of the frame's width and height) off the image centre, as a crop or an off-centre framing puts it.
"""

import math
from dataclasses import dataclass

import torch

VIEWS = {"front": ((1.0, 0.0, 0.0), (0.0, 1.0, 0.0)), "side": ((0.0, -1.0, 0.0), (1.0, 0.0, 0.0))}  # (image right, forward)


@dataclass
class ViewCamera:
    """Batched camera parameters for one view: every tensor has shape (B,)."""

    yaw: torch.Tensor  # radians
    ppx: torch.Tensor  # principal point offset, fraction of the frame width
    ppy: torch.Tensor  # fraction of the frame height, positive down
    distance: torch.Tensor  # metres from the body's axis to the camera
    height: torch.Tensor  # metres above the floor
    pitch: torch.Tensor  # radians
    vfov: torch.Tensor  # radians, vertical field of view of the frame


def focal_px(vfov: torch.Tensor, image_height: int) -> torch.Tensor:
    return (image_height / 2) / torch.tan(vfov / 2)


def project(points: torch.Tensor, view: str, cam: ViewCamera, floor: torch.Tensor, size: tuple[int, int]) -> torch.Tensor:
    """Pixel coordinates (B, N, 2), x right and y down, of body points (B, N, 3); `floor` (B,) is the body's lowest z."""
    width, height = size
    right = torch.tensor(VIEWS[view][0], dtype=points.dtype)
    fwd = torch.tensor(VIEWS[view][1], dtype=points.dtype)
    c, s = torch.cos(cam.yaw), torch.sin(cam.yaw)
    x, y, z = points[..., 0], points[..., 1], points[..., 2]
    xr = c[:, None] * x - s[:, None] * y  # the body turned about the vertical axis
    yr = s[:, None] * x + c[:, None] * y
    p = torch.stack([xr, yr, z], dim=-1)
    lateral = p @ right
    depth = p @ fwd + cam.distance[:, None]
    up = z - (floor + cam.height)[:, None]
    cp, sp = torch.cos(cam.pitch)[:, None], torch.sin(cam.pitch)[:, None]
    up2 = up * cp - depth * sp
    depth2 = up * sp + depth * cp
    f = focal_px(cam.vfov, height)[:, None]
    u = width * (0.5 + cam.ppx[:, None]) + f * lateral / depth2
    v = height * (0.5 + cam.ppy[:, None]) - f * up2 / depth2
    return torch.stack([u, v], dim=-1)


def deg(x: float) -> float:
    return math.radians(x)
