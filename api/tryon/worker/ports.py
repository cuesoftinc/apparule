"""What the handler needs from the outside, as protocols: tests and local runs inject fakes, the entry point injects Kafka, the object store and the GPU pipeline."""

from __future__ import annotations

from pathlib import Path
from typing import Protocol


class ObjectMissing(Exception):
    """The object does not exist."""


class ObjectTooLarge(Exception):
    """The object is bigger than the limit the caller gave."""


class ObjectStore(Protocol):
    bucket: str

    async def get(self, key: str, limit: int | None = None) -> bytes:
        """The object's bytes. With `limit`, raises ObjectTooLarge when its stored size or the bytes read exceed it."""

    async def put(self, key: str, data: bytes, content_type: str) -> None: ...

    async def exists(self, key: str) -> bool: ...


class Sender(Protocol):
    """The bus itself: one JSON value onto one topic."""

    async def send(self, topic: str, key: str, value: dict) -> None: ...


class Producer(Protocol):
    async def send(self, event: str, key: str, data: dict, request_id: str | None = None) -> None:
        """A validated envelope for `event`, carrying the request_id of the request it answers."""

    async def dead_letter(self, key: str, value: dict) -> None:
        """A raw record onto the dead-letter topic."""


class Processor(Protocol):
    def process(self, job: dict, image_paths: list[Path], out_dir: Path) -> dict:
        """Builds the garment for one job. Returns the `post3d.run_job` result: status ready or failed, wearer, base_colour, reason.

        On ready it has written `<job_id>.glb`, `<job_id>.preview.png`, `<job_id>.design.json` and `<job_id>.cloth.npz` into out_dir.
        It runs in a worker thread and may block; an optional `cancel()` stops what it runs."""
