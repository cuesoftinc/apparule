"""Outside production commerce refuses a live payment key, by name and never by value."""

import traceback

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


@pytest.mark.parametrize("where", [{"DD_ENV": "staging"}, {}])
def test_the_error_never_carries_the_key(monkeypatch, where):
    """With nothing set the key is the last field read, where pydantic's input echo used to end."""
    with pytest.raises(ValidationError) as caught:
        load(monkeypatch, **where, PAYSTACK_SECRET_KEY="sk_live_" + "q" * 40)
    printed = "".join(traceback.format_exception(caught.value))  # what a failed start writes to the log
    assert "PAYSTACK_SECRET_KEY is a live key" in printed and "q" * 10 not in printed


def test_test_keys_start_anywhere_and_production_keeps_its_live_keys(monkeypatch):
    assert load(monkeypatch, DD_ENV="staging", PAYSTACK_SECRET_KEY="sk_test_abc", STRIPE_SECRET_KEY="sk_test_abc")  # pragma: allowlist secret
    assert load(monkeypatch, DD_ENV="production", PAYSTACK_SECRET_KEY="sk_live_abc", STRIPE_SECRET_KEY="sk_live_abc")  # pragma: allowlist secret
    assert load(monkeypatch, APP_ENV="production", PAYSTACK_SECRET_KEY="sk_live_abc")  # pragma: allowlist secret
