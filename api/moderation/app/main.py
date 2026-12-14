"""api/moderation: the upload gate's classifier service (docs/flows/upload-gate.md).

One route, POST /v1/moderate, called by api/uploads before it stores anything.
It answers at once with a typed verdict: allowed, refused_not_fashion,
refused_unsure or refused_unsafe. It keeps no state: no database, no Redis, no
storage, and it never writes the bytes anywhere.
"""

import asyncio
import logging
import time
from contextlib import asynccontextmanager
from typing import Annotated

from fastapi import Depends, FastAPI, File, Form, HTTPException, Request, UploadFile
from fastapi.concurrency import run_in_threadpool
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from pydantic import BaseModel, Field

import classifier as classifier_mod
from app.auth import internal_caller
from app.config import get_settings, policy_of
from app.limits import BodyLimit
from contract import Contract
from gate import ad_policy
from gate.service import Gate, GateError
from health import router as health_router
from telemetry import FlushBeforeResponseEnd
from telemetry import configure as configure_logging

log = logging.getLogger("moderation")


def error(status: int, code: str, message: str, details: dict | None = None) -> JSONResponse:
    headers = {"Retry-After": str((details or {}).get("retry_after"))} if (details or {}).get("retry_after") else None
    return JSONResponse({"error": {"code": code, "message": message, "details": details or {}}}, status_code=status, headers=headers)


@asynccontextmanager
async def lifespan(app: FastAPI):
    settings = get_settings()
    configure_logging(settings.log_level, "apparule-api-moderation")
    started = time.monotonic()
    policy = policy_of(settings)
    model = classifier_mod.load(settings)
    await run_in_threadpool(model.warm_up)
    app.state.gate = Gate(model, policy, settings, Contract(settings.contract_dir))
    app.state.slots = asyncio.Semaphore(settings.classify_concurrency)
    app.state.ready = True
    log.info(
        "starting",
        extra={"model_version": model.version, "policy_version": policy.version, "load_ms": round((time.monotonic() - started) * 1000)},
    )
    yield


app = FastAPI(title="apparule-api-moderation", lifespan=lifespan, docs_url=None, redoc_url=None, openapi_url=None)
app.add_middleware(BodyLimit)
app.include_router(health_router)


@app.exception_handler(HTTPException)
async def http_error(_: Request, exc: HTTPException) -> JSONResponse:
    body = exc.detail if isinstance(exc.detail, dict) and "error" in exc.detail else {"error": {"code": "bad_request", "message": str(exc.detail), "details": {}}}
    return JSONResponse(body, status_code=exc.status_code)


@app.exception_handler(RequestValidationError)
async def bad_request(_: Request, exc: RequestValidationError) -> JSONResponse:
    return error(422, "validation_failed", "Send multipart fields kind and items (one or more files)", {"fields": sorted({str(e["loc"][-1]) for e in exc.errors()})})


@app.post("/v1/moderate", dependencies=[Depends(internal_caller)])
async def moderate(request: Request, kind: Annotated[str, Form()], items: Annotated[list[UploadFile], File()]):
    settings = get_settings()
    started = time.monotonic()
    try:
        files = [await item.read() for item in items]
        try:
            await asyncio.wait_for(request.app.state.slots.acquire(), settings.classify_queue_seconds)
        except TimeoutError:
            return error(503, "busy", "The photo check is busy; try again shortly", {"retry_after": 5})
        try:
            verdict = await run_in_threadpool(request.app.state.gate.moderate, kind, files)
        finally:
            request.app.state.slots.release()
    except GateError as exc:
        return error(exc.status, exc.code, exc.message, exc.details)
    log.info("moderate answered", extra={"step": "moderate", "ms": round((time.monotonic() - started) * 1000)})
    return verdict


class AdPolicyRequest(BaseModel):
    campaign_id: str = Field(min_length=1, max_length=64)
    creative_id: str = Field(min_length=1, max_length=64)
    kind: str = Field(pattern="^(promoted_post|story_ad)$")
    headline: str = Field(default="", max_length=200)
    caption: str = Field(default="", max_length=2000)


@app.post("/v1/ad-policy", dependencies=[Depends(internal_caller)])
async def ad_policy_check(body: AdPolicyRequest):
    """The text policy of an ad (docs/flows/ads.md section 4): allowed, refused with one reason, or unsure."""
    return ad_policy.check(body.campaign_id, body.creative_id, body.kind, body.headline, body.caption).body()


# What uvicorn serves: the app inside the wrapper that ships the request's spans before its last byte (request-based CPU).
asgi = FlushBeforeResponseEnd(app)
