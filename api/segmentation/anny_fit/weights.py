"""The trained model files the service image carries (MODEL), pinned by SHA-256, and the one step that downloads them.

Standalone on purpose (standard library only, no imports from this service): the image build copies only this file to fetch the
weights into ANNY_FIT_MODELS, so that layer is cached until a pin changes. `python weights.py DEST [BASE_URL]` fetches and checks
every file (BASE_URL defaults to the release folder; another host serves the same pinned files); `python weights.py --check DEST` only
checks a folder. A file whose hash differs is never kept.
"""

import hashlib
import sys
import urllib.request
from pathlib import Path

# MODEL is anny_fit.estimate.MODEL_FOLDER, its release tag MODEL with hyphens, TRUTH_DEFINITIONS what its meta.json learnt.
MODEL = "anny_fit_v1_r3"  # trained 8 Dec 2026, SYNTHETIC: Anny captures only
TRUTH_DEFINITIONS = "2026-12-08: arms hanging, thigh at the gluteal furrow, sleeve outseam"
BASE_URL = "https://github.com/cuesoftinc/apparule/releases/download/anny-fit-v1-r3"
FILES = {
    "meta.json": "6f2d1f68e64871bffda914b955e589dac426e18cc730a1a4bb3894346112ca7b",
    "net.npz": "514f002dfcfd8ac49f820a67180e9443b3d4995a18e60d12f90cedc2b8ab8bcb",
    "envelope.npz": "1244a1102a75503fe127f5f8c9ab8d0ec4963b7bd6a3c7d1249ea267a8b7b2e4",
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
        raise WeightsMismatch(f"{dest}: {', '.join(bad)} missing or not the pinned {MODEL} file")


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
        print(f"{args[1]}: {len(FILES)} {MODEL} files match their pins")
    elif len(args) in (1, 2) and not args[0].startswith("-"):
        fetch(Path(args[0]), (args[1] if len(args) == 2 and args[1] else BASE_URL).rstrip("/"))
        print(f"fetched {len(FILES)} {MODEL} files into {args[0]}")
    else:
        sys.exit("usage: python weights.py DEST [BASE_URL] | --check DEST")


if __name__ == "__main__":
    main(sys.argv[1:])
