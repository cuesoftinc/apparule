"""The telemetry formatter against the observability repository's golden fixtures; one copy in every Python service."""

import json
import logging
from pathlib import Path

import pytest

try:
    import telemetry
except ImportError:  # api/tryon keeps the module at worker/logs.py
    from worker import logs as telemetry

FIXTURES = next(p for p in Path(__file__).resolve().parents if (p / "common/contract/observability").is_dir()) / "common/contract/observability"
RECORDS = json.loads((FIXTURES / "log-records.json").read_text())
SEVERITIES = json.loads((FIXTURES / "cloud-logging-severity.json").read_text())

KEYS = {
    "level": "level",
    "message": "message",
    "timestamp": "timestamp",
    "observedTimestamp": "observed_timestamp",
    "service": "service",
    "env": "env",
    "version": "version",
    "context": "context",
    "stack": "stack",
    "exceptionType": "exception_type",
    "exceptionMessage": "exception_message",
    "attributes": "attributes",
    "resource": "resource",
    "trace": "trace",
}


@pytest.mark.parametrize("case", RECORDS, ids=lambda c: c["name"])
def test_build_record_matches_the_golden_fixture(case):
    got = telemetry.build_record(**{KEYS[k]: v for k, v in case["input"].items()})
    assert got == case["expected"]


@pytest.mark.parametrize("row", SEVERITIES, ids=lambda r: r["severityText"])
def test_stdout_severity_table(row):
    assert telemetry.cloud_logging_severity_of(row["severityText"]) == row["severity"]


def _line(monkeypatch, level=logging.INFO, exc=None, extra=None, name="t", env=None, service="apparule-api-test"):
    for key in ("DD_ENV", "APP_ENV", "DD_VERSION", "DD_SERVICE", "GOOGLE_CLOUD_PROJECT", "GCP_PROJECT", "GCLOUD_PROJECT"):
        monkeypatch.delenv(key, raising=False)
    for key, value in (env or {}).items():
        monkeypatch.setenv(key, value)
    record = logging.LogRecord(name, level, __file__, 1, "ran %s", ("ok",), exc)
    for key, value in (extra or {}).items():
        setattr(record, key, value)
    return json.loads(telemetry.JSONFormatter(service).format(record))


@pytest.mark.parametrize(
    ("level", "text", "severity"),
    [
        (5, "TRACE", "DEBUG"),
        (logging.DEBUG, "DEBUG", "DEBUG"),
        (logging.INFO, "INFO", "INFO"),
        (logging.WARNING, "WARN", "WARNING"),
        (logging.ERROR, "ERROR", "ERROR"),
        (logging.CRITICAL, "FATAL", "CRITICAL"),
    ],
)
def test_every_python_level_carries_its_cloud_severity(monkeypatch, level, text, severity):
    line = _line(monkeypatch, level)
    assert line["severity"] == severity
    assert line["SeverityText"] == text
    assert next(iter(line)) == "severity"


def test_line_is_the_contract_record(monkeypatch):
    line = _line(monkeypatch, env={"APP_ENV": "production", "DD_VERSION": "sha-1a2b3c4"}, extra={"order_id": "o1", "color_message": "x"})
    assert line["Body"] == "ran ok"
    assert line["dd.service"] == "apparule-api-test"
    assert line["dd.env"] == "production"
    assert line["dd.version"] == "sha-1a2b3c4"
    assert line["Resource"]["service.version"] == "sha-1a2b3c4"
    assert line["Attributes"] == {"code.namespace": "t", "order_id": "o1"}


def test_no_release_without_dd_version(monkeypatch):
    line = _line(monkeypatch)
    assert "dd.version" not in line
    assert "service.version" not in line["Resource"]


def test_dd_service_wins_over_the_default(monkeypatch):
    assert _line(monkeypatch, env={"DD_SERVICE": "apparule-tryon-drape"})["dd.service"] == "apparule-tryon-drape"


def test_exception_fields_come_from_exc_info(monkeypatch):
    try:
        raise ValueError("bad row")
    except ValueError:
        import sys

        line = _line(monkeypatch, logging.ERROR, exc=sys.exc_info())
    attrs = line["Attributes"]
    assert attrs["exception.type"] == "ValueError"
    assert attrs["exception.message"] == "bad row"
    assert "Traceback" in attrs["exception.stacktrace"]


def test_a_bare_error_attribute_is_rehomed(monkeypatch):
    attrs = _line(monkeypatch, extra={"error": "oops"})["Attributes"]
    assert "error" not in attrs
    assert attrs["errorDetail"] == "oops"


@pytest.mark.parametrize(
    ("explicit", "project", "hint", "want"),
    [
        ("production", "x-staging", "", "production"),
        ("STAGING", "", "", "staging"),
        ("local", "", "production", "development"),
        ("", "apparule-website", "", "production"),
        ("", "sandbox-e306a", "", "staging"),
        ("", "apparule-staging", "", "staging"),
        ("", "", "production", "production"),
        ("bogus", "", "", "development"),
        ("", "", "", "development"),
    ],
)
def test_env_resolution_order(explicit, project, hint, want):
    assert telemetry.resolve_env(explicit, project, hint) == want


def test_active_trace_is_none_without_a_span():
    assert telemetry.active_trace() is None


def test_active_trace_reads_the_ddtrace_span(monkeypatch):
    ddtrace = pytest.importorskip("ddtrace")
    with ddtrace.tracer.trace("t") as span:
        got = telemetry.active_trace()
    assert got["ddSpanId"] == str(span.span_id)
    assert got["traceIdHex"] == f"{span.trace_id:032x}"
    assert got["ddTraceId"] == str(span.trace_id & 0xFFFFFFFFFFFFFFFF)


def _run_asgi(middleware, scope, messages):
    import asyncio

    sent = []

    async def send(message):
        sent.append(message["type"] + (":more" if message.get("more_body") else ""))

    async def app(_scope, _receive, send_):
        for message in messages:
            await send_(message)

    async def receive():
        return {"type": "http.request"}

    asyncio.run(middleware(app)(scope, receive, send))
    return sent


def test_traces_are_flushed_after_the_app_returns_and_before_the_last_byte_of_the_response():
    import asyncio

    FlushBeforeResponseEnd = telemetry.FlushBeforeResponseEnd

    events = []
    messages = [
        {"type": "http.response.start", "status": 200},
        {"type": "http.response.body", "body": b"a", "more_body": True},
        {"type": "http.response.body", "body": b"b"},
    ]
    sent = []

    async def send(message):
        sent.append(message["type"] + (":more" if message.get("more_body") else ""))
        events.append("send " + sent[-1])

    async def app(_scope, _receive, send_):
        for message in messages:
            await send_(message)
        events.append("app returned")

    async def receive():
        return {"type": "http.request"}

    wrapped = FlushBeforeResponseEnd(app, flush=lambda: events.append("flush"))
    asyncio.run(wrapped({"type": "http", "path": "/internal/settle"}, receive, send))
    assert events == ["send http.response.start", "send http.response.body:more", "app returned", "flush", "send http.response.body"]
    assert sent == ["http.response.start", "http.response.body:more", "http.response.body"]


def test_probes_and_other_protocols_are_not_flushed():
    FlushBeforeResponseEnd = telemetry.FlushBeforeResponseEnd

    events = []
    middleware = lambda app: FlushBeforeResponseEnd(app, flush=lambda: events.append("flush"))  # noqa: E731
    body = [{"type": "http.response.body", "body": b""}]
    _run_asgi(middleware, {"type": "http", "path": "/health"}, body)
    _run_asgi(middleware, {"type": "lifespan"}, body)
    assert events == []


def test_a_failing_flush_does_not_change_the_response():
    FlushBeforeResponseEnd = telemetry.FlushBeforeResponseEnd

    def boom():
        raise RuntimeError("agent down")

    sent = _run_asgi(
        lambda app: FlushBeforeResponseEnd(app, flush=boom),
        {"type": "http", "path": "/x"},
        [{"type": "http.response.body", "body": b""}],
    )
    assert sent == ["http.response.body"]
