import json
import os
from pathlib import Path

import pytest

# In the image the schemas are copied to ./contract; in the repo they live in
# api/common/contract.
CONTRACT_DIR = Path(os.environ.get("CONTRACT_DIR", Path(__file__).resolve().parents[2] / "common" / "contract"))
os.environ["CONTRACT_DIR"] = str(CONTRACT_DIR)
os.environ["CLASSIFIER"] = "fake"
os.environ["TEST_MODE"] = "true"

from app.config import Settings, get_settings, policy_of  # noqa: E402
from classifier.fake import FakeClassifier  # noqa: E402
from contract import Contract  # noqa: E402
from gate.service import Gate  # noqa: E402


@pytest.fixture(autouse=True)
def fresh_settings(monkeypatch):
    for name in ("K_SERVICE", "INTERNAL_AUDIENCE", "INTERNAL_INVOKERS"):
        monkeypatch.delenv(name, raising=False)
    get_settings.cache_clear()
    yield
    get_settings.cache_clear()


@pytest.fixture(scope="session")
def contract() -> Contract:
    return Contract(CONTRACT_DIR)


@pytest.fixture
def settings() -> Settings:
    return Settings()


@pytest.fixture
def gate(settings, contract) -> Gate:
    return Gate(FakeClassifier(), policy_of(settings), settings, contract)


def example(name: str) -> dict:
    return json.loads((CONTRACT_DIR / "examples" / "http" / f"{name}.json").read_text(encoding="utf-8"))
