"""Gemini on Vertex AI first, Claude as the fallback: the decision the Cueprise Gemini proxy makes for a text call.

`GeminiThenClaude` is the shared helper every Python model call in this repo goes through. It takes the prompt and pictures as (media type, bytes)
and answers the text of the reply.

- Gemini has 40% of the caller's wait and Claude the rest less a second.
- Claude answers when Gemini gives no answer in its share, answers 429 or 5xx, has no usable credentials, refuses (blocked prompt, safety or any
  finish other than STOP or MAX_TOKENS), returns no text, or when `accept` raises RejectedAnswer for its text. Claude's text is returned as it is.
- After a miss (no answer, 429, 5xx, credentials, permission or model not found) calls go straight to Claude for 30 s, doubling per miss in a row up
  to 5 minutes, and Gemini is tried again after that. When Claude fails while Gemini was skipped, Gemini is tried once.
"""

from __future__ import annotations

import base64
import logging
import time
from collections.abc import Callable
from dataclasses import dataclass

log = logging.getLogger("worker.llm")

Pictures = list[tuple[str, bytes]]
# (url, headers, json body, timeout seconds) -> (status, json body); raises TimeoutError or OSError when no answer came.
Post = Callable[[str, dict, dict, float], tuple[int, dict]]
# (prompt, pictures, timeout seconds) -> text; raises on any failure.
Call = Callable[[str, Pictures, float], str]

DEFAULT_MODEL = "gemini-3.1-flash-lite"
DEFAULT_LOCATION = "global"
VERTEX_SHARE = 0.4
FALLBACK_MIN_WAIT = 15.0
ANSWER_MARGIN = 1.0
MIN_WAIT = 1.0
COOL_DOWN = 30.0
MAX_COOL_DOWN = 300.0
WHOLE_ANSWER = ("STOP", "MAX_TOKENS")
# Statuses that say Vertex AI is unreachable for everyone for a while; the others (400, safety) are about this one request.
MISS_STATUSES = (401, 403, 404, 408, 429)


class GeminiMiss(RuntimeError):
    """Gemini did not answer this call; `kind` says why and `counts` whether Vertex AI as a whole looks unavailable."""

    def __init__(self, kind: str, counts: bool):
        super().__init__(kind)
        self.kind = kind
        self.counts = counts


class RejectedAnswer(ValueError):
    """What `accept` raises when a model's text is not usable for this call."""


class VertexHealth:
    """After a miss text calls go to the fallback for 30 s, doubling per miss in a row up to 5 minutes."""

    def __init__(self, clock: Callable[[], float] = time.monotonic):
        self._clock = clock
        self.misses = 0
        self.open_until = 0.0

    def cooling_down(self) -> bool:
        return self._clock() < self.open_until

    def missed(self) -> None:
        if self.cooling_down():
            return
        self.misses += 1
        self.open_until = self._clock() + min(COOL_DOWN * 2 ** (self.misses - 1), MAX_COOL_DOWN)

    def answered(self) -> None:
        self.misses = 0
        self.open_until = 0.0


def endpoint(project: str, location: str, model: str) -> str:
    host = "aiplatform.googleapis.com" if location == "global" else f"{location}-aiplatform.googleapis.com"
    return f"https://{host}/v1/projects/{project}/locations/{location}/publishers/google/models/{model}:generateContent"


def google_credentials() -> tuple[str, Callable[[], str]]:
    """(project, token function) from the runtime's own credentials: the service account on Cloud Run, `gcloud auth application-default login` locally."""
    import google.auth
    from google.auth.transport.requests import Request

    creds, project = google.auth.default(scopes=["https://www.googleapis.com/auth/cloud-platform"])

    def token() -> str:
        if not creds.valid:
            creds.refresh(Request())
        return creds.token

    return project or "", token


def requests_post(url: str, headers: dict, body: dict, timeout: float) -> tuple[int, dict]:
    import requests

    try:
        resp = requests.post(url, headers=headers, json=body, timeout=timeout)
    except requests.Timeout as exc:
        raise TimeoutError(str(exc)) from None
    except requests.RequestException as exc:
        raise OSError(type(exc).__name__) from None
    try:
        data = resp.json()
    except ValueError:
        data = {}
    return resp.status_code, data if isinstance(data, dict) else {}


SEED = 20261216  # the temperature stays at Gemini 3's default (lowering it can loop); the seed fixes the draw


@dataclass
class GeminiVertex:
    """One Gemini text-and-pictures call on Vertex AI with the runtime's service account."""

    model: str = DEFAULT_MODEL
    location: str = DEFAULT_LOCATION
    project: str = ""  # empty: the project of the runtime's credentials
    max_tokens: int = 4096
    thinking_level: str = "minimal"
    post: Post = requests_post
    credentials: Callable[[], tuple[str, Callable[[], str]]] = google_credentials

    def __call__(self, prompt: str, pictures: Pictures, timeout: float) -> str:
        try:
            adc_project, token = self.credentials()
            project, bearer = self.project or adc_project, token()
        except Exception as exc:  # noqa: BLE001 - any credential failure leaves the call to the fallback
            raise GeminiMiss("credentials_unavailable:" + type(exc).__name__, True) from None
        if not project:
            raise GeminiMiss("no_project", True)
        parts = [{"inlineData": {"mimeType": mt, "data": base64.b64encode(data).decode()}} for mt, data in pictures]
        body = {
            "contents": [{"role": "user", "parts": [*parts, {"text": prompt}]}],
            "generationConfig": {
                "maxOutputTokens": self.max_tokens,
                "seed": SEED,
                "thinkingConfig": {"thinkingLevel": self.thinking_level},
            },  # a fixed seed: the same picture reads the same way
        }
        headers = {"Authorization": f"Bearer {bearer}", "Content-Type": "application/json"}
        try:
            status, data = self.post(endpoint(project, self.location, self.model), headers, body, timeout)
        except (TimeoutError, OSError) as exc:
            raise GeminiMiss("no_answer:" + type(exc).__name__, True) from None
        if status != 200:
            raise GeminiMiss(f"status_{status}", status >= 500 or status in MISS_STATUSES)
        return self._text(data)

    @staticmethod
    def _text(data: dict) -> str:
        if (data.get("promptFeedback") or {}).get("blockReason"):
            raise GeminiMiss("prompt_blocked", False)
        candidate = (data.get("candidates") or [{}])[0]
        reason = candidate.get("finishReason")
        if reason not in WHOLE_ANSWER:
            raise GeminiMiss(f"finish_{reason or 'missing'}", False)
        parts = (candidate.get("content") or {}).get("parts") or []
        text = "".join(p["text"] for p in parts if isinstance(p.get("text"), str) and not p.get("thought"))
        if not text.strip():
            raise GeminiMiss("empty_answer", False)
        return text


class GeminiThenClaude:
    """The Cueprise order for one call: Gemini on Vertex AI, then Claude. `claude` is None when no Claude credentials are set, which leaves Gemini alone."""

    def __init__(
        self,
        gemini: Call | None,
        claude: Call | None,
        wait: float = 120.0,
        health: VertexHealth | None = None,
        clock: Callable[[], float] = time.monotonic,
    ):
        self._gemini, self._claude, self._wait = gemini, claude, wait
        self._health = health or VertexHealth(clock)
        self._clock = clock

    def __call__(self, prompt: str, pictures: Pictures, accept: Callable[[str], object] | None = None) -> str:
        started = self._clock()
        use_claude = self._claude is not None
        wait = self._wait
        skipped = self._gemini is None or (use_claude and self._health.cooling_down())
        if not skipped:
            share = wait * VERTEX_SHARE if use_claude and wait >= FALLBACK_MIN_WAIT else wait
            try:
                text = self._gemini(prompt, pictures, share)  # type: ignore[misc]
                if accept is not None and use_claude:
                    accept(text)
                self._health.answered()
                return text
            except GeminiMiss as miss:
                if miss.counts:
                    self._health.missed()
                log.warning("gemini missed, falling back to claude", extra={"kind": miss.kind})
            except RejectedAnswer as exc:
                log.warning("gemini answer rejected, falling back to claude", extra={"reason": str(exc)[:120]})
            if not use_claude:
                raise GeminiMiss("gemini_failed_and_no_claude", False)
        if self._claude is None:
            raise GeminiMiss("gemini_not_configured", False)
        remaining = max(MIN_WAIT, wait - (self._clock() - started) - ANSWER_MARGIN)
        try:
            return self._claude(prompt, pictures, remaining)
        except Exception:
            if not skipped or self._gemini is None:
                raise
            log.warning("claude failed while gemini was cooling down, trying gemini")
            return self._gemini(prompt, pictures, max(MIN_WAIT, wait - (self._clock() - started)))
