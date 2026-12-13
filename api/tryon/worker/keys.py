"""Storage keys that arrive in messages are untrusted: they are read only when they sit under a prefix we own and name no way out of it."""

from __future__ import annotations


def is_clean_key(key: object) -> bool:
    """A relative key of non-empty segments with no `.` or `..`, no backslash and no control characters."""
    if not isinstance(key, str) or not key or key.startswith("/") or "\\" in key or any(ord(c) < 32 or ord(c) == 127 for c in key):
        return False
    return all(segment not in ("", ".", "..") for segment in key.split("/"))


def is_under(key: object, directory: str) -> bool:
    """Whether `key` is a clean key inside `directory` (itself a clean key, e.g. apparule/stg/compute)."""
    return is_clean_key(key) and is_clean_key(directory) and str(key).startswith(directory + "/")
