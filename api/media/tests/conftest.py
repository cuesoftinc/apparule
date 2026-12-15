import json
import os
from pathlib import Path

import pytest

os.environ.setdefault("KAFKA_BROKERS", "localhost:9094")
os.environ.setdefault("STORAGE_BUCKET", "test-bucket")
os.environ.setdefault("STORAGE_PREFIX", "apparule/test")

from contract import Contract  # noqa: E402

CONTRACT_DIR = Path(os.environ.get("CONTRACT_DIR", Path(__file__).resolve().parents[2] / "common" / "contract"))


class MemoryStore:
    bucket = "apparule-local"

    def __init__(self):
        self.objects: dict[str, bytes] = {}
        self.types: dict[str, str] = {}

    async def get(self, key: str) -> bytes:
        return self.objects[key]

    async def put(self, key: str, data: bytes, content_type: str) -> None:
        self.objects[key] = data
        self.types[key] = content_type

    async def delete(self, key: str) -> None:
        self.objects.pop(key, None)
        self.types.pop(key, None)


@pytest.fixture(scope="session")
def contract() -> Contract:
    return Contract(CONTRACT_DIR)


@pytest.fixture
def store() -> MemoryStore:
    return MemoryStore()


def example(name: str) -> dict:
    return json.loads((CONTRACT_DIR / "examples" / f"{name}.json").read_text(encoding="utf-8"))
