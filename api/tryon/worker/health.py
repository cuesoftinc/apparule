"""/health (the process is up) and /ready (the consumer is running), on a thread: the work arrives over Kafka, nothing else is served."""

from __future__ import annotations

import json
import threading
from collections.abc import Callable
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


def make_handler(ready: Callable[[], bool]):
    class Health(BaseHTTPRequestHandler):
        def do_GET(self):  # noqa: N802
            if self.path == "/health":
                self._send(200, {"status": "healthy"})
            elif self.path == "/ready":
                ok = ready()
                self._send(200 if ok else 503, {"status": "ready" if ok else "not_ready"})
            else:
                self._send(404, {})

        def _send(self, code: int, body: dict) -> None:
            payload = json.dumps(body).encode()
            self.send_response(code)
            self.send_header("content-type", "application/json")
            self.send_header("content-length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)

        def log_message(self, *args):
            pass

    return Health


def serve(port: int, ready: Callable[[], bool]) -> ThreadingHTTPServer:
    """Starts the server on a daemon thread; `port` 0 picks a free one (read it from `server_address`)."""
    server = ThreadingHTTPServer(("0.0.0.0", port), make_handler(ready))  # noqa: S104
    threading.Thread(target=server.serve_forever, name="health", daemon=True).start()
    return server
