"""Structured logs on stdout as the shared observability contract record (cuesoftinc/observability spec/CONTRACT.md).

One OTel record per line, led by Cloud Logging's `severity`, correlated to the active ddtrace span.
The never-log list of each service still applies: ids, codes and counts only.
This file is copied byte for byte into every Python service; check-python-telemetry-parity.sh holds the copies equal.
"""

import asyncio
import json
import logging
import os
import re
import sys
from datetime import UTC, datetime

_SEVERITY_NUMBER = {"TRACE": 1, "DEBUG": 5, "INFO": 9, "WARN": 13, "ERROR": 17, "FATAL": 21}
_CLOUD_SEVERITY = {"TRACE": "DEBUG", "DEBUG": "DEBUG", "INFO": "INFO", "WARN": "WARNING", "ERROR": "ERROR", "FATAL": "CRITICAL"}
_ALIASES = {
    "trace": "TRACE",
    "verbose": "TRACE",
    "debug": "DEBUG",
    "info": "INFO",
    "log": "INFO",
    "warn": "WARN",
    "warning": "WARN",
    "error": "ERROR",
    "fatal": "FATAL",
    "critical": "FATAL",
}
_CLASS_LIKE = re.compile(r"^[\w$.]+$")
_CODE_SUFFIX = re.compile(r"\s*\[[A-Z][A-Z0-9_]*\]$")

# uvicorn adds color_message, an ANSI-coloured copy of the message; ddtrace log injection adds dd fields the record builds itself.
_RESERVED = set(logging.LogRecord("", 0, "", 0, "", None, None).__dict__) | {"message", "asctime", "color_message", "dd", "taskName"}


def normalize_severity(level: str) -> str:
    return _ALIASES.get(str(level).lower(), "INFO")


def severity_number_of(severity: str) -> int:
    return _SEVERITY_NUMBER.get(severity, 0)


def cloud_logging_severity_of(severity: str) -> str:
    return _CLOUD_SEVERITY.get(severity, "INFO")


def _parse_stack_head(stack: str) -> tuple[str, str]:
    if not stack:
        return "", ""
    first = stack.split("\n", 1)[0]
    colon = first.find(":")
    head = first if colon < 0 else first[:colon]
    candidate = _CODE_SUFFIX.sub("", head.strip()).strip()
    if not _CLASS_LIKE.match(candidate):
        return "", ""
    return candidate, ("" if colon < 0 else first[colon + 1 :].strip())


def parse_exception_type(stack: str) -> str:
    return _parse_stack_head(stack)[0]


def env_from_project_id(project_id: str) -> str:
    if not project_id:
        return ""
    pid = project_id.lower()
    return "staging" if pid.endswith("-staging") or pid.startswith("sandbox") else "production"


def resolve_env(explicit: str = "", project_id: str = "", runtime_hint: str = "") -> str:
    match explicit.strip().lower():
        case "production" | "prod":
            return "production"
        case "staging" | "stage":
            return "staging"
        case "development" | "dev" | "local":
            return "development"
    if env := env_from_project_id(project_id):
        return env
    match runtime_hint.strip().lower():
        case "production" | "prod":
            return "production"
        case "staging":
            return "staging"
    return "development"


def build_record(
    *,
    level: str,
    message: object,
    service: str,
    env: str,
    timestamp: str = "",
    observed_timestamp: str = "",
    version: str = "",
    context: str = "",
    stack: str = "",
    exception_type: str = "",
    exception_message: str = "",
    attributes: dict | None = None,
    resource: dict | None = None,
    trace: dict | None = None,
) -> dict:
    severity = normalize_severity(level)
    body = (
        ""
        if message is None
        else message
        if isinstance(message, str)
        else str(message)
        if isinstance(message, BaseException)
        else json.dumps(message, separators=(",", ":"), default=str)
    )

    res: dict = {"service.name": service}
    if version:
        res["service.version"] = version
    res["deployment.environment.name"] = env
    res["deployment.environment"] = env
    res.update(resource or {})

    attrs: dict = {}
    if context:
        attrs["code.namespace"] = context
    etype = exception_type or parse_exception_type(stack)
    if stack:
        attrs["exception.stacktrace"] = stack
    emessage = exception_message
    if not emessage:
        if stack:
            emessage = _parse_stack_head(stack)[1]
        elif isinstance(message, BaseException) or etype:
            emessage = body
    if emessage:
        attrs["exception.message"] = emessage
    if etype:
        attrs["exception.type"] = etype
    attrs.update(attributes or {})

    rec: dict = {"Timestamp": timestamp or _iso(datetime.now(UTC).timestamp())}
    if observed_timestamp:
        rec["ObservedTimestamp"] = observed_timestamp
    rec["SeverityText"] = severity
    rec["SeverityNumber"] = _SEVERITY_NUMBER[severity]
    rec["Body"] = body
    if trace:
        rec["TraceId"] = trace.get("traceIdHex", "")
        rec["SpanId"] = trace.get("spanIdHex", "")
        rec["TraceFlags"] = trace.get("traceFlags", "")
    rec["Resource"] = res
    rec["Attributes"] = attrs
    if trace:
        rec["dd.trace_id"] = trace.get("ddTraceId", "")
        rec["dd.span_id"] = trace.get("ddSpanId", "")
    rec["dd.service"] = service
    rec["dd.env"] = env
    if version:
        rec["dd.version"] = version
    return rec


def _iso(epoch: float) -> str:
    stamp = datetime.fromtimestamp(epoch, UTC)
    return stamp.strftime("%Y-%m-%dT%H:%M:%S.") + f"{stamp.microsecond // 1000:03d}Z"


def active_trace() -> dict | None:
    """The active ddtrace span as contract trace context, or None without one (or without ddtrace)."""
    try:
        from ddtrace import tracer

        span = tracer.current_span()
    except Exception:  # noqa: BLE001  logging must never fail on tracing
        return None
    if span is None:
        return None
    sampled = (span.context.sampling_priority or 0) > 0
    return {
        "traceIdHex": f"{span.trace_id:032x}",
        "spanIdHex": f"{span.span_id:016x}",
        "traceFlags": "01" if sampled else "00",
        "ddTraceId": str(span.trace_id & 0xFFFFFFFFFFFFFFFF),
        "ddSpanId": str(span.span_id),
    }


def _level_name(levelno: int) -> str:
    if levelno >= logging.CRITICAL:
        return "FATAL"
    if levelno >= logging.ERROR:
        return "ERROR"
    if levelno >= logging.WARNING:
        return "WARN"
    if levelno >= logging.INFO:
        return "INFO"
    if levelno >= logging.DEBUG:
        return "DEBUG"
    return "TRACE"


def _attr_key(key: str) -> str:
    # Datadog reserves error.* for an object; a bare value at `error` costs the record its error mapping.
    return "errorDetail" if key == "error" else key


class JSONFormatter(logging.Formatter):
    def __init__(self, service: str = "") -> None:
        super().__init__()
        self._service = service

    def format(self, record: logging.LogRecord) -> str:
        service = os.environ.get("DD_SERVICE", "").strip() or self._service or record.name
        env = resolve_env(
            os.environ.get("DD_ENV") or os.environ.get("APP_ENV", ""),
            os.environ.get("GOOGLE_CLOUD_PROJECT") or os.environ.get("GCP_PROJECT") or os.environ.get("GCLOUD_PROJECT", ""),
        )
        stack = exc_type = exc_message = ""
        if record.exc_info and record.exc_info[0] is not None:
            etype, evalue, _ = record.exc_info
            exc_type = etype.__qualname__ if etype.__module__ == "builtins" else f"{etype.__module__}.{etype.__qualname__}"
            exc_message = str(evalue)
            stack = self.formatException(record.exc_info)
        elif record.stack_info:
            stack = record.stack_info
        extras = {_attr_key(k): v for k, v in record.__dict__.items() if k not in _RESERVED and not k.startswith(("dd.", "dd_", "_"))}
        rec = build_record(
            level=_level_name(record.levelno),
            message=record.getMessage(),
            service=service,
            env=env,
            timestamp=_iso(record.created),
            version=os.environ.get("DD_VERSION", "").strip(),
            context=record.name,
            stack=stack,
            exception_type=exc_type,
            exception_message=exc_message,
            attributes=extras,
            trace=active_trace(),
        )
        line = {"severity": cloud_logging_severity_of(rec["SeverityText"])}
        line.update(rec)
        return json.dumps(line, default=str)


def configure(level: str, service: str = "") -> None:
    handler = logging.StreamHandler(sys.stdout)
    handler.setFormatter(JSONFormatter(service))
    logging.basicConfig(level=level, handlers=[handler], force=True)


_UNTRACED_PATHS = ("/health", "/ready", "/version")


def _flush_traces() -> None:
    try:
        from ddtrace.trace import tracer
    except ImportError:
        return
    tracer.flush()


class FlushBeforeResponseEnd:
    """ASGI wrapper for a service on request-based CPU: sends the finished spans before the last byte of the response.

    CPU is throttled once the response ends, and the tracer closes the request's own span only after the last message is
    sent. Wrapped around the whole FastAPI app (what uvicorn serves, outside the tracer's request hook), it holds that
    message until the app has returned, so the server span is closed, flushes, then sends the message: the span ships with
    the spans under it instead of waiting for the next request.
    """

    def __init__(self, app, flush=None):
        self.app = app
        self.flush = flush or _flush_traces

    async def __call__(self, scope, receive, send):
        if scope["type"] != "http" or scope.get("path") in _UNTRACED_PATHS:
            await self.app(scope, receive, send)
            return
        last = None

        async def holding(message):
            nonlocal last
            if message["type"] == "http.response.body" and not message.get("more_body", False):
                last = message
                return
            await send(message)

        try:
            await self.app(scope, receive, holding)
        finally:
            try:
                await asyncio.to_thread(self.flush)
            except Exception:  # a failed flush never changes the response
                logging.getLogger(__name__).warning("trace flush failed", exc_info=True)
            if last is not None:
                await send(last)
