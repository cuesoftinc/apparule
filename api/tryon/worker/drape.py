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
        designs = []
        try:
            for piece_name, design in pieces:
                path = self._root / "design" / f"{piece_name}.json"
                path.parent.mkdir(parents=True, exist_ok=True)
                designs.append(path)
                self.box(piece_name, body, design, path)
            self.calibrate(pieces, body, designs, result)
            self.simulate(",".join(names), body, result)
            cloth_v, cloth_f, body_v, body_f = read_drape(result)
        finally:
            self._tidy(names, designs, result)
        self.last_body = (body_v, body_f)
        return cloth_v, cloth_f, body_v

    def box(self, piece_name: str, body: str, design: dict, path: Path) -> None:
        path.write_text(json.dumps(design))
        self._runner.run(self.box_command(piece_name, body, path), "The pattern and box mesh", self.cfg.box_timeout, self.box_env())
        if not (self._root / "box" / piece_name).is_dir():
            raise StageError("The pattern and box mesh produced nothing")

    def calibrate(self, pieces: list[tuple[str, dict]], body: str, designs: list[Path], result: Path) -> None:
        """Nothing on the ssh host: its drape script reports no free ends."""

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


CALIBRATION_STEPS = 220  # frames of the short drape that measures where the ends settle
CALIBRATION_ROUNDS = 3
CUFF_EASE = 1.15  # a cuff is cut this much wider than the arm it closes round
HEM_EASE = 1.05  # a hem is cut this much wider than the girth it goes over
END_TOLERANCE = 0.8  # cm: an end that rose or fell less than this is left as drafted
MAX_STEP = 8.0  # cm an end is moved by in one round: a probe that has not settled reads a hem or cuff further off than it ends
MAX_EXTRA = 30.0  # cm an end is ever drafted longer or shorter than its design: a floor-length kaftan hung from the shoulders needed more than 20
WRIST_COVER = 1.0  # cm a sleeve to the wrist reaches past the wrist crease
WRIST_SLEEVE = 1.0  # sleeve.length (share of the arm) from which a sleeve is drafted to the wrist


def step(extra: float | None, short: float) -> float:
    """An end's extra length moved by what it fell short, at most `MAX_STEP` at a time and `MAX_EXTRA` in all, cm."""
    return round(clip(float(extra or 0.0) + clip(short, MAX_STEP), MAX_EXTRA), 2)


def clip(value: float, limit: float) -> float:
    return max(-limit, min(limit, float(value)))


def to_wrist(design: dict) -> bool:
    settings = design.get("settings", {})
    return settings.get("sleeve.sleeveless") is False and float(settings.get("sleeve.length") or 0.0) >= WRIST_SLEEVE


def hem_extra_param(design: dict) -> str | None:
    """The setting that moves a free hem's length; None when the design has none."""
    from .design import hem_param

    return hem_param(design.get("settings", {}), {})


class LocalDrapeStage(DrapeStage):
    """The same stage on the machine it runs on, which has the GPU (the Cloud Run drape job): no ssh, no copies, nothing to clean on a host.

    The drape is `tools/drape_open.py` on upstream NVIDIA Warp (Apache-2.0); the ssh stage above still runs `drape_warp.py` on the GarmentCode fork, which is research use only."""

    _separates_unsupported = False

    def __init__(self, cfg: DrapeConfig, runner: Runner, work: Path | None = None):
        super().__init__(replace(cfg, host="local"), runner, work)

    def local_drape_command(self, name: str, body: str, result: Path, steps: int | None = None) -> list[str]:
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
            str(cfg.steps if steps is None else steps),
        ]

    def simulate(self, name: str, body: str, result: Path) -> None:
        """The drape; when `calibrate` drafted the ends, it is read once more and redraped with each end still off moved once.

        The short drapes that calibrate measure have not settled: on the full drape floor-length hems and sleeves rose a further 2 to 3 cm."""
        done = self._calibrated
        command = self.local_drape_command(name, body, result)
        if done and done[2]:
            command += ["--hem-at", hem_at(done[2])]
        out = self._runner.run(command, "The cloth drape", self.cfg.drape_timeout, self.box_env())
        self._calibrated = None
        if done and self._adjust(done[0], body, done[1], read_ends(out), False, done[2]):
            self._runner.run(command, "The cloth drape, its ends corrected", self.cfg.drape_timeout, self.box_env())

    _calibrated: tuple | None = None  # (pieces, design paths, designed hem heights) of the last calibration, for the drape that follows it

    def calibrate(self, pieces: list[tuple[str, dict]], body: str, designs: list[Path], result: Path) -> None:
        """Drafts every free hem and cuff as long as its design says once draped.

        A top's hem stops where the body (and the garment under it) is as wide as the hem, and cloth wrapped over bust and shoulder, and sleeves bunched as they are sewn, end
        higher than the pattern's length says: a blazer drafted to the thigh ended at the waist. A short drape of the boxes reports the girth under each hem and how far
        each end rose (`free_ends`); a shirt is drafted wide enough for that girth, then each hem and cuff as much longer as it rose, and the drape is read again."""
        names = ",".join(name for name, _ in pieces)
        probe = result.with_name(result.stem + ".probe.npz")
        designed: dict[str, float] = {}
        try:
            for round_ in range(CALIBRATION_ROUNDS):
                command = self.local_drape_command(names, body, probe, CALIBRATION_STEPS)
                if designed:
                    command += ["--hem-at", hem_at(designed)]
                out = self._runner.run(command, "Measuring the garment's length", self.cfg.drape_timeout, self.box_env())
                if not self._adjust(pieces, body, designs, read_ends(out), round_ == 0, designed):
                    break
        finally:
            probe.unlink(missing_ok=True)
        self._calibrated = (pieces, designs, designed)

    def _adjust(self, pieces: list[tuple[str, dict]], body: str, designs: list[Path], ends: dict, first: bool, designed: dict[str, float]) -> bool:
        """Moves each end a drape left off its design and redrafts that piece's box; whether any moved. `first`: the girths under the hems and cuffs are read too."""
        changed = False
        for (piece_name, design), path in zip(pieces, designs, strict=True):
            rep, moved = ends.get(piece_name, {}), False
            free = not design.get("floor_param") and hem_extra_param(design)  # a floor-length hem rests on the floor, whatever it rose
            if "hem_y" in rep:
                designed.setdefault(piece_name, rep["hem_y"] + float(design.get("hem_extra") or 0.0))
                if free:
                    design["hem_target_y"] = round(designed[piece_name], 1)  # where the design puts the hem, kept with the design to check the drape by
            shirt = design.get("settings", {}).get("meta.upper") == "Shirt" and not design.get("settings", {}).get("meta.bottom")
            if free and shirt and first and rep.get("girth"):
                design["hem_girth"] = round(rep["girth"] * HEM_EASE, 1)  # the hem is cut wide enough first; the rise it leaves is read next
                moved = True
            elif free and "hem" in rep and abs(rep["hem"] - float(design.get("hem_extra") or 0.0)) > END_TOLERANCE:
                design["hem_extra"] = round(clip(rep["hem"], MAX_EXTRA), 2)
                moved = True
            elif design.get("floor_param") and "hem_floor" in rep:
                short = rep["hem_floor"] - float(design.get("hem_gap") or 0.0)  # a floor-length hem that hung up on the hips stops above its gap
                if abs(short) > END_TOLERANCE:
                    design["hem_extra"] = step(design.get("hem_extra"), short)
                    moved = True
            if first and rep.get("cuff_girth") and design.get("settings", {}).get("sleeve.sleeveless") is False:
                design["cuff_girth"] = round(rep["cuff_girth"] * CUFF_EASE, 1)  # the cuff must close round the arm where it sits
                moved = True
            if to_wrist(design) and "cuff_wrist" in rep:
                short = rep["cuff_wrist"] + WRIST_COVER  # a sleeve to the wrist ends just past it, whatever its cap and the shoulder took up
                if abs(short) > END_TOLERANCE:
                    design["cuff_extra"] = step(design.get("cuff_extra"), short)
                    moved = True
            elif "cuff" in rep and abs(rep["cuff"] - float(design.get("cuff_extra") or 0.0)) > END_TOLERANCE:
                design["cuff_extra"] = round(clip(rep["cuff"], MAX_EXTRA), 2)
                moved = True
            if moved:
                design["length_param"] = hem_extra_param(design)
                self.box(piece_name, body, design, path)
                changed = True
        return changed

    def _tidy_host(self, name: str) -> None:
        return None


def read_ends(out: str) -> dict:
    """The free ends a drape reported on its RESULT line (`free_ends`): {piece: {end: cm}}; empty when it reported none."""
    line = next((ln for ln in out.splitlines() if ln.startswith("RESULT ")), None)
    return json.loads(line.removeprefix("RESULT ")).get("ends", {}) if line else {}


def hem_at(designed: dict[str, float]) -> str:
    return ",".join(f"{k}={v}" for k, v in designed.items())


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
