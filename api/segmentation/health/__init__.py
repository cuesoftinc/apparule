"""/health (process up), /version (the release) and /ready (every consumer for this pool running)."""

import os

from fastapi import APIRouter, Request
from fastapi.responses import JSONResponse

router = APIRouter()


@router.get("/health")
def health() -> dict:
    return {"status": "healthy"}


@router.get("/version")
def version() -> dict:
    return {
        "service": os.environ.get("DD_SERVICE", "").strip() or "apparule-api-segmentation",
        "version": os.environ.get("DD_VERSION", "").strip(),
        "commit": os.environ.get("DD_GIT_COMMIT_SHA", "").strip(),
        "env": os.environ.get("DD_ENV") or os.environ.get("APP_ENV", ""),
    }


@router.get("/ready")
def ready(request: Request) -> JSONResponse:
    consumers = getattr(request.app.state, "consumers", [])
    if consumers and all(c.running for c in consumers):
        return JSONResponse({"status": "ready"})
    return JSONResponse({"status": "not_ready"}, status_code=503)
