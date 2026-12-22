"""/health (the process is up), /version (the release) and /ready (the consumer is running), on a thread: the work arrives over Kafka.

With a `fit` callable it also serves POST /v1/fit, and with a `settle` callable POST /internal/settle, which wakes a worker that sleeps,
and with a `credits` callable POST /internal/credits, the daily balance look; each needs a verified caller.
With a `doorbell` callable (BUS_DRIVER=pubsub) it serves POST /internal/pubsub/doorbell, the push subscription that wakes the worker: `doorbell_check` takes the
Authorization header and answers "ok", "unauthenticated" (401) or "forbidden" (403); the answer is 204 at once, after `doorbell` has made sure the pull loop runs."""

from __future__ import annotations

import json
import os
import threading
from collections.abc import Callable
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

MAX_BODY = 1 << 16
SOCKET_TIMEOUT = 10.0


def release() -> dict:
    """The deployed release, from the variables CI stamps on the service."""
    return {
        "service": os.environ.get("DD_SERVICE", "").strip() or "apparule-api-tryon",
        "version": os.environ.get("DD_VERSION", "").strip(),
        "commit": os.environ.get("DD_GIT_COMMIT_SHA", "").strip(),
        "env": os.environ.get("DD_ENV") or os.environ.get("APP_ENV", ""),
    }


_UNTRACED = ("/health", "/ready", "/version")


def _tracer():
    try:
        from ddtrace.trace import tracer
    except ImportError:
        return None
    return tracer


def _continue_trace(tracer, headers: dict) -> None:
    """Makes the caller's trace (its Datadog or W3C headers) the one the request's span joins; no headers start a new trace."""
    try:
        from ddtrace.propagation.http import HTTPPropagator

        context = HTTPPropagator.extract(headers)
        if context.trace_id:
            tracer.context_provider.activate(context)
    except Exception:  # noqa: BLE001
        pass


def make_handler(
    ready: Callable[[], bool],
    fit: Callable[[dict], tuple[int, dict]] | None = None,
    authorize: Callable[[str], bool] | None = None,
    settle: Callable[[], dict] | None = None,
    credits: Callable[[], dict] | None = None,
    doorbell: Callable[[], None] | None = None,
    doorbell_check: Callable[[str], str] | None = None,
):
    """`authorize` takes the Authorization header and says whether the caller may use /v1/fit; with `fit` and no `authorize` nobody may."""

    class Health(BaseHTTPRequestHandler):
        timeout = SOCKET_TIMEOUT  # a client that stops sending frees its thread

        span = None

        def _traced(self, serve) -> None:
            """One server span per request, continuing the caller's trace; it closes and ships before the response is written (request-based CPU)."""
            tracer = _tracer()
            if tracer is None or self.path in _UNTRACED:
                return serve()
            try:
                _continue_trace(tracer, dict(self.headers))
                self.span = tracer.trace("http.request", service=release()["service"], resource=f"{self.command} {self.path.split('?')[0]}", span_type="web")
                self.span.set_tag("span.kind", "server")
                self.span.set_tag("component", "http.server")
                self.span.set_tag("http.method", self.command)
            except Exception:  # noqa: BLE001  tracing never changes the answer
                self.span = None
            try:
                serve()
            finally:
                self._end_span(500)

        def _end_span(self, code: int) -> None:
            span, self.span = self.span, None
            if span is None:
                return
            try:
                span.set_tag("http.status_code", str(code))
                if code >= 500:
                    span.error = 1
                span.finish()
                _tracer().flush()
            except Exception:  # noqa: BLE001
                pass

        def do_GET(self):  # noqa: N802
            self._traced(self._get)

        def do_POST(self):  # noqa: N802
            self._traced(self._post)

        def _get(self):
            if self.path == "/health":
                self._send(200, {"status": "healthy"})
            elif self.path == "/version":
                self._send(200, release())
            elif self.path == "/ready":
                ok = ready()
                self._send(200 if ok else 503, {"status": "ready" if ok else "not_ready"})
            else:
                self._send(404, {})

        def _post(self):
            if self.path == "/internal/pubsub/doorbell" and doorbell is not None:
                verdict = doorbell_check(self.headers.get("authorization", "")) if doorbell_check is not None else "unauthenticated"
                if verdict == "unauthenticated":
                    return self._send(401, {"status": "failed", "reason": "unauthorized"})
                if verdict != "ok":
                    return self._send(403, {"status": "failed", "reason": "forbidden"})
                try:
                    doorbell()
                except Exception:  # noqa: BLE001  Pub/Sub rings again
                    return self._send(503, {"status": "failed", "reason": "unavailable"})
                return self._send_empty(204)
            if self.path == "/internal/settle" and settle is not None:
                if authorize is None or not authorize(self.headers.get("authorization", "")):
                    return self._send(401, {"status": "failed", "reason": "unauthorized"})
                return self._send(200, settle())
            if self.path == "/internal/credits" and credits is not None:
                if authorize is None or not authorize(self.headers.get("authorization", "")):
                    return self._send(401, {"status": "failed", "reason": "unauthorized"})
                return self._send(200, credits())
            if self.path != "/v1/fit" or fit is None:
                return self._send(404, {})
            if authorize is None or not authorize(self.headers.get("authorization", "")):
                return self._send(401, {"status": "failed", "reason": "unauthorized"})
            raw = self.headers.get("content-length", "")
            if not (raw.isascii() and raw.isdigit()) or int(raw) > MAX_BODY:
                return self._send(400, {"status": "failed", "reason": "bad length"})
            try:
                req = json.loads(self.rfile.read(int(raw)))
                if not isinstance(req, dict):
                    raise ValueError
            except (ValueError, OSError):
                return self._send(400, {"status": "failed", "reason": "bad json"})
            try:
                code, body = fit(req)
            except Exception:  # noqa: BLE001  the caller treats any non-answer as unavailable and asks again
                return self._send(503, {"status": "failed", "reason": "unavailable"})
            self._send(code, body)

        def _send(self, code: int, body: dict) -> None:
            self._end_span(code)
            payload = json.dumps(body).encode()
            self.send_response(code)
            self.send_header("content-type", "application/json")
            self.send_header("content-length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)

        def _send_empty(self, code: int) -> None:
            self._end_span(code)
            self.send_response(code)
            self.send_header("content-length", "0")
            self.end_headers()

        def log_message(self, *args):
            pass

    return Health


def serve(
    port: int,
    ready: Callable[[], bool],
    fit: Callable[[dict], tuple[int, dict]] | None = None,
    authorize: Callable[[str], bool] | None = None,
    settle: Callable[[], dict] | None = None,
    credits: Callable[[], dict] | None = None,
    doorbell: Callable[[], None] | None = None,
    doorbell_check: Callable[[str], str] | None = None,
) -> ThreadingHTTPServer:
    """Starts the server on a daemon thread; `port` 0 picks a free one (read it from `server_address`)."""
    server = ThreadingHTTPServer(("0.0.0.0", port), make_handler(ready, fit, authorize, settle, credits, doorbell, doorbell_check))  # noqa: S104
    threading.Thread(target=server.serve_forever, name="health", daemon=True).start()
    return server
