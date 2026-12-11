"""apparule.body.mesh_requested: fit one body .glb and answer with apparule.body.mesh_result (common stores the mesh and tells the app).

The .glb is written under compute/ in the shared bucket, where this service already writes its message payloads; common moves it
into the customer's folder. A request that can never succeed (too few girths, a look the build does not know, no Anny build here)
is answered failed at once; anything else raises, so the consumer retries it and then answers failed.
"""

import asyncio
import logging
import uuid

from anny_fit.mesh import BodyMesher, NotEnoughMeasures, clean, parse_look, parse_sex
from kafka import topics

log = logging.getLogger(__name__)


class BodyBuilds:
    def __init__(self, mesher: BodyMesher, producer, waker, store, prefix: str):
        self._mesher, self._producer, self._waker, self._store, self._prefix = mesher, producer, waker, store, prefix

    async def _answer(self, msg: dict, request_id: str | None, status: str, glb_key: str | None = None, reason: str | None = None) -> None:
        result = {"customer_id": msg["customer_id"], "key": msg["key"], "status": status, "glb_key": glb_key, "reason": reason}
        await self._producer.send(topics.BODY_MESH_RESULT, msg["customer_id"], result, request_id)
        await self._waker.settle(topics.BODY_MESH_RESULT)
        log.info("body build answered", extra={"step": "body.mesh_result", "status": status, "reason": reason})

    async def on_requested(self, msg: dict, request_id: str | None) -> None:
        try:
            girths = clean(msg["measurements"])
            sex = parse_sex(msg["sex"])
            look = parse_look(msg, sex)
        except NotEnoughMeasures:
            return await self._answer(msg, request_id, "failed", reason="not_enough_measures")
        except ValueError:
            return await self._answer(msg, request_id, "failed", reason="unknown_look")
        try:
            _, data = await asyncio.to_thread(self._mesher.glb, sex, float(msg["height_cm"]), girths, look)
        except (ImportError, FileNotFoundError):
            log.exception("body mesh needs the Anny build and the body3d assets")
            return await self._answer(msg, request_id, "failed", reason="unavailable")
        glb_key = f"{self._prefix}/compute/body-{uuid.uuid4()}.glb"
        await self._store.put(glb_key, data, "model/gltf-binary")
        await self._answer(msg, request_id, "ready", glb_key=glb_key)

    async def on_failure(self, event: str, msg: dict, request_id: str | None) -> None:
        await self._answer(msg, request_id, "failed", reason="build_failed")
