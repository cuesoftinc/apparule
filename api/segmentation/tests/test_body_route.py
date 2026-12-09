"""POST /internal/body-mesh: who may call it, what it refuses and what it answers (the fit itself is in tests_anny)."""

from fastapi import FastAPI
from fastapi.testclient import TestClient

from anny_fit.mesh import clean, mesh_key, sex_of
from body_route import router

COMMON = "apparule-common@p.iam.gserviceaccount.com"
AUDIENCE = "https://apparule-api-segmentation-1.us-central1.run.app"
BODY = {"height_cm": 170, "measurements": {"bust": 92, "waist": 74, "hip": 100, "shoulder": 40}}


class FakeMesher:
    def __init__(self):
        self.calls = []

    def glb(self, sex, height_cm, girths):
        self.calls.append((sex, height_cm, girths))
        return mesh_key(sex, height_cm, girths), b"glTF-bytes"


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
    res = post(client(mesher))
    assert res.status_code == 200
    assert res.headers["content-type"] == "model/gltf-binary"
    assert res.content == b"glTF-bytes"
    assert res.headers["x-mesh-key"] == mesh_key("women", 170.0, {"bust": 92.0, "waist": 74.0, "hip": 100.0})
    assert mesher.calls == [("women", 170.0, {"bust": 92.0, "waist": 74.0, "hip": 100.0})]


def test_a_set_without_a_waist_or_a_height_is_refused():
    c = client()
    assert post(c, {"height_cm": 170, "measurements": {"bust": 92}}).json()["error"]["code"] == "not_enough_measures"
    assert post(c, {"measurements": {"bust": 92, "waist": 70}}).json()["error"]["code"] == "validation_failed"
    assert post(c, {"height_cm": 20, "measurements": {"bust": 92, "waist": 70}}).status_code == 422


def test_the_key_is_the_girths_to_a_millimetre_and_the_chest_stands_for_the_bust():
    a = clean({"chest": 100.04, "waist": 80, "shoulder": 44})
    assert a == {"bust": 100.0, "waist": 80.0}
    assert sex_of(a) == "women" and sex_of({"waist": 80.0, "hip": 90.0}) == "men"
    assert mesh_key("men", 180, a) == mesh_key("men", 180.04, {"waist": 80.0, "bust": 100.0})
    assert mesh_key("men", 180, a) != mesh_key("men", 181, a)
