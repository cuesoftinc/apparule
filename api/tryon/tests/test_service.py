import json
import threading
import urllib.error
import urllib.request
from http.server import ThreadingHTTPServer

import numpy as np
from test_post3d import tube

from tryon import service

M = {"height": 170, "bust": 90, "waist": 70, "hips": 96}


def _store(tmp_path):
    ref, f = tube(15)
    cloth, cf = tube(17)
    np.savez(tmp_path / "p1.cloth.npz", v=cloth, f=cf, ref=ref)
    (tmp_path / "p1.design.json").write_text(json.dumps({"base_colour": "#336699"}))
    return f


def test_fit_writes_a_glb_and_reuses_it(tmp_path):
    f = _store(tmp_path)
    calls = []

    def body_for(m, wearer):
        calls.append(wearer)
        return tube(19)[0], f

    r = service.fit(tmp_path, {"post_id": "p1", "measures_hash": "abc", "measures": M, "wearer": "female"}, body_for)
    assert r["status"] == "ready" and (tmp_path / "fit" / "p1-abc.glb").exists()
    service.fit(tmp_path, {"post_id": "p1", "measures_hash": "abc", "measures": M}, body_for)
    assert calls == ["female"]


def test_fit_refuses_bad_input(tmp_path):
    _store(tmp_path)
    assert service.fit(tmp_path, {"post_id": "../x", "measures_hash": "a", "measures": M})["status"] == "failed"
    assert service.fit(tmp_path, {"post_id": "nope", "measures_hash": "a", "measures": M})["reason"].startswith("no draped")
    assert "measures" in service.fit(tmp_path, {"post_id": "p1", "measures_hash": "a", "measures": {"height": 1}})["reason"]


def test_http_fit_and_health(tmp_path):
    f = _store(tmp_path)
    srv = ThreadingHTTPServer(("127.0.0.1", 0), service.make_handler(tmp_path, lambda m, w: (tube(19)[0], f)))
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    base = f"http://127.0.0.1:{srv.server_port}"
    try:
        assert json.load(urllib.request.urlopen(base + "/health"))["ok"]
        req = urllib.request.Request(base + "/v1/fit", json.dumps({"post_id": "p1", "measures_hash": "h1", "measures": M}).encode(), {"content-type": "application/json"})
        assert json.load(urllib.request.urlopen(req))["status"] == "ready"
        bad = urllib.request.Request(base + "/v1/fit", b"{", {"content-type": "application/json"})
        try:
            urllib.request.urlopen(bad)
        except urllib.error.HTTPError as e:
            assert e.code == 400
    finally:
        srv.shutdown()


def test_fit_finds_the_cloth_by_the_glb_name(tmp_path):
    f = _store(tmp_path)
    (tmp_path / "p1.cloth.npz").rename(tmp_path / "job9.cloth.npz")
    r = service.fit(tmp_path, {"post_id": "p2", "garment_glb_key": "garments/ab/job9.glb", "measures_hash": "h", "measures": M}, lambda m, w: (tube(19)[0], f))
    assert r["status"] == "ready"
