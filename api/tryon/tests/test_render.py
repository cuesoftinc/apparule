import io

import numpy as np
import pytest
from PIL import Image
from test_post3d import tube

from tryon import render


def jpeg(colour=(120, 120, 120), size=(64, 96)):
    b = io.BytesIO()
    Image.new("RGB", size, colour).save(b, format="JPEG")
    return b.getvalue()


class MemStore:
    def __init__(self, files=None):
        self.files = dict(files or {})

    def get(self, key):
        return self.files[key]

    def put(self, key, data, content_type):
        self.files[key] = data


JOB = {"job_id": "j1", "post_id": "p1", "account_id": "a1", "person": {"kind": "photo", "key": "pre/media/capture/a1/front.jpg"}, "garment_image_key": "pre/media/p1/0.jpg"}


def test_recolour_keeps_light_and_shade():
    grad = Image.fromarray(np.tile(np.linspace(40, 220, 64, dtype=np.uint8), (32, 1))).convert("RGB")
    out = np.asarray(render.recolour(grad, "#2f8a42"), float)
    assert out[0, 5, 1] > out[0, 5, 0] and out[0, 5, 1] > out[0, 5, 2]  # green dominates
    assert out[0, 60].max() > out[0, 5].max()  # still light to dark


def test_handle_render_ready_stores_under_the_account_prefix():
    store = MemStore({"pre/media/capture/a1/front.jpg": jpeg()})
    prov = render.FakeProvider()
    r = render.handle_render(JOB, store, prov, lambda j: jpeg((200, 40, 40)), lambda j: b"")
    assert r["status"] == "ready" and r["image_key"] == "pre/media/tryon-render/a1/j1.jpg" and r["image_key"] in store.files
    assert prov.calls and prov.calls[0][2] == "auto"


def test_handle_render_body_path_uses_the_portrait():
    store = MemStore()
    job = {**JOB, "person": {"kind": "body", "key": None}}
    r = render.handle_render(job, store, render.FakeProvider(), lambda j: jpeg(), lambda j: jpeg((90, 90, 90)))
    assert r["status"] == "ready"


def test_handle_render_failure_gives_a_plain_reason_and_no_object():
    store = MemStore({"pre/media/capture/a1/front.jpg": jpeg()})
    r = render.handle_render(JOB, store, render.FakeProvider(fail="provider could not render this look"), lambda j: jpeg(), lambda j: b"")
    assert r["status"] == "failed" and r["reason"] == "provider could not render this look" and r["image_key"] is None
    assert not any("tryon-render" in k for k in store.files)


def test_fashn_provider_polls_until_completed():
    calls = []

    def http(method, path, body=None):
        calls.append((method, path))
        if method == "POST":
            assert body["model_name"] == "tryon-v1.6" and body["inputs"]["model_image"].startswith("data:image/")
            return {"id": "abc"}
        return {"status": "completed", "output": ["https://cdn.example/x.png"]} if len([c for c in calls if c[0] == "GET"]) > 1 else {"status": "processing"}

    p = render.FashnProvider("k", http=http, fetch=lambda u: b"PICTURE", sleep=lambda s: None)
    assert p.render(jpeg(), jpeg()) == b"PICTURE" and calls[0] == ("POST", "/run") and calls[-1] == ("GET", "/status/abc")


def test_fashn_provider_failures_are_render_errors():
    p = render.FashnProvider("k", http=lambda m, path, b=None: {"id": "z"} if m == "POST" else {"status": "failed"}, fetch=lambda u: b"", sleep=lambda s: None)
    with pytest.raises(render.RenderError):
        p.render(jpeg(), jpeg())
    with pytest.raises(ValueError):
        p.render(jpeg(), jpeg(), "shoes")


def test_fashn_photographs_a_drawn_body_with_model_create_at_one_credit():
    sent = []

    def http(method, path, body=None):
        if method == "POST":
            sent.append(body)
            return {"id": "m1"}
        return {"status": "completed", "output": ["https://cdn.example/standin.png"]}

    p = render.FashnProvider("k", http=http, fetch=lambda u: b"STANDIN", sleep=lambda s: None)
    assert p.stand_in(jpeg(), "a real man") == b"STANDIN"
    [body] = sent
    assert body["model_name"] == "model-create" and body["inputs"]["prompt"] == "a real man"
    assert body["inputs"]["image_reference"].startswith("data:image/jpeg;base64,")
    assert (body["inputs"]["generation_mode"], body["inputs"]["resolution"], body["inputs"]["num_images"]) == ("fast", "1k", 1)


def test_the_stand_in_prompt_is_a_real_person_of_the_shoppers_own_look():
    man = render.stand_in_prompt({"sex": "man", "skin_tone": "medium_deep", "hair": "low_cut", "hair_colour": "black"})
    assert "real medium-deep-skinned man with black low cut hair" in man and "fitted grey shorts" in man and "silhouette" in man
    woman = render.stand_in_prompt({"sex": "woman", "skin_tone": "deep", "hair": "hijab", "hair_colour": "navy"})
    assert "deep-skinned woman with a navy hijab" in woman
    assert "clean-shaven head" in render.stand_in_prompt({"sex": "man", "skin_tone": "ebony", "hair": "bald", "hair_colour": "black"})
    assert "mannequin" not in man.lower() and "render" not in man.lower()


def test_fashn_refuses_a_non_https_picture():
    with pytest.raises(render.RenderError):
        render.FashnProvider._download("http://insecure.example/x.png")


def test_body_portrait_is_a_picture_of_the_body():
    v, f = tube(15, rows=60, h=170)
    im = Image.open(io.BytesIO(render.body_portrait(v, f, (192, 288))))
    assert im.size == (192, 288) and np.asarray(im).std() > 5


def test_the_picture_download_names_itself_so_the_provider_edge_does_not_refuse_it(monkeypatch):
    seen = {}

    class Reply:
        def __enter__(self):
            return self

        def __exit__(self, *exc):
            return False

        def read(self, n=-1):
            return b"PICTURE"

    def fake_urlopen(req, timeout=None):
        seen["agent"] = req.get_header("User-agent")
        return Reply()

    monkeypatch.setattr(render.urllib.request, "urlopen", fake_urlopen)
    assert render.FashnProvider._download("https://media.example.com/x.png") == b"PICTURE"
    assert seen["agent"] == render.USER_AGENT and "urllib" not in seen["agent"].lower()
