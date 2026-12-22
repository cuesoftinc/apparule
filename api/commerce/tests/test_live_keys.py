"""Outside production commerce refuses a live payment key, by name and never by value."""

import pytest
from pydantic import ValidationError

from app.config import Settings

BASE = {"STORAGE_BUCKET": "bucket", "STORAGE_PREFIX": "apparule/test", "BUS_DRIVER": "pubsub", "PUBSUB_PROJECT": "p"}


@pytest.fixture(autouse=True)
def clean_env(monkeypatch):
    for name in ("DD_ENV", "APP_ENV", "GOOGLE_CLOUD_PROJECT", "PAYSTACK_SECRET_KEY", "STRIPE_SECRET_KEY", "KAFKA_BROKERS"):
        monkeypatch.delenv(name, raising=False)
    for name, value in BASE.items():
        monkeypatch.setenv(name, value)


def load(monkeypatch, **env: str) -> Settings:
    for name, value in env.items():
        monkeypatch.setenv(name, value)
    return Settings(_env_file=None)


@pytest.mark.parametrize("name,value", [("PAYSTACK_SECRET_KEY", "sk_live_abc"), ("STRIPE_SECRET_KEY", "rk_live_abc")])  # pragma: allowlist secret
@pytest.mark.parametrize("where", [{"DD_ENV": "staging"}, {"GOOGLE_CLOUD_PROJECT": "sandbox-e306a"}, {}])
def test_a_live_key_outside_production_stops_startup(monkeypatch, name, value, where):
    with pytest.raises(ValidationError) as caught:
        load(monkeypatch, **where, **{name: value})
    assert f"{name} is a live key outside production" in str(caught.value)


def test_the_error_never_carries_the_key(monkeypatch):
    with pytest.raises(ValidationError) as caught:
        load(monkeypatch, DD_ENV="staging", PAYSTACK_SECRET_KEY="sk_live_abc")  # pragma: allowlist secret
    assert "sk_live_abc" not in str(caught.value)


def test_test_keys_start_anywhere_and_production_keeps_its_live_keys(monkeypatch):
    assert load(monkeypatch, DD_ENV="staging", PAYSTACK_SECRET_KEY="sk_test_abc", STRIPE_SECRET_KEY="sk_test_abc")  # pragma: allowlist secret
    assert load(monkeypatch, DD_ENV="production", PAYSTACK_SECRET_KEY="sk_live_abc", STRIPE_SECRET_KEY="sk_live_abc")  # pragma: allowlist secret
    assert load(monkeypatch, APP_ENV="production", PAYSTACK_SECRET_KEY="sk_live_abc")  # pragma: allowlist secret
