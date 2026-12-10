import json
import urllib.request

from worker import health


def _get(server, path):
    with urllib.request.urlopen(f"http://127.0.0.1:{server.server_address[1]}{path}") as resp:
        return resp.status, json.load(resp)


def test_version_reports_the_release(monkeypatch):
    monkeypatch.delenv("DD_SERVICE", raising=False)
    monkeypatch.delenv("APP_ENV", raising=False)
    monkeypatch.setenv("DD_VERSION", "sha-1a2b3c4")
    monkeypatch.setenv("DD_GIT_COMMIT_SHA", "1a2b3c4d5e6f")
    monkeypatch.setenv("DD_ENV", "staging")
    server = health.serve(0, lambda: True)
    try:
        assert _get(server, "/version") == (200, {"service": "apparule-api-tryon", "version": "sha-1a2b3c4", "commit": "1a2b3c4d5e6f", "env": "staging"})
    finally:
        server.shutdown()


def test_version_service_follows_dd_service(monkeypatch):
    monkeypatch.setenv("DD_SERVICE", "apparule-tryon-drape")
    server = health.serve(0, lambda: True)
    try:
        assert _get(server, "/version")[1]["service"] == "apparule-tryon-drape"
    finally:
        server.shutdown()
