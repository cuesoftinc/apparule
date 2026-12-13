"""Object stores: a local directory (tests, dev), MinIO/S3 (compose, self-host) and Cloud Storage (cloud), as api/media/storage."""

from __future__ import annotations

import asyncio
import io
import os
from pathlib import Path

from .config import Config
from .ports import ObjectMissing, ObjectStore, ObjectTooLarge


class LocalStore:
    """A directory standing in for the bucket; keys are paths below it."""

    def __init__(self, root: str | Path, bucket: str = "local"):
        self.bucket = bucket
        self._root = Path(root).resolve()

    def _path(self, key: str) -> Path:
        path = (self._root / key).resolve()
        if self._root not in path.parents:
            raise ValueError("key outside the store")
        return path

    async def get(self, key: str, limit: int | None = None) -> bytes:
        def read() -> bytes:
            with self._path(key).open("rb") as f:
                if limit is not None and os.fstat(f.fileno()).st_size > limit:
                    raise ObjectTooLarge(key)
                data = f.read() if limit is None else f.read(limit + 1)
            if limit is not None and len(data) > limit:
                raise ObjectTooLarge(key)
            return data

        try:
            return await asyncio.to_thread(read)
        except FileNotFoundError:
            raise ObjectMissing(key) from None

    async def put(self, key: str, data: bytes, content_type: str) -> None:
        def write() -> None:
            path = self._path(key)
            path.parent.mkdir(parents=True, exist_ok=True)
            tmp = path.with_name(path.name + ".part")
            tmp.write_bytes(data)
            tmp.replace(path)

        await asyncio.to_thread(write)

    async def exists(self, key: str) -> bool:
        return await asyncio.to_thread(self._path(key).is_file)


class S3Store:
    def __init__(self, bucket: str, endpoint: str, access_key: str, secret_key: str, secure: bool):
        from minio import Minio

        self.bucket = bucket
        self._client = Minio(endpoint, access_key=access_key, secret_key=secret_key, secure=secure)

    async def get(self, key: str, limit: int | None = None) -> bytes:
        from minio.error import S3Error

        def read() -> bytes:
            try:
                if limit is not None and self._client.stat_object(self.bucket, key).size > limit:
                    raise ObjectTooLarge(key)
                resp = self._client.get_object(self.bucket, key)
            except S3Error as exc:
                if exc.code in ("NoSuchKey", "NoSuchObject", "NotFound"):
                    raise ObjectMissing(key) from exc
                raise
            try:
                data = resp.read() if limit is None else resp.read(limit + 1)
                if limit is not None and len(data) > limit:
                    raise ObjectTooLarge(key)
                return data
            finally:
                resp.close()
                resp.release_conn()

        return await asyncio.to_thread(read)

    async def put(self, key: str, data: bytes, content_type: str) -> None:
        await asyncio.to_thread(self._client.put_object, self.bucket, key, io.BytesIO(data), len(data), content_type=content_type)

    async def exists(self, key: str) -> bool:
        from minio.error import S3Error

        def stat() -> bool:
            try:
                self._client.stat_object(self.bucket, key)
            except S3Error as exc:
                if exc.code in ("NoSuchKey", "NoSuchObject", "NotFound"):
                    return False
                raise
            return True

        return await asyncio.to_thread(stat)


class GCSStore:
    """Cloud Storage with Application Default Credentials."""

    def __init__(self, bucket: str):
        from google.cloud import storage

        self.bucket = bucket
        self._bucket = storage.Client().bucket(bucket)

    async def get(self, key: str, limit: int | None = None) -> bytes:
        from google.api_core.exceptions import NotFound

        def read() -> bytes:
            blob = self._bucket.get_blob(key)
            if blob is None:
                raise NotFound(key)
            if limit is not None and (blob.size or 0) > limit:
                raise ObjectTooLarge(key)
            data = blob.download_as_bytes() if limit is None else blob.download_as_bytes(start=0, end=limit)
            if limit is not None and len(data) > limit:
                raise ObjectTooLarge(key)
            return data

        try:
            return await asyncio.to_thread(read)
        except NotFound as exc:
            raise ObjectMissing(key) from exc

    async def put(self, key: str, data: bytes, content_type: str) -> None:
        await asyncio.to_thread(self._bucket.blob(key).upload_from_string, data, content_type=content_type)

    async def exists(self, key: str) -> bool:
        return await asyncio.to_thread(self._bucket.blob(key).exists)


def from_config(config: Config) -> ObjectStore:
    if config.storage_driver == "local":
        return LocalStore(config.storage_local_dir, config.storage_bucket)
    if config.storage_driver == "s3":
        return S3Store(config.storage_bucket, config.storage_endpoint, config.storage_access_key, config.storage_secret_key, config.storage_use_ssl)
    return GCSStore(config.storage_bucket)
