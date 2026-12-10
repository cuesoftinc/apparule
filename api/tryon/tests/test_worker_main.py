"""handlers_for: renders always, garments only with a drape: TRYON_DRAPE_JOB, or DRAPE_HOST with GARMENTCODE_DIR (otherwise garment_requested is skipped)."""

from __future__ import annotations

import importlib.util
import os
import sys

import pytest

if importlib.util.find_spec("jsonschema") is None and os.environ.get("WORKER_SITE"):
    sys.path.append(os.environ["WORKER_SITE"])
pytest.importorskip("jsonschema")

from worker import processor  # noqa: E402
from worker.__main__ import handlers_for  # noqa: E402
from worker.config import Config, ConfigError  # noqa: E402
from worker.topics import GARMENT_REQUESTED, RENDER_REQUESTED  # noqa: E402

ENV = {"KAFKA_BROKERS": "k:9092", "STORAGE_BUCKET": "b", "STORAGE_PREFIX": "apparule/stg"}


def test_render_only_without_garmentcode_dir():
    handlers, garments = handlers_for(Config.from_env(ENV), None, None, "renders")
    assert handlers == {RENDER_REQUESTED: "renders"}
    assert garments is None


def test_garments_join_with_garmentcode_dir(monkeypatch):
    monkeypatch.setattr(processor, "build", lambda config: "processor")
    handlers, garments = handlers_for(Config.from_env({**ENV, "GARMENTCODE_DIR": "/gc"}), None, None, "renders")
    assert set(handlers) == {RENDER_REQUESTED, GARMENT_REQUESTED}
    assert garments == "processor"


def test_a_drape_job_brings_garments_without_a_gpu_host(monkeypatch):
    monkeypatch.setattr(processor, "build", lambda config: "remote")
    env = {**ENV, "GARMENTCODE_DIR": "/gc", "TRYON_JOBS_PROJECT": "p", "TRYON_JOBS_REGION": "us-central1", "TRYON_DRAPE_JOB": "apparule-tryon-drape"}
    handlers, garments = handlers_for(Config.from_env(env), None, None, "renders")
    assert set(handlers) == {RENDER_REQUESTED, GARMENT_REQUESTED} and garments == "remote"


def test_a_body_job_alone_leaves_garments_where_they_are():
    env = {**ENV, "TRYON_JOBS_PROJECT": "p", "TRYON_JOBS_REGION": "us-central1", "TRYON_BODY_JOB": "apparule-tryon-body"}
    handlers, garments = handlers_for(Config.from_env(env), None, None, "renders")
    assert handlers == {RENDER_REQUESTED: "renders"} and garments is None


def test_garmentcode_dir_alone_starts_a_render_only_worker():
    config = Config.from_env({**ENV, "GARMENTCODE_DIR": "/gc"})
    assert processor.build(config) is None
    handlers, garments = handlers_for(config, None, None, "renders")
    assert handlers == {RENDER_REQUESTED: "renders"} and garments is None


def test_a_body_job_with_garmentcode_dir_still_skips_garments():
    env = {**ENV, "GARMENTCODE_DIR": "/gc", "TRYON_JOBS_PROJECT": "p", "TRYON_JOBS_REGION": "us-central1", "TRYON_BODY_JOB": "apparule-tryon-body"}
    handlers, garments = handlers_for(Config.from_env(env), None, None, "renders")
    assert set(handlers) == {RENDER_REQUESTED} and garments is None


def test_a_drape_job_without_garmentcode_dir_still_fails_loudly():
    env = {**ENV, "TRYON_JOBS_PROJECT": "p", "TRYON_JOBS_REGION": "us-central1", "TRYON_DRAPE_JOB": "apparule-tryon-drape"}
    with pytest.raises(ConfigError, match="GARMENTCODE_DIR"):
        handlers_for(Config.from_env(env), None, None, "renders")


def test_a_drape_host_without_a_garmentcode_dir_still_fails_loudly():
    with pytest.raises(ConfigError, match="GARMENTCODE_DIR"):
        processor.build(Config.from_env({**ENV, "DRAPE_HOST": "gpu1"}))
