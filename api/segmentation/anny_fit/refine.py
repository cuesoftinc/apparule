"""The refinement: the arms and cameras of two photos fitted to one given Anny body, by optimisation.

The learned estimator's body stays as it is. Each photo's arm pose and camera (position, yaw, pitch, principal point and the shared
field of view) are fitted to it by Adam, in a batch of restarts. The loss is the keypoint reprojection error (Anny's COCO keypoints
against MediaPipe's), the silhouette agreement against each person mask (vertices outside the mask, and mask contour points no vertex
covers) and priors on the cameras and arms. The best restart wins, and its residual says how well the body explains the photos.
"""

import math
import time
from dataclasses import dataclass

import numpy as np
import torch
import torch.nn.functional as F
from scipy.spatial import cKDTree

from anny_fit import camera as cam
from anny_fit.body import ARM_BONES, PHENOTYPES, RACES, FitModel
from anny_fit.observations import Observation

VIEW_NAMES = ("front", "side")
VIEW_AXIS = (np.array([0.0, 1.0, 0.0]), np.array([1.0, 0.0, 0.0]))  # the way each camera looks, in the body's frame


def vertex_normals(verts: torch.Tensor, faces: torch.Tensor) -> torch.Tensor:
    """Unit vertex normals (B, N, 3) of a batch of meshes with shared faces (F, 3)."""
    p0, p1, p2 = verts[:, faces[:, 0]], verts[:, faces[:, 1]], verts[:, faces[:, 2]]
    fn = torch.cross(p1 - p0, p2 - p0, dim=-1)
    vn = torch.zeros_like(verts)
    for k in range(3):
        vn = vn.index_add(1, faces[:, k], fn)
    return vn / (vn.norm(dim=-1, keepdim=True) + 1e-12)


@dataclass
class RefineConfig:
    restarts: int = 2
    iters_pose: int = 100
    lr_arm: float = 0.04
    lr_cam: float = 0.01
    lr_vfov: float = 0.2
    # loss weights (the terms are dimensionless: pixel errors over the person's pixel height)
    w_kp: float = 0.3
    w_out: float = 30.0
    w_cov: float = 6.0
    w_prior: float = 1.0
    mask_dilate: float = 0.0012  # grow each person mask by this fraction of its height before fitting
    rim_cos: float = 0.3  # a vertex is on the rim when |normal . view axis| is below this
    sigma_kp: float = 0.012
    sigma_sil: float = 0.002
    vfov_deg: float = 65.0  # the prior on the camera's vertical field of view
    vfov_sd_deg: float = 8.0
    cam_height: float = 0.65  # camera height as a fraction of stature, the prior's mean
    cam_height_sd: float = 0.2
    pitch_sd_deg: float = 6.0
    pp_sd: float = 0.15
    candidates: int = 6
    refresh_early: int = 3  # iterations between full nearest-vertex searches, over the first `early` iterations
    refresh_late: int = 10
    early: int = 40
    seed: int = 0
    threads: int = 0  # 0 leaves torch's default


@dataclass
class Refinement:
    shape: dict[str, float]  # the body the arms and cameras were fitted to
    arm_rotvec: np.ndarray  # (2 views, 4 bones, 3)
    cameras: dict[str, dict[str, float]]
    vfov_deg: float
    loss: float
    terms: dict[str, float]
    restart_losses: list[float]
    seconds: float
    cpu_seconds: float = 0.0

    @property
    def residual(self) -> float:
        """How far the body is from the photos once posed: the silhouette and keypoint terms of the best restart (lower is better)."""
        return self.terms.get("out", 0.0) + self.terms.get("kp", 0.0)


def pseudo_huber(x: torch.Tensor) -> torch.Tensor:
    return torch.sqrt(1 + x * x) - 1


def sample_distance(dt: torch.Tensor, uv: torch.Tensor) -> torch.Tensor:
    """Bilinear sample of the distance field at pixel coordinates uv (B, N, 2) -> (B, N); outside the image reads the border."""
    h, w = dt.shape
    grid = torch.stack([uv[..., 0] / (w - 1) * 2 - 1, uv[..., 1] / (h - 1) * 2 - 1], dim=-1)[:, :, None, :]
    out = F.grid_sample(dt[None, None].expand(uv.shape[0], 1, h, w), grid, mode="bilinear", padding_mode="border", align_corners=True)
    return out[:, 0, :, 0]


class Refiner:
    """Fits the arms and the cameras of both photos to one given body (`shape0`: every phenotype parameter, the height included)."""

    def __init__(self, model: FitModel, obs: dict[str, Observation], height_cm: float, shape0: dict[str, float], cfg: RefineConfig | None = None):
        self.m = model
        self.obs = obs
        self.cfg = cfg or RefineConfig()
        self.shape0 = shape0
        self.stature = height_cm / 100.0
        self.R = self.cfg.restarts
        self.size = obs["front"].size
        self.cand: dict[int, torch.Tensor] = {}
        self.refresh_due = True
        self.faces_t = torch.from_numpy(model.faces).long()

    # -- parameters -----------------------------------------------------------

    def init(self) -> None:
        cfg, R = self.cfg, self.R
        g = torch.Generator().manual_seed(cfg.seed)
        self.shape = {k: torch.full((R,), float(self.shape0[k])) for k in PHENOTYPES}
        shares = torch.tensor([float(self.shape0[r]) for r in RACES]).clamp(min=1e-4)
        self.race = torch.log(shares / shares.sum()).repeat(R, 1)
        self.arm = (0.01 * torch.randn(R, 2, len(ARM_BONES), 3, generator=g)).requires_grad_(True)
        f0 = float(cam.focal_px(torch.tensor(math.radians(cfg.vfov_deg)), self.size[1]))
        yaw, ppx, ppy, logd, zc, pitch = (torch.zeros(R, 2) for _ in range(6))
        for i, name in enumerate(VIEW_NAMES):
            o = self.obs[name]
            d = f0 * self.stature / o.stature_px
            logd[:, i] = math.log(d)
            zc[:, i] = cfg.cam_height * self.stature
            ppx[:, i] = (o.centre_x - self.size[0] / 2) / self.size[0]
            mid = (o.top + o.bottom) / 2
            ppy[:, i] = (mid - self.size[1] / 2 - f0 * (zc[0, i] - self.stature / 2) / d) / self.size[1]
        self.cam_params = {k: v.clone().requires_grad_(True) for k, v in dict(yaw=yaw, ppx=ppx, ppy=ppy, logd=logd, zc=zc, pitch=pitch).items()}
        self.vfov = torch.full((R,), cfg.vfov_deg).requires_grad_(True)

    def groups(self) -> list[dict]:
        cfg = self.cfg
        return [
            {"params": list(self.cam_params.values()), "lr": cfg.lr_cam},
            {"params": [self.arm], "lr": cfg.lr_arm},
            {"params": [self.vfov], "lr": cfg.lr_vfov},
        ]

    def shape_batch(self) -> dict[str, torch.Tensor]:
        race = torch.softmax(self.race, dim=-1)
        s = dict(self.shape)
        s.update({r: race[:, i] for i, r in enumerate(RACES)})
        return s

    # -- loss -----------------------------------------------------------------

    def forward(self):
        R = self.R
        out = self.m.forward(self.shape_batch(), self.arm)
        verts, kps = out["vertices"], out["keypoints"]
        floor = verts[..., 2].amin(-1)
        proj_v, proj_k = [], []
        for i, name in enumerate(VIEW_NAMES):
            sl = slice(i * R, (i + 1) * R)
            c = cam.ViewCamera(
                yaw=self.cam_params["yaw"][:, i],
                ppx=self.cam_params["ppx"][:, i],
                ppy=self.cam_params["ppy"][:, i],
                distance=torch.exp(self.cam_params["logd"][:, i]),
                height=self.cam_params["zc"][:, i],
                pitch=self.cam_params["pitch"][:, i],
                vfov=torch.deg2rad(self.vfov),
            )
            proj_v.append(cam.project(verts[sl], name, c, floor[sl], self.size))
            proj_k.append(cam.project(kps[sl], name, c, floor[sl], self.size))
        return verts, proj_v, proj_k

    def contour_distance(self, i: int, o: Observation, uv: torch.Tensor, verts: torch.Tensor) -> torch.Tensor:
        """Per contour point, the pixel distance to the nearest projected rim vertex, one whose normal is near square to the view (R, M).
        The nearest few candidates are found by a full search only every `refresh` iterations, and the distance is taken over those in between."""
        if self.refresh_due or i not in self.cand:
            pts = o.contour.numpy()
            found = []
            normals = vertex_normals(verts.detach(), self.faces_t).numpy()
            for u, n in zip(uv.detach().numpy(), normals, strict=True):
                rim = np.flatnonzero(np.abs(n @ VIEW_AXIS[i]) < self.cfg.rim_cos)
                if len(rim) < self.cfg.candidates:
                    rim = np.arange(len(u))
                found.append(rim[cKDTree(u[rim]).query(pts, k=self.cfg.candidates, workers=1)[1]])
            self.cand[i] = torch.from_numpy(np.stack(found)).long()  # (R, M, K)
        near = torch.gather(uv, 1, self.cand[i].flatten(1)[..., None].expand(-1, -1, 2)).view(self.R, -1, self.cfg.candidates, 2)
        return (near - o.contour[None, :, None, :]).norm(dim=-1).amin(-1)

    def loss(self) -> tuple[torch.Tensor, dict[str, torch.Tensor]]:
        cfg, R = self.cfg, self.R
        verts, proj_v, proj_k = self.forward()
        t = {k: torch.zeros(R) for k in ("kp", "out", "cov")}
        for i, name in enumerate(VIEW_NAMES):
            o = self.obs[name]
            e = (proj_k[i] - o.keypoints[None]).norm(dim=-1) / o.stature_px  # (R, K)
            t["kp"] = t["kp"] + (o.weights[None] * pseudo_huber(e / cfg.sigma_kp)).sum(-1) / o.weights.sum().clamp(min=1e-6)
            d = sample_distance(o.distance, proj_v[i]) / o.stature_px
            t["out"] = t["out"] + pseudo_huber(d / cfg.sigma_sil).mean(-1)
            dm = self.contour_distance(i, o, proj_v[i], verts[i * R : (i + 1) * R]) / o.stature_px
            t["cov"] = t["cov"] + pseudo_huber(dm / cfg.sigma_sil).mean(-1)
        t["prior"] = self.prior()
        total = cfg.w_kp * t["kp"] + cfg.w_out * t["out"] + cfg.w_cov * t["cov"] + cfg.w_prior * t["prior"]
        return total, t

    def prior(self) -> torch.Tensor:
        p = (self.arm**2).sum((-1, -2, -3)) * 0.02
        for i in range(2):
            c = self.cam_params
            p = p + (torch.rad2deg(c["pitch"][:, i]) / self.cfg.pitch_sd_deg) ** 2 + (torch.rad2deg(c["yaw"][:, i]) / 10.0) ** 2
            p = p + ((c["zc"][:, i] / self.stature - self.cfg.cam_height) / self.cfg.cam_height_sd) ** 2
            p = p + ((c["ppx"][:, i] ** 2 + c["ppy"][:, i] ** 2) / self.cfg.pp_sd**2)
        p = p + ((self.vfov - self.cfg.vfov_deg) / self.cfg.vfov_sd_deg) ** 2
        return p / 20.0

    # -- run ------------------------------------------------------------------

    def run(self) -> Refinement:
        """The best restart."""
        return self.run_ranked()[0]

    def run_ranked(self) -> list[Refinement]:
        """Every restart, the lowest loss first: when the tape cannot read the best body, the next is tried."""
        t0, c0 = time.time(), time.process_time()
        if self.cfg.threads:
            torch.set_num_threads(self.cfg.threads)
        self.init()
        iters = self.cfg.iters_pose
        opt = torch.optim.Adam(self.groups())
        base = [g["lr"] for g in opt.param_groups]
        for it in range(iters):
            frac = 0.5 * (1 + math.cos(math.pi * it / iters))
            for g, b in zip(opt.param_groups, base, strict=True):
                g["lr"] = b * (0.1 + 0.9 * frac)
            opt.zero_grad()
            self.refresh_due = it % (self.cfg.refresh_early if it < self.cfg.early else self.cfg.refresh_late) == 0
            total, _ = self.loss()
            total.sum().backward()
            opt.step()
        self.refresh_due = True
        with torch.no_grad():
            total, t = self.loss()
        seconds, cpu = time.time() - t0, time.process_time() - c0
        return [self.result(r, total, t, seconds, cpu) for r in sorted(range(self.R), key=lambda r: float(total[r]))]

    def result(self, r: int, total: torch.Tensor, t: dict[str, torch.Tensor], seconds: float, cpu_seconds: float) -> Refinement:
        cams = {}
        for i, name in enumerate(VIEW_NAMES):
            cams[name] = dict(
                yaw_deg=float(torch.rad2deg(self.cam_params["yaw"][r, i].detach())),
                ppx=float(self.cam_params["ppx"][r, i].detach()),
                ppy=float(self.cam_params["ppy"][r, i].detach()),
                distance_m=float(torch.exp(self.cam_params["logd"][r, i].detach())),
                height_m=float(self.cam_params["zc"][r, i].detach()),
                pitch_deg=float(torch.rad2deg(self.cam_params["pitch"][r, i].detach())),
            )
        return Refinement(
            shape=dict(self.shape0),
            arm_rotvec=self.arm[r].detach().numpy().copy(),
            cameras=cams,
            vfov_deg=float(self.vfov[r].detach()),
            loss=float(total[r]),
            terms={k: float(v[r]) for k, v in t.items()},
            restart_losses=[float(x) for x in total],
            seconds=seconds,
            cpu_seconds=cpu_seconds,
        )
