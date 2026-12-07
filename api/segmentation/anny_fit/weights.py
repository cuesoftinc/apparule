"""The trained anny_fit_v1 files the service image carries, pinned by SHA-256, and the one step that downloads them.

Standalone on purpose (standard library only, no imports from this service): the image build copies only this file to fetch the
weights into ANNY_FIT_MODELS, so that layer is cached until a pin changes. `python weights.py DEST [BASE_URL]` fetches and checks
every file (BASE_URL defaults to the release folder; another host serves the same pinned files); `python weights.py --check DEST` only
checks a folder. A file whose hash differs is never kept.
"""

import hashlib
import sys
import urllib.request
from pathlib import Path

# The release asset folder the image build reads the weights from (anny_fit_v1 trained 4 Dec 2026, SYNTHETIC: Anny captures only).
BASE_URL = "https://github.com/cuesoftinc/apparule/releases/download/anny-fit-v1"
FILES = {
    "meta.json": "5b6528e0f90b4bd7c92d68822fbdc71212ad89019368d19e915337faf0681ddf",
    "net.npz": "caa6b6ec00ceab70b95cfa165a8f358da119f31f0c706af1d12706970cc63468",
    "envelope.npz": "f8f8ca218765cf614d25b2dd1ae156ca1bc9580acc3547f69fe49675e4f52489",
}


class WeightsMismatch(Exception):
    pass


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def check(dest: Path, files: dict[str, str] = FILES) -> None:
    """Raises WeightsMismatch naming every file that is missing or whose hash is not its pin."""
    bad = [name for name, pin in files.items() if not (dest / name).is_file() or sha256(dest / name) != pin]
    if bad:
        raise WeightsMismatch(f"{dest}: {', '.join(bad)} missing or not the pinned anny_fit_v1 file")


def fetch(dest: Path, base_url: str = BASE_URL, files: dict[str, str] = FILES) -> None:
    dest.mkdir(parents=True, exist_ok=True)
    for name, pin in files.items():
        part = dest / f"{name}.part"
        with urllib.request.urlopen(f"{base_url}/{name}", timeout=120) as resp, open(part, "wb") as out:
            while block := resp.read(1 << 20):
                out.write(block)
        got = sha256(part)
        if got != pin:
            part.unlink()
            raise WeightsMismatch(f"{base_url}/{name}: sha256 {got}, pinned {pin}")
        part.replace(dest / name)
    check(dest, files)


def main(args: list[str]) -> None:
    if args[:1] == ["--check"] and len(args) == 2:
        check(Path(args[1]))
        print(f"{args[1]}: {len(FILES)} anny_fit_v1 files match their pins")
    elif len(args) in (1, 2) and not args[0].startswith("-"):
        fetch(Path(args[0]), (args[1] if len(args) == 2 and args[1] else BASE_URL).rstrip("/"))
        print(f"fetched {len(FILES)} anny_fit_v1 files into {args[0]}")
    else:
        sys.exit("usage: python weights.py DEST [BASE_URL] | --check DEST")


if __name__ == "__main__":
    main(sys.argv[1:])
