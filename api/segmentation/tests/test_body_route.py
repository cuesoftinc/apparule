"""POST /internal/body-mesh: who may call it, what it refuses and what it answers (the fit itself is in tests_anny)."""

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient

from anny_fit.mesh import Look, clean, default_look, mesh_key, parse_look, parse_sex
from body_route import router

COMMON = "apparule-common@p.iam.gserviceaccount.com"
AUDIENCE = "https://apparule-api-segmentation-1.us-central1.run.app"
BODY = {"height_cm": 170, "measurements": {"bust": 92, "waist": 74, "hip": 100, "shoulder": 40}}


class FakeMesher:
    def __init__(self):
        self.calls = []

    def glb(self, sex, height_cm, girths, look):
        self.calls.append((sex, height_cm, girths, look))
        return mesh_key(sex, height_cm, girths, look), b"glTF-bytes"


def verify(token, audience):
    if token != "good":
        raise ValueError("bad token")
    return {"email": COMMON, "email_verified": True}


def client(mesher=None, audience=AUDIENCE, invokers=(COMMON,)):
    app = FastAPI()
    app.include_router(router(mesher or FakeMesher(), audience, list(invokers), verify))
    return TestClient(app)


def post(c, body=BODY, token="good"):
    return c.post("/internal/body-mesh", json=body, headers={"Authorization": f"Bearer {token}"} if token else {})


def test_a_caller_that_is_not_checked_gets_nothing():
    c = client()
    assert post(c, token=None).status_code == 401
    assert post(c, token="bad").status_code == 401
    assert post(client(audience=""), token="good").status_code == 503


def test_a_measurement_set_answers_a_glb_with_its_key():
    mesher = FakeMesher()
    res = post(client(mesher), {**BODY, "sex": "women"})
    assert res.status_code == 200
    assert res.headers["content-type"] == "model/gltf-binary"
    assert res.content == b"glTF-bytes"
    girths = {"bust": 92.0, "waist": 74.0, "hip": 100.0}
    look = Look("bob", "black", "medium")
    assert res.headers["x-mesh-key"] == mesh_key("women", 170.0, girths, look)
    assert mesher.calls == [("women", 170.0, girths, look)]


def test_the_body_is_built_for_the_sex_it_is_sent_never_guessed_from_the_girths():
    mesher = FakeMesher()
    c = client(mesher)
    chest_only = {"height_cm": 180, "measurements": {"chest": 100, "waist": 84, "hip": 98}}
    assert post(c, {**chest_only, "sex": "men"}).status_code == 200
    assert post(c, {**chest_only, "sex": "women"}).status_code == 200
    assert post(c, chest_only).status_code == 200  # a request with no sex is the neutral body
    assert [call[0] for call in mesher.calls] == ["men", "women", "neutral"]
    assert post(c, {**chest_only, "sex": "male"}).json()["error"]["code"] == "validation_failed"


def test_the_look_comes_from_the_request_and_defaults_from_the_sex():
    mesher = FakeMesher()
    c = client(mesher)
    post(c, {**BODY, "sex": "men"})
    post(c, {**BODY, "sex": "women", "hair": "locs", "hair_colour": "burgundy", "skin_tone": "ebony"})
    post(c, {**BODY, "sex": "women", "hair": "hijab", "hair_colour": "auburn"})  # a hair colour is not a fabric
    assert [call[3] for call in mesher.calls] == [Look("low_cut", "black", "medium"), Look("locs", "burgundy", "ebony"), Look("hijab", "ivory", "medium")]
    assert post(c, {**BODY, "hair": "mohawk"}).json()["error"]["code"] == "validation_failed"
    assert post(c, {**BODY, "skin_tone": "orange"}).status_code == 422


def test_a_set_without_a_waist_or_a_height_is_refused():
    c = client()
    assert post(c, {"height_cm": 170, "measurements": {"bust": 92}}).json()["error"]["code"] == "not_enough_measures"
    assert post(c, {"measurements": {"bust": 92, "waist": 70}}).json()["error"]["code"] == "validation_failed"
    assert post(c, {"height_cm": 20, "measurements": {"bust": 92, "waist": 70}}).status_code == 422


def test_the_key_is_the_girths_to_a_millimetre_and_the_chest_stands_for_the_bust():
    a = clean({"chest": 100.04, "waist": 80, "shoulder": 44})
    assert a == {"bust": 100.0, "waist": 80.0}
    look = default_look("men")
    assert mesh_key("men", 180, a, look) == mesh_key("men", 180.04, {"waist": 80.0, "bust": 100.0}, look)
    assert mesh_key("men", 180, a, look) != mesh_key("men", 181, a, look)


def test_a_sex_or_a_look_is_another_body():
    g = {"waist": 80.0, "bust": 100.0}
    keys = {
        mesh_key("men", 180, g, default_look("men")),
        mesh_key("women", 180, g, default_look("men")),
        mesh_key("men", 180, g, Look("fade", "black", "medium")),
        mesh_key("men", 180, g, Look("low_cut", "brown", "medium")),
        mesh_key("men", 180, g, Look("low_cut", "black", "deep")),
    }
    assert len(keys) == 5


def test_the_sex_is_men_women_or_neutral_and_nothing_is_inferred():
    assert [parse_sex(v) for v in ("men", "women", "neutral", None)] == ["men", "women", "neutral", "neutral"]
    with pytest.raises(ValueError):
        parse_sex("other")
    assert [default_look(s).hair for s in ("women", "men", "neutral")] == ["bob", "low_cut", "crop"]
    assert parse_look({"hair": "fade"}, "men") == Look("fade", "black", "medium")
