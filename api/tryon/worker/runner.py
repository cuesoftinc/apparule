"""Runs the outside commands of the pipeline: bounded, cancellable, and never with a shell."""

from __future__ import annotations

import logging
import subprocess
import threading

log = logging.getLogger("tryon.worker")

TIMEOUT_EXIT = 124  # GNU timeout's exit code when it stopped the command
SSH_LOST = 255  # ssh could not connect or lost the connection
RSYNC_LOST = (10, 12, 30, 35)  # rsync's socket, stream and timeout errors
BACKSTOP_SECONDS = 30.0  # past the command's own `timeout`, the runner kills it itself


class StageError(RuntimeError):
    """A pipeline stage failed. The message is plain words that may be shown to a person; `detail` is for the log only."""

    def __init__(self, message: str, detail: str = ""):
        super().__init__(message)
        self.detail = detail


class Runner:
    def __init__(self) -> None:
        self._cancelled = threading.Event()

    def reset(self) -> None:
        self._cancelled.clear()

    def cancel(self) -> None:
        self._cancelled.set()

    def run(self, argv: list[str], what: str, limit: float, env: dict[str, str] | None = None) -> str:
        """Runs argv and answers its output. `argv` starts with the `timeout` command, so `limit` is also what that command was given."""
        if self._cancelled.is_set():
            raise StageError(f"{what} was cancelled")
        proc = subprocess.Popen(argv, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=env, stdin=subprocess.DEVNULL)
        waited = 0.0
        while True:
            try:
                out, _ = proc.communicate(timeout=0.5)
                break
            except subprocess.TimeoutExpired:
                waited += 0.5
                if self._cancelled.is_set() or waited > limit + BACKSTOP_SECONDS:
                    proc.kill()
                    proc.communicate()
                    raise StageError(f"{what} was cancelled" if self._cancelled.is_set() else f"{what} timed out") from None
        if proc.returncode in (0, None):
            return out
        log.warning("stage failed", extra={"stage": what, "exit": proc.returncode, "tail": out[-400:]})
        if proc.returncode == TIMEOUT_EXIT:
            raise StageError(f"{what} timed out", out[-400:])
        if proc.returncode == SSH_LOST and "ssh" in argv[2:3] or proc.returncode in RSYNC_LOST and "rsync" in argv[2:3]:
            raise StageError(f"{what} lost its connection (exit {proc.returncode})", out[-400:])
        raise StageError(f"{what} failed (exit {proc.returncode})", out[-400:])
