"""The garment_result payloads and the plain words of a reason."""

from __future__ import annotations

import re

REASON_MAX = 200
UNKNOWN_REASON = "The garment could not be built."

# A processing failure worth one more try: the GPU host or the network, never the picture.
_TRANSIENT = re.compile(r"timed?[ -]?out|timeout|\bssh\b|\brsync\b|connection|connect to host|broken pipe|temporar|unreachable|refused|reset by peer", re.I)
_TYPE_PREFIX = re.compile(r"^[A-Za-z_][\w.]*(?:Error|Exception|Timeout|Failure)\s*:\s*")


def plain_reason(text: object, limit: int = REASON_MAX) -> str:
    """One line a person can read: no exception class name, no line breaks, at most `limit` characters."""
    line = " ".join(str(text or "").split())
    line = _TYPE_PREFIX.sub("", line).strip()
    if not line:
        return UNKNOWN_REASON
    return line if len(line) <= limit else line[: limit - 1].rstrip() + "…"


def looks_transient(reason: object) -> bool:
    return bool(_TRANSIENT.search(str(reason or "")))


def failed_result(job: dict, reason: object) -> dict:
    return {
        "job_id": job["job_id"],
        "post_id": job.get("post_id"),
        "sketch_id": job.get("sketch_id"),
        "status": "failed",
        "glb_key": None,
        "preview_key": None,
        "design_key": None,
        "wearer": None,
        "base_colour": None,
        "reason": plain_reason(reason),
    }


def ready_result(job: dict, glb_key: str, preview_key: str, design_key: str, wearer: str, base_colour: str) -> dict:
    return {
        "job_id": job["job_id"],
        "post_id": job.get("post_id"),
        "sketch_id": job.get("sketch_id"),
        "status": "ready",
        "glb_key": glb_key,
        "preview_key": preview_key,
        "design_key": design_key,
        "wearer": wearer,
        "base_colour": base_colour,
        "reason": None,
    }
