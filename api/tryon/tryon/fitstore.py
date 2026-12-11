"""Where `service.fit` finds a draped garment and puts the fitted body: a directory (dev, tests) or Cloud Storage (`gs://<bucket>`).

In a bucket the garment sits beside its glb, `<env>/media/garment3d/<id>/<job>.cloth.npz` and `.design.json` (the garment worker uploads them with the glb), and the fit is
written to `<env>/media/garment3d/fit/<post>/<garment job>-<hash>.glb`, which is the key the API signs. The bucket is only ever written to create: a fit is never overwritten.
"""

from __future__ import annotations

import os
import tempfile
from pathlib import Path
from typing import Protocol


def under(root: Path, *parts: str) -> Path:
    """`root/parts` resolved, or ValueError when it leaves `root`."""
    base = os.path.realpath(root)
    full = os.path.realpath(os.path.join(base, *parts))
    if not full.startswith(base + os.sep):
        raise ValueError("path outside the store")
    return Path(full)


class FitStore(Protocol):
    def get(self, glb_key: str, stem: str, suffix: str) -> Path | None:
        """The garment's `<stem>.<suffix>` as a local file, or None when the garment was never draped."""

    def existing_fit(self, post: str, digest: str, glb_key: str) -> str | None:
        """The key of the fit already made for this post and measures, if any."""

    def put_fit(self, post: str, digest: str, glb_key: str, src: Path) -> str:
        """Keeps the fitted glb and answers its key."""


class LocalFitStore:
    """`<root>/<stem>.cloth.npz` in, `<root>/fit/<post>-<hash>.glb` out; the key is the file's path."""

    def __init__(self, root: Path):
        self._root = Path(root)

    def get(self, glb_key: str, stem: str, suffix: str) -> Path | None:
        try:
            path = under(self._root, f"{stem}.{suffix}")
        except ValueError:
            return None
        return path if path.exists() else None

    def _out(self, post: str, digest: str) -> Path:
        return under(self._root, "fit", f"{post}-{digest}.glb")

    def existing_fit(self, post: str, digest: str, glb_key: str) -> str | None:
        out = self._out(post, digest)
        return str(out) if out.exists() else None

    def put_fit(self, post: str, digest: str, glb_key: str, src: Path) -> str:
        out = self._out(post, digest)
        out.parent.mkdir(parents=True, exist_ok=True)
        src.replace(out)
        return str(out)


class GcsFitStore:
    """A bucket through the blocking `worker.blobs` interface; garments downloaded for a fit stay in a scratch directory for the life of the process."""

    def __init__(self, blobs, scratch: Path | None = None):
        self._blobs = blobs
        self._scratch = Path(scratch) if scratch else Path(tempfile.mkdtemp(prefix="fitstore-"))
        self._scratch.mkdir(parents=True, exist_ok=True)

    @staticmethod
    def _base(glb_key: str) -> str:
        if not glb_key.endswith(".glb") or ".." in glb_key or "/media/" not in glb_key:
            raise ValueError("a garment key names a glb under media/")
        return glb_key[: -len(".glb")]

    @staticmethod
    def fit_key(post: str, digest: str, glb_key: str) -> str:
        """Per post and per garment, so one garment's fit is never another's."""
        stem = glb_key.rsplit("/", 1)[-1].removesuffix(".glb")
        return f"{glb_key.partition('/media/')[0]}/media/garment3d/fit/{post}/{stem}-{digest}.glb"

    def get(self, glb_key: str, stem: str, suffix: str) -> Path | None:
        if not glb_key:
            return None
        try:
            key = f"{self._base(glb_key)}.{suffix}"
        except ValueError:
            return None
        try:
            dest = under(self._scratch, f"{stem}.{suffix}")
        except ValueError:
            return None
        if not dest.exists():
            if not self._blobs.exists(key):
                return None
            dest.write_bytes(self._blobs.get(key))
        return dest

    def existing_fit(self, post: str, digest: str, glb_key: str) -> str | None:
        key = self.fit_key(post, digest, glb_key)
        return key if self._blobs.exists(key) else None

    def put_fit(self, post: str, digest: str, glb_key: str, src: Path) -> str:
        key = self.fit_key(post, digest, glb_key)
        if not self._blobs.exists(key):
            self._blobs.put(key, src.read_bytes(), "model/gltf-binary")
        return key


def open_store(spec: str | Path) -> FitStore:
    """`gs://<bucket>` is Cloud Storage; anything else is a directory."""
    text = str(spec)
    if text.startswith("gs://"):
        from worker.blobs import GcsBlobs

        return GcsFitStore(GcsBlobs(text[len("gs://") :].strip("/")))
    return LocalFitStore(Path(text))
