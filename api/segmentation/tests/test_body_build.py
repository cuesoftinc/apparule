"""apparule.body.mesh_requested: a built body is stored under compute/ and answered ready; what can never build is answered failed."""

from anny_fit.mesh import mesh_key
from body_build import BodyBuilds
from kafka import topics

REQUEST = {
    "customer_id": "1e2f3a4b-5c6d-4e7f-8091-a2b3c4d5e6f7",
    "key": "9f86d081884c7d659a2feaa0c55ad015-3a7bd3e2360a",
    "height_cm": 170,
    "measurements": {"bust": 92, "waist": 74, "hip": 100},
    "sex": "women",
    "hair": "bob",
    "hair_colour": "black",
    "skin_tone": "medium",
}


class Mesher:
    def __init__(self, error=None):
        self.error, self.calls = error, []

    def glb(self, sex, height_cm, girths, look):
        self.calls.append((sex, height_cm, girths))
        if self.error:
            raise self.error
        return mesh_key(sex, height_cm, girths, look), b"glTF-bytes"


def build(mesher, contract, store):
    sent, settled = [], []

    class Producer:
        async def send(self, event, key, data, request_id):
            contract.validate_data(event, data)
            sent.append((event, key, data, request_id))

    class Waker:
        async def settle(self, reason):
            settled.append(reason)

    return BodyBuilds(mesher, Producer(), Waker(), store, "apparule/test"), sent, settled


async def test_a_built_body_is_stored_and_answered_ready(contract, store):
    builds, sent, settled = build(Mesher(), contract, store)
    await builds.on_requested(REQUEST, "r1")
    ((event, key, data, request_id),) = sent
    assert (event, key, request_id, data["status"], data["key"]) == (topics.BODY_MESH_RESULT, REQUEST["customer_id"], "r1", "ready", REQUEST["key"])
    assert data["glb_key"].startswith("apparule/test/compute/body-") and store.objects[data["glb_key"]] == b"glTF-bytes"
    assert settled == [topics.BODY_MESH_RESULT]


async def test_a_request_that_can_never_build_is_answered_failed_with_its_reason(contract, store):
    for change, reason in (({"measurements": {"waist": 74}}, "not_enough_measures"), ({"skin_tone": "purple"}, "unknown_look"), ({"hair": "nope"}, "unknown_look")):
        mesher = Mesher()
        builds, sent, _ = build(mesher, contract, store)
        await builds.on_requested({**REQUEST, **change}, "r1")
        assert [(d["status"], d["reason"]) for _, _, d, _ in sent] == [("failed", reason)], change
        assert not mesher.calls and not store.objects


async def test_a_missing_anny_build_is_answered_unavailable_and_a_crash_is_retried_then_failed(contract, store):
    builds, sent, _ = build(Mesher(FileNotFoundError("assets")), contract, store)
    await builds.on_requested(REQUEST, "r1")
    assert [(d["status"], d["reason"]) for _, _, d, _ in sent] == [("failed", "unavailable")]
    builds, sent, _ = build(Mesher(RuntimeError("boom")), contract, store)
    try:
        await builds.on_requested(REQUEST, "r1")
    except RuntimeError:
        await builds.on_failure(topics.BODY_MESH_REQUESTED, REQUEST, "r1")
    assert [(d["status"], d["reason"]) for _, _, d, _ in sent] == [("failed", "build_failed")]
