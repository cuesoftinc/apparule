from fastapi import FastAPI
from fastapi.testclient import TestClient

from health import router

app = FastAPI()
app.include_router(router)


def test_version_reports_the_release(monkeypatch):
    for key in ("DD_SERVICE", "DD_ENV", "APP_ENV"):
        monkeypatch.delenv(key, raising=False)
    monkeypatch.setenv("DD_VERSION", "sha-1a2b3c4")
    monkeypatch.setenv("DD_GIT_COMMIT_SHA", "1a2b3c4d5e6f")
    monkeypatch.setenv("DD_ENV", "staging")
    body = TestClient(app).get("/version").json()
    assert body == {"service": "apparule-api-segmentation", "version": "sha-1a2b3c4", "commit": "1a2b3c4d5e6f", "env": "staging"}


def test_version_service_follows_dd_service(monkeypatch):
    monkeypatch.setenv("DD_SERVICE", "apparule-api-segmentation-x")
    assert TestClient(app).get("/version").json()["service"] == "apparule-api-segmentation-x"
