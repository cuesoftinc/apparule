"""Blocking object access for the code that runs in worker threads and in the job processes: a bucket (Cloud Storage) or a directory (tests, dev).

`put` never overwrites: the runtime accounts hold the creator role only, so a second write of a key is refused by the bucket. Callers check `exists` first.
"""

from __future__ import annotations

import os
from pathlib import Path
from typing import Protocol

from .ports import ObjectMissing


class Blobs(Protocol):
    def get(self, key: str) -> bytes: ...

    def put(self, key: str, data: bytes, content_type: str) -> None: ...

    def exists(self, key: str) -> bool: ...


class LocalBlobs:
    def __init__(self, root: str | Path):
        self._root = Path(root).resolve()

    def _path(self, key: str) -> Path:
        root = os.path.realpath(self._root)
        full = os.path.realpath(os.path.join(root, key))
        if not full.startswith(root + os.sep):
            raise ValueError("key outside the store")
        return Path(full)

    def get(self, key: str) -> bytes:
        try:
            return self._path(key).read_bytes()
        except FileNotFoundError:
            raise ObjectMissing(key) from None

    def put(self, key: str, data: bytes, content_type: str) -> None:
        path = self._path(key)
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)

    def exists(self, key: str) -> bool:
        return self._path(key).is_file()


class GcsBlobs:
    """Cloud Storage with Application Default Credentials."""

    def __init__(self, bucket: str):
        from google.cloud import storage

        self.bucket = bucket
        self._bucket = storage.Client().bucket(bucket)

    def get(self, key: str) -> bytes:
        from google.api_core.exceptions import NotFound

        try:
            return self._bucket.blob(key).download_as_bytes()
        except NotFound:
            raise ObjectMissing(key) from None

    def put(self, key: str, data: bytes, content_type: str) -> None:
        self._bucket.blob(key).upload_from_string(data, content_type=content_type)

    def exists(self, key: str) -> bool:
        return self._bucket.blob(key).exists()


def put_new(blobs: Blobs, key: str, data: bytes, content_type: str) -> None:
    """Writes `key` unless it is already there."""
    if not blobs.exists(key):
        blobs.put(key, data, content_type)


def open_blobs(driver: str, bucket: str, local_dir: str = "") -> Blobs:
    if driver == "local":
        return LocalBlobs(local_dir)
    if driver == "gcs":
        return GcsBlobs(bucket)
    raise ValueError(f"object driver {driver} is not supported for jobs")
