"""Fakes for tests and local runs: an in-memory store that can fail on demand, a sender that records the bus, a scripted processor."""

from __future__ import annotations

import json
import threading
from pathlib import Path

from .ports import ObjectMissing, ObjectTooLarge


class MemoryStore:
    bucket = "apparule-local"

    def __init__(self) -> None:
        self.objects: dict[str, bytes] = {}
        self.types: dict[str, str] = {}
        self.failures: dict[str, int] = {}  # operation -> how many of its next calls raise
        self.down_for: str | None = None  # every call on a key containing this raises
        self.calls: list[tuple[str, str]] = []
        self.error: Exception = ConnectionError("storage away")  # what a failing call raises

    def _check(self, op: str, key: str) -> None:
        self.calls.append((op, key))
        if self.down_for and self.down_for in key:
            raise self.error
        if self.failures.get(op, 0) > 0:
            self.failures[op] -= 1
            raise self.error

    async def get(self, key: str, limit: int | None = None) -> bytes:
        self._check("get", key)
        if key not in self.objects:
            raise ObjectMissing(key)
        if limit is not None and len(self.objects[key]) > limit:
            raise ObjectTooLarge(key)
        return self.objects[key]

    async def put(self, key: str, data: bytes, content_type: str) -> None:
        self._check("put", key)
        self.objects[key] = data
        self.types[key] = content_type

    async def exists(self, key: str) -> bool:
        self._check("exists", key)
        return key in self.objects


class RecordingSender:
    """The bus as a list of (topic, key, value). `failures` makes the next sends raise."""

    def __init__(self) -> None:
        self.sent: list[tuple[str, str, dict]] = []
        self.failures = 0

    async def send(self, topic: str, key: str, value: dict) -> None:
        if self.failures > 0:
            self.failures -= 1
            raise ConnectionError("broker away")
        self.sent.append((topic, key, value))

    def on(self, topic: str) -> list[tuple[str, dict]]:
        return [(key, value) for t, key, value in self.sent if t == topic]


class FakeProcessor:
    """Answers from a script, one step per call: "ok", "group" (ok, read off one wearer cut out of a group photo), ("failed", reason), "busy" (a taken quota),
    "raise" or "block" (waits for cancel()). The last step repeats."""

    ALONE = b"\xff\xd8\xff-one-wearer"  # the cut-out a "group" reading carries
    OTHER = b"\xff\xd8\xff-the-other-wearer"  # the other sex's cut-out a "couple" reading carries

    def __init__(self, *script) -> None:
        self.script = list(script) or ["ok"]
        self.calls: list[dict] = []
        self.images: list[list[bytes]] = []
        self.cancelled = threading.Event()

    def cancel(self) -> None:
        self.cancelled.set()

    def process(self, job: dict, image_paths: list[Path], out_dir: Path) -> dict:
        step = self.script[min(len(self.calls), len(self.script) - 1)]
        self.calls.append(job)
        self.images.append([p.read_bytes() for p in image_paths])
        if step == "block":
            self.cancelled.wait(30)
            return {"status": "failed", "reason": "cancelled"}
        if step == "busy":
            return {"job_id": job["job_id"], "status": "busy", "reason": "a quota is taken"}
        if step == "raise":
            raise RuntimeError("boom")
        if isinstance(step, tuple):
            return {"job_id": job["job_id"], "status": "failed", "reason": step[1]}
        out_dir.mkdir(parents=True, exist_ok=True)
        job_id = job["job_id"]
        reading = {"design": {"settings": {"meta.upper": "Shirt"}}, "wearer": job.get("wearer_hint") or "female", "base_colour": "#3b4f7a", "summary": "a shirt"}
        if step in ("group", "couple"):
            import base64

            reading |= {"people": 5, "wearer_box": [200, 350, 1000, 650], "garment_picture": base64.b64encode(self.ALONE).decode()}
            if step == "couple":
                reading |= {"wearer_pictures": {"male": base64.b64encode(self.OTHER).decode()}}
        (out_dir / f"{job_id}.glb").write_bytes(b"glTF-" + job_id.encode())
        (out_dir / f"{job_id}.preview.png").write_bytes(b"\x89PNG-" + job_id.encode())
        (out_dir / f"{job_id}.design.json").write_text(json.dumps(reading))
        (out_dir / f"{job_id}.cloth.npz").write_bytes(b"npz-" + job_id.encode())
        return {"job_id": job_id, "status": "ready", "wearer": reading["wearer"], "base_colour": reading["base_colour"], "reason": ""}
