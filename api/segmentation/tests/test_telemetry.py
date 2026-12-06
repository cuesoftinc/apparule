import json
import logging

from telemetry import JSONFormatter


def _line(monkeypatch, version):
    if version is None:
        monkeypatch.delenv("DD_VERSION", raising=False)
    else:
        monkeypatch.setenv("DD_VERSION", version)
    record = logging.LogRecord("t", logging.INFO, __file__, 1, "ran", None, None)
    return json.loads(JSONFormatter().format(record))


def test_line_carries_the_release_when_dd_version_is_set(monkeypatch):
    assert _line(monkeypatch, "sha-1a2b3c4")["dd.version"] == "sha-1a2b3c4"


def test_line_carries_no_release_without_dd_version(monkeypatch):
    assert "dd.version" not in _line(monkeypatch, None)
    assert "dd.version" not in _line(monkeypatch, " ")
