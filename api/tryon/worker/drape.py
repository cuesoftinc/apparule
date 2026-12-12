"""The slow stages as thin adapters: GarmentCode builds the box mesh here (`tools/garment_box.py`), the Warp cloth drape runs on the GPU host
(`tools/drape_warp.py` over ssh). Each command is built by a pure method so it can be read and tested; every ssh and rsync runs under `timeout`.

Frames: GarmentCode (y up, +z front, cm). Needs numpy only to read the finished drape.
"""

from __future__ import annotations

import json
import os
import shlex
import shutil
import sys
from dataclasses import replace
from pathlib import Path

from .config import ConfigError, DrapeConfig
from .runner import Runner, StageError

TOOLS = Path(__file__).resolve().parents[1] / "tools"
CHARACTER_BODIES = {"female": "f1", "male": "m1"}  # the baseline characters F1 and M1 (R154, R155): the body every showcase and seed drape rests on
REFERENCE_BODIES = {"female": "f_avg", "male": "m_avg"}  # the mannequins of the first drapes; a reading asks for one with {"body": "reference"}
BODIES = CHARACTER_BODIES  # garments are re-fitted to the shopper's own body later
SSH = "ssh -o BatchMode=yes -o ConnectTimeout=20 -o ServerAliveInterval=15 -o ServerAliveCountMax=3"


class DrapeStage:
    """reading -> (cloth vertices, faces, reference body vertices). Keeps the sim body's faces for the preview and the glb."""

    def __init__(self, cfg: DrapeConfig, runner: Runner, work: Path | None = None):
        if not cfg.host:
            raise ConfigError("DRAPE_HOST is required")
        self.cfg = cfg
        self._runner = runner
        self._root = Path(work or cfg.g3d_root)
        self.last_body: tuple | None = None  # (vertices, faces) of the body the last drape rested on

    # -- command construction (pure)

    def names(self, reading: dict, job_id: str) -> tuple[str, str]:
        """(body, box name) for a reading: the box name carries the job id so jobs never share a folder."""
        body = (REFERENCE_BODIES if reading.get("body") == "reference" else CHARACTER_BODIES)[reading["wearer"]]
        return body, f"{job_id}__{body}"

    @staticmethod
    def pieces(name: str, design: dict) -> list[tuple[str, dict]]:
        """(box name, design) of each garment: one for a single design, the bottom then the top for separates, each its own pattern."""
        if "pieces" not in design:
            return [(name, design)]
        return [(f"{name}-{piece['role']}", piece) for piece in design["pieces"]]

    def box_command(self, name: str, body: str, design: Path) -> list[str]:
        python = self.cfg.box_python or sys.executable
        return [self.cfg.timeout_bin, str(int(self.cfg.box_timeout)), python, str(TOOLS / "garment_box.py"), name, body, str(design), "--res", str(self.cfg.box_res_cm)]

    def box_env(self, base: dict[str, str] | None = None) -> dict[str, str]:
        env = dict(os.environ if base is None else base)
        env["TRYON_G3D_ROOT"] = str(self._root)
        if self.cfg.garmentcode_dir:
            env["GARMENTCODE_DIR"] = self.cfg.garmentcode_dir
        return env

    def _remote(self, *parts: str) -> str:
        return "/".join([self.cfg.remote_dir.rstrip("/"), *parts])

    def script_path(self) -> str:
        return self.cfg.remote_script or self._remote("drape_warp.py")

    def upload_commands(self, name: str) -> list[list[str]]:
        """The box mesh folder and the drape script to the GPU host."""
        t = [self.cfg.timeout_bin, str(int(self.cfg.ssh_timeout))]
        host = self.cfg.host
        return [
            [*t, "rsync", "-a", "-e", SSH, str(TOOLS / "drape_warp.py"), f"{host}:{self.script_path()}"],
            [*t, "rsync", "-a", "--partial", "-e", SSH, f"{self._root / 'box' / name}/", f"{host}:{self._remote('box', name)}/"],
        ]

    def remote_script_line(self, name: str, body: str) -> str:
        """What the GPU host's shell runs: source the CUDA setup, make sim/, run the drape."""
        cfg = self.cfg
        body_root = cfg.remote_body_root or self._remote("root")
        drape = " ".join(shlex.quote(a) for a in [cfg.remote_python, self.script_path(), "box", name, body_root, f"anny_{body}", f"sim/{name}.npz", "--steps", str(cfg.steps)])
        env = f". {shlex.quote(cfg.remote_env)} >/dev/null && " if cfg.remote_env else ""
        return f"cd {shlex.quote(cfg.remote_dir)} && {env}mkdir -p sim && {drape}"

    def drape_command(self, name: str, body: str) -> list[str]:
        return [self.cfg.timeout_bin, str(int(self.cfg.drape_timeout)), *SSH.split(), self.cfg.host, self.remote_script_line(name, body)]

    def fetch_command(self, name: str, dest: Path) -> list[str]:
        return [self.cfg.timeout_bin, str(int(self.cfg.ssh_timeout)), "rsync", "-a", "-e", SSH, f"{self.cfg.host}:{self._remote('sim', name + '.npz')}", str(dest)]

    def cleanup_command(self, name: str) -> list[str]:
        script = f"cd {shlex.quote(self.cfg.remote_dir)} && rm -rf {shlex.quote('box/' + name)} {shlex.quote('sim/' + name + '.npz')}"
        return [self.cfg.timeout_bin, str(int(self.cfg.ssh_timeout)), *SSH.split(), self.cfg.host, script]

    # -- the stage

    def __call__(self, reading: dict, job_id: str):
        body, name = self.names(reading, job_id)
        pieces = self.pieces(name, reading["design"])
        if len(pieces) > 1 and self._separates_unsupported:
            raise StageError("Separate garments need the open cloth drape")
        names = [piece_name for piece_name, _ in pieces]
        result = self._root / "sim" / f"{name}.npz"
        result.parent.mkdir(parents=True, exist_ok=True)
        run = self._runner.run
        designs = []
        try:
            for piece_name, design in pieces:
                path = self._root / "design" / f"{piece_name}.json"
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(json.dumps(design))
                designs.append(path)
                run(self.box_command(piece_name, body, path), "The pattern and box mesh", self.cfg.box_timeout, self.box_env())
                if not (self._root / "box" / piece_name).is_dir():
                    raise StageError("The pattern and box mesh produced nothing")
            self.simulate(",".join(names), body, result)
            cloth_v, cloth_f, body_v, body_f = read_drape(result)
        finally:
            self._tidy(names, designs, result)
        self.last_body = (body_v, body_f)
        return cloth_v, cloth_f, body_v

    _separates_unsupported = True  # the ssh host runs the research-only fork's script, which drapes one garment

    def simulate(self, name: str, body: str, result: Path) -> None:
        """The cloth drape on the GPU host: the box mesh and the script go over, the sim comes back."""
        run = self._runner.run
        for command in self.upload_commands(name):
            run(command, "Sending the garment to the drape host", self.cfg.ssh_timeout)
        run(self.drape_command(name, body), "The cloth drape", self.cfg.drape_timeout)
        run(self.fetch_command(name, result), "Fetching the drape", self.cfg.ssh_timeout)

    def _tidy(self, names: list[str], designs: list[Path], result: Path) -> None:
        for design in designs:
            design.unlink(missing_ok=True)
        result.unlink(missing_ok=True)
        for name in names:
            for sub in ("box", "patterns"):
                shutil.rmtree(self._root / sub / name, ignore_errors=True)
            self._tidy_host(name)

    def _tidy_host(self, name: str) -> None:
        try:  # the host's copies are only scratch; a failure here costs disk, never the job
            self._runner.run(self.cleanup_command(name), "Cleaning the drape host", self.cfg.ssh_timeout)
        except StageError:
            pass


class LocalDrapeStage(DrapeStage):
    """The same stage on the machine it runs on, which has the GPU (the Cloud Run drape job): no ssh, no copies, nothing to clean on a host.

    The drape is `tools/drape_open.py` on upstream NVIDIA Warp (Apache-2.0); the ssh stage above still runs `drape_warp.py` on the GarmentCode fork, which is research use only."""

    _separates_unsupported = False

    def __init__(self, cfg: DrapeConfig, runner: Runner, work: Path | None = None):
        super().__init__(replace(cfg, host="local"), runner, work)

    def local_drape_command(self, name: str, body: str, result: Path) -> list[str]:
        cfg = self.cfg
        body_root = cfg.remote_body_root or str(self._root / "root")
        script = str(TOOLS / "drape_open.py")  # upstream Warp, in this process's own environment; GarmentCode's (box_python) has no Warp
        return [
            cfg.timeout_bin,
            str(int(cfg.drape_timeout)),
            sys.executable,
            script,
            str(self._root / "box"),
            name,
            body_root,
            f"anny_{body}",
            str(result),
            "--steps",
            str(cfg.steps),
        ]

    def simulate(self, name: str, body: str, result: Path) -> None:
        self._runner.run(self.local_drape_command(name, body, result), "The cloth drape", self.cfg.drape_timeout, self.box_env())

    def _tidy_host(self, name: str) -> None:
        return None


def read_drape(path: Path):
    """(cloth vertices of the last frame, faces, body vertices, body faces) from drape_warp.py's npz."""
    import numpy as np

    with np.load(path) as z:
        frames, faces, body_v, body_f = z["frames"], z["faces"], z["body_v"], z["body_f"]
    if frames.ndim != 3 or len(frames) == 0 or frames.shape[2] != 3:
        raise StageError("The cloth drape produced no frames")
    cloth = frames[-1].astype(float)
    if not np.isfinite(cloth).all():
        raise StageError("The cloth drape blew up")
    return cloth, faces.astype(np.int64), body_v.astype(float), body_f.astype(np.int64)
