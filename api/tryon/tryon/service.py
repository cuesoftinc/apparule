"""The re-fit service: POST /v1/fit {post_id, garment_glb_key, wearer, measures, look, measures_hash} -> {status, glb_key}.

The draped cloth of each garment is kept as `<store>/<glb name>.cloth.npz` (the post id when no glb key is sent); a fit writes `<store>/fit/<post_id>-<hash>.glb`.
The store is a directory or, as `gs://<bucket>`, the bucket the garment worker uploads to (see fitstore.py); the fit then answers the object key the API signs.
"""

from __future__ import annotations

import json
import re
import tempfile
from collections.abc import Callable
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

from . import head, modesty, post3d
from .fitstore import FitStore, LocalFitStore, open_store, under

SAFE = re.compile(r"^[A-Za-z0-9_-]{1,80}$")
BodyFor = Callable[[dict[str, float], str], tuple]  # measures, wearer -> body vertices (cm), faces, and the phenotype the body was built from when the model knows it


def default_fitted_body(measures: dict[str, float], wearer: str):
    """(vertices, faces, phenotype) of the body that matches the measures; the phenotype is what body3d builds the shopper's head, skin and hair from."""
    from . import gc_body

    def build(ph):
        return gc_body.build(ph)[0]

    ph, v = post3d.fit_phenotype(measures, build, wearer, gc_body.arm_mask())
    return v, gc_body.build(ph)[1], ph


def default_body_for(measures: dict[str, float], wearer: str):
    v, f, _ = default_fitted_body(measures, wearer)
    return v, f


def fit(store: Path | FitStore, req: dict, body_for: BodyFor = default_fitted_body) -> dict:
    if isinstance(store, Path):
        store = LocalFitStore(store)
    post, h = str(req.get("post_id", "")), str(req.get("measures_hash", ""))
    key = str(req.get("garment_glb_key") or "")
    stem = Path(key).name.removesuffix(".glb") if key else post
    if not SAFE.match(post) or not SAFE.match(h) or not SAFE.match(stem):
        return {"status": "failed", "reason": "bad ids"}
    cloth = store.get(key, stem, "cloth.npz")
    if cloth is None:
        return {"status": "failed", "reason": "no draped garment for this post"}
    m = req.get("measures") or {}
    if any(not isinstance(m.get(k), (int, float)) or m[k] <= 0 for k in post3d.MEASURE_KEYS):
        return {"status": "failed", "reason": "measures need height, bust, waist and hips in cm"}
    done = store.existing_fit(post, h, key)
    if done:
        return {"status": "ready", "glb_key": done}
    try:
        look = head.read_look(req.get("look"))
        skin = head.read_skin(req.get("look"))
    except ValueError as exc:
        return {"status": "failed", "reason": str(exc)}
    v, f, *rest = body_for({k: float(m[k]) for k in post3d.MEASURE_KEYS}, req.get("wearer", "female"))
    design = store.get(key, stem, "design.json")
    meta = json.loads(design.read_text()) if design else {}
    with tempfile.TemporaryDirectory(prefix="fit-") as tmp:
        out = under(Path(tmp), f"{post}-{h}.glb")
        colour = meta.get("base_colour", "#cccccc")
        phenotype = rest[0] if rest else None
        if phenotype is None:  # a body the Anny model did not make (the tests' own): plain, without a head
            post3d.refit(cloth, v, f, colour, out)
        else:
            try:
                params = head.params_for(phenotype, req.get("wearer", "female"), look, skin)
            except ValueError as exc:
                return {"status": "failed", "reason": str(exc)}
            cloth_v, cloth_f = post3d.refit_cloth(cloth, v, f)
            head.write_body_glb(
                out,
                params,
                v,
                post3d.garment_nodes(cloth_v, cloth_f, float(v[:, 1].min()), colour, {"refit": True}, meta.get("material"), meta.get("details")),
                base=modesty.base_pieces(cloth_v, v),
            )
        return {"status": "ready", "glb_key": store.put_fit(post, h, key, out)}


def make_handler(store: Path | FitStore, body_for: BodyFor = default_fitted_body):
    class H(BaseHTTPRequestHandler):
        def do_POST(self):  # noqa: N802
            if self.path != "/v1/fit":
                return self._send(404, {"status": "failed", "reason": "not found"})
            try:
                req = json.loads(self.rfile.read(min(int(self.headers.get("content-length", 0)), 1 << 16)))
            except ValueError:
                return self._send(400, {"status": "failed", "reason": "bad json"})
            res = fit(store, req, body_for)
            self._send(200 if res["status"] == "ready" else 422, res)

        def do_GET(self):  # noqa: N802
            self._send(200, {"ok": True}) if self.path == "/health" else self._send(404, {})

        def _send(self, code, body):
            b = json.dumps(body).encode()
            self.send_response(code)
            self.send_header("content-type", "application/json")
            self.send_header("content-length", str(len(b)))
            self.end_headers()
            self.wfile.write(b)

        def log_message(self, *a):
            pass

    return H


def serve(store: Path | FitStore, port: int = 8086) -> None:
    ThreadingHTTPServer(("0.0.0.0", port), make_handler(store)).serve_forever()  # noqa: S104


if __name__ == "__main__":
    import os

    serve(open_store(os.environ.get("TRYON_STORE", "store")), int(os.environ.get("PORT", "8086")))
