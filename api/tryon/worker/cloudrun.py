"""Starts and watches Cloud Run job executions over the Admin API (v2), with the runtime account's own credentials.

The run request carries only environment overrides; every request body travels through the bucket (see worker/remote.py), so no payload is limited by the API.
"""

from __future__ import annotations

import json
import logging
import threading
import time
from dataclasses import dataclass
from typing import Protocol

from .runner import StageError

API = "https://run.googleapis.com/v2"
SCOPE = "https://www.googleapis.com/auth/cloud-platform"
POLL_SECONDS = 5.0
log = logging.getLogger("worker.cloudrun")
LIST_PAGE = 100  # executions read per page when looking for a running one; the newest come first
MAX_LIST_PAGES = 4
LIST_TRIES = 3  # tries at one page of the list before a server error stands


class Session(Protocol):
    def request(self, method: str, url: str, **kwargs): ...


class QuotaBusy(StageError):
    """The job could not run now because a quota (a GPU above all) is taken: the caller tries again later, it is no failure of the garment."""


def is_quota(status: int, text: str) -> bool:
    lowered = text.lower()
    return status == 429 or "resource_exhausted" in lowered or "quota" in lowered


def has_ended(body: dict) -> bool:
    """Whether an execution (v2 JSON) is over. A cancel before the container started leaves no completionTime, only a settled `Completed` condition and a cancelled count."""
    if body.get("completionTime") or body.get("deleteTime") or int(body.get("cancelledCount") or 0) > 0:
        return True
    return any(c.get("type") == "Completed" and c.get("state") in ("CONDITION_SUCCEEDED", "CONDITION_FAILED") for c in body.get("conditions") or [])


@dataclass(frozen=True)
class Execution:
    name: str  # projects/<p>/locations/<r>/jobs/<job>/executions/<id>
    adopted: bool = False  # found already running for the same request instead of started now (its owner may still cancel it)

    @property
    def short(self) -> str:
        return self.name.rsplit("/", 1)[-1]


def default_session() -> Session:
    import google.auth
    from google.auth.transport.requests import AuthorizedSession

    credentials, _ = google.auth.default(scopes=[SCOPE])
    return AuthorizedSession(credentials)


class RunJobs:
    def __init__(self, project: str, region: str, session: Session | None = None, poll: float = POLL_SECONDS, sleep=time.sleep):
        if not project or not region:
            raise StageError("The job project and region are not set")
        self._parent = f"projects/{project}/locations/{region}"
        self._session = session
        self._poll = poll
        self._sleep = sleep
        self._start_lock = threading.Lock()  # one start at a time: the look-up and the launch are one step
        self._launched: dict[tuple, Execution] = {}  # what this process started, for a list that lags behind

    @property
    def session(self) -> Session:
        if self._session is None:
            self._session = default_session()
        return self._session

    # -- request construction (pure)

    def run_url(self, job: str) -> str:
        return f"{API}/{self._parent}/jobs/{job}:run"

    @staticmethod
    def run_body(env: dict[str, str], timeout: float) -> dict:
        return {
            "overrides": {
                "containerOverrides": [{"env": [{"name": k, "value": v} for k, v in sorted(env.items())]}],
                "taskCount": 1,
                "timeout": f"{int(timeout)}s",
            }
        }

    # -- calls

    def start(self, job: str, env: dict[str, str], timeout: float) -> Execution:
        """Starts the job for this environment once: a running execution with the same environment (redelivery, restart, second worker) is returned, not doubled."""
        key = (job, tuple(sorted(env.items())))
        with self._start_lock:
            known = self._launched.get(key)
            if known is not None and self.state(known) == "running":
                return Execution(known.name, adopted=True)
            self._launched.pop(key, None)
            running = self._find_running(job, env)
            if running is not None:
                self._launched[key] = running
                return running
            execution = self._launch(job, env, timeout)
            self._launched[key] = execution
            return execution

    def _find_running(self, job: str, env: dict[str, str]) -> Execution | None:
        """An execution of `job` that has not ended and carries every variable of `env`.

        The newest come first and a running one is always recent. A 5xx or 4xx on the first page fails; a 5xx on a later page is taken as nothing running in the older ones.
        """
        wanted = dict(env)
        token = ""
        for page in range(MAX_LIST_PAGES):
            url = f"{API}/{self._parent}/jobs/{job}/executions?pageSize={LIST_PAGE}" + (f"&pageToken={token}" if token else "")
            for attempt in range(LIST_TRIES):  # the admin API answers an odd 500 now and then; a garment is not failed for one
                resp = self.session.request("GET", url, timeout=30)
                if resp.status_code < 500 or attempt == LIST_TRIES - 1:
                    break
                log.warning("listing job executions answered %s; trying again", resp.status_code, extra={"job": job, "attempt": attempt + 1})
                self._sleep(2.0 * (attempt + 1))
            if resp.status_code >= 500 and page > 0:  # Staging 17 Dec: page 3 of 225 executions answered 500 every time, so every garment stalled on it
                log.warning(
                    "listing older job executions failed; none running in the pages read",
                    extra={"job": job, "page": page + 1, "status": resp.status_code, "detail": resp.text[-300:]},
                )
                return None
            if resp.status_code >= 300:
                log.warning("listing job executions failed", extra={"job": job, "status": resp.status_code, "detail": resp.text[-300:]})
                raise StageError(f"Listing the {job} job executions failed (HTTP {resp.status_code})", resp.text[-300:])
            body = resp.json()
            for item in body.get("executions") or []:
                if has_ended(item):
                    continue
                containers = ((item.get("template") or {}).get("containers")) or [{}]
                have = {e.get("name"): e.get("value") for e in containers[0].get("env") or []}
                if all(have.get(k) == v for k, v in wanted.items()):
                    return Execution(item["name"], adopted=True)
            token = body.get("nextPageToken") or ""
            if not token:
                break
        return None

    def _launch(self, job: str, env: dict[str, str], timeout: float) -> Execution:
        resp = self.session.request("POST", self.run_url(job), json=self.run_body(env, timeout), timeout=30)
        if resp.status_code >= 300:
            if is_quota(resp.status_code, resp.text):
                raise QuotaBusy(f"The {job} job is waiting for quota (HTTP {resp.status_code})", resp.text[-300:])
            raise StageError(f"Starting the {job} job failed (HTTP {resp.status_code})", resp.text[-300:])
        meta = resp.json().get("metadata") or {}
        name = meta.get("name", "")
        if "/executions/" not in name:
            raise StageError(f"The {job} job answered without an execution", resp.text[-300:])
        return Execution(name)

    def state(self, execution: Execution) -> str:
        """running, succeeded, failed or quota (it ended because a quota was taken)."""
        resp = self.session.request("GET", f"{API}/{execution.name}", timeout=30)
        if resp.status_code >= 300:
            raise StageError(f"Reading the job execution failed (HTTP {resp.status_code})", resp.text[-300:])
        body = resp.json()
        if not has_ended(body):
            return "running"
        if int(body.get("succeededCount") or 0) >= 1:
            return "succeeded"
        return "quota" if is_quota(0, json.dumps(body.get("conditions") or [])) else "failed"

    def cancel(self, execution: Execution) -> None:
        try:
            self.session.request("POST", f"{API}/{execution.name}:cancel", json={}, timeout=30)
        except Exception:  # noqa: BLE001  a stop that fails costs a few minutes of billing, never the answer
            pass

    def wait(self, execution: Execution, limit: float, cancelled: threading.Event | None = None, leaving: threading.Event | None = None) -> None:
        """Blocks until the execution ends; raises StageError when it failed, ran past `limit` seconds or `cancelled` was set.

        `leaving` (the worker is being retired) stops the wait and leaves the execution running: the request is redelivered and the next worker joins it."""
        deadline = time.monotonic() + limit
        while True:
            if leaving is not None and leaving.is_set():
                raise StageError("The worker left; the job keeps running")
            if cancelled is not None and cancelled.is_set():
                self.cancel(execution)
                raise StageError("The job was cancelled")
            try:
                state = self.state(execution)
            except StageError:
                state = "running"  # one bad read of the status is not the end of the job; the limit still applies
            if state == "succeeded":
                return
            if state == "quota":
                raise QuotaBusy("The job execution was refused for quota", execution.short)
            if state == "failed":
                raise StageError("The job execution failed", execution.short)
            if time.monotonic() >= deadline:
                self.cancel(execution)
                raise StageError("The job timed out")
            self._sleep(self._poll)
