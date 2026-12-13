"""/health (process up), /version (the release) and /ready (the classifier is loaded and warm)."""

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
        "service": os.environ.get("DD_SERVICE", "").strip() or "apparule-api-moderation",
        "version": os.environ.get("DD_VERSION", "").strip(),
        "commit": os.environ.get("DD_GIT_COMMIT_SHA", "").strip(),
        "env": os.environ.get("DD_ENV") or os.environ.get("APP_ENV", ""),
    }


@router.get("/ready")
def ready(request: Request) -> JSONResponse:
    if getattr(request.app.state, "ready", False):
        return JSONResponse({"status": "ready"})
    return JSONResponse({"status": "not_ready"}, status_code=503)
