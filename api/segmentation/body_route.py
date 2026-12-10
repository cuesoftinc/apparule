"""POST /internal/body-mesh: a body .glb fitted to one measurement set, for api/common (same caller checks as /internal/settle).

Body {"height_cm": 170, "measurements": {"bust": 92, "waist": 74, "hip": 100}, "sex": "women" | "men" | "neutral", "hair": "bob", "hair_colour": "black", "skin_tone": "medium"};
the sex defaults to neutral and each look field to the sex's default. Answers model/gltf-binary with the build's key in X-Mesh-Key.
"""

import asyncio
import logging
from collections.abc import Sequence

from fastapi import APIRouter, Request
from fastapi.responses import Response

from anny_fit.mesh import BodyMesher, NotEnoughMeasures, clean, parse_look, parse_sex
from settle import _error, authorize, verify_google_token

log = logging.getLogger(__name__)

HEIGHT_CM = (100.0, 230.0)


def router(mesher: BodyMesher, audience: str, invokers: Sequence[str], verify=verify_google_token) -> APIRouter:
    r = APIRouter()

    @r.post("/internal/body-mesh")
    async def body_mesh(request: Request):
        denied = await authorize(request, audience, invokers, verify)
        if denied is not None:
            return denied
        try:
            doc = await request.json()
            height = float(doc["height_cm"])
            measures = doc["measurements"]
            if not isinstance(measures, dict) or not HEIGHT_CM[0] <= height <= HEIGHT_CM[1]:
                raise ValueError
            girths = clean(measures)
            sex = parse_sex(doc.get("sex"))
            look = parse_look(doc, sex)
        except NotEnoughMeasures:
            return _error(422, "not_enough_measures", "a body needs the waist and one other girth")
        except (ValueError, KeyError, TypeError):
            return _error(422, "validation_failed", "height_cm and measurements are needed")
        try:
            key, data = await asyncio.to_thread(mesher.glb, sex, height, girths, look)
        except (ImportError, FileNotFoundError):
            log.exception("body mesh needs the Anny build and the body3d assets")
            return _error(503, "unavailable", "The body model is not available here")
        except Exception:
            log.exception("body mesh failed")
            return _error(500, "internal", "Something went wrong")
        return Response(content=data, media_type="model/gltf-binary", headers={"X-Mesh-Key": key})

    return r
