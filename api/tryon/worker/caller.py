"""Who may call POST /v1/fit: a Google ID token (what Cloud Run gives a service account) whose audience is this service and whose email is one of the named callers."""

from __future__ import annotations

from collections.abc import Callable


def google_verify(token: str, audience: str) -> dict:
    from google.auth.transport.requests import Request
    from google.oauth2 import id_token

    return id_token.verify_oauth2_token(token, Request(), audience)


def oidc_authorizer(audience: str, callers: list[str], verify: Callable[[str, str], dict] = google_verify) -> Callable[[str], bool]:
    """Takes the Authorization header; fails closed on anything it cannot verify, and for an empty audience or caller list."""
    allowed = {c.strip().lower() for c in callers if c.strip()}

    def authorize(header: str) -> bool:
        scheme, _, token = header.partition(" ")
        if not audience or not allowed or scheme.lower() != "bearer" or not token.strip():
            return False
        try:
            claims = verify(token.strip(), audience)
        except Exception:  # noqa: BLE001  any token that does not verify is refused
            return False
        return bool(claims.get("email_verified")) and str(claims.get("email", "")).lower() in allowed

    return authorize


def oidc_checker(audience: str, callers: list[str], verify: Callable[[str, str], dict] = google_verify) -> Callable[[str], str]:
    """Like oidc_authorizer, but says why: "ok", "unauthenticated" (no bearer token, or one Google does not vouch for as issued for `audience`) or
    "forbidden" (a genuine token from an account that is not one of `callers`, or whose email is not verified). Fails closed for an empty audience or caller list."""
    allowed = {c.strip().lower() for c in callers if c.strip()}

    def check(header: str) -> str:
        scheme, _, token = header.partition(" ")
        if not audience or not allowed or scheme.lower() != "bearer" or not token.strip():
            return "unauthenticated"
        try:
            claims = verify(token.strip(), audience)
        except Exception:  # noqa: BLE001  any token that does not verify is refused
            return "unauthenticated"
        return "ok" if bool(claims.get("email_verified")) and str(claims.get("email", "")).lower() in allowed else "forbidden"

    return check
