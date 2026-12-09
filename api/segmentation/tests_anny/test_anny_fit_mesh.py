"""The body .glb fitted to a measurement set: needs torch and anny (requirements-benchmark.txt), so `make benchmark-test`."""

import shutil
import tempfile
from pathlib import Path

import numpy as np
import pytest
import trimesh

from anny_fit.mesh import BodyMesher, Look, clean, default_look
from body3d.gltf import read_glb


@pytest.fixture(scope="module")
def mesher() -> BodyMesher:
    return BodyMesher()


def test_a_measurement_set_makes_a_glb_of_the_stated_height_that_is_cached(mesher):
    girths = clean({"bust": 90, "waist": 72, "hip": 98})
    key, data = mesher.glb("women", 168.0, girths)
    scene = trimesh.load(trimesh.util.wrap_as_stream(data), file_type="glb")
    ys = np.concatenate([g.vertices[:, 1] for g in scene.geometry.values()])
    assert np.ptp(ys) * 100 == pytest.approx(168.0, abs=0.5)
    assert mesher.glb("women", 168.0, girths, default_look("women")) == (key, data)


def test_a_wider_set_makes_a_wider_body(mesher):
    def girth(waist, hip):
        g = clean({"waist": waist, "hip": hip})
        _, data = mesher.glb("neutral", 178.0, g)
        scene = trimesh.load(trimesh.util.wrap_as_stream(data), file_type="glb")
        v = np.concatenate([m.vertices for m in scene.geometry.values()])
        belt = v[np.abs(v[:, 1] - (v[:, 1].min() + 0.55 * 1.78)) < 0.03]
        return np.ptp(belt[:, 0]) * np.ptp(belt[:, 2])

    assert girth(100, 112) > girth(76, 92)


def test_the_fit_follows_the_customers_sex_and_never_one_body(mesher):
    girths = clean({"bust": 96, "waist": 80, "hip": 98})
    gender = {sex: mesher.fit_shape(sex, 172.0, girths)["gender"] for sex in ("women", "men", "neutral")}
    assert gender["women"] >= 0.5 >= gender["men"]
    assert 0.35 <= gender["neutral"] <= 0.65
    assert gender["men"] < gender["neutral"] < gender["women"] or abs(gender["neutral"] - 0.5) < 0.16


def test_the_glb_wears_the_chosen_hair_and_skin(mesher):
    girths = clean({"bust": 96, "waist": 80, "hip": 98})
    look = Look("locs", "burgundy", "deep")
    _, data = mesher.glb("women", 168.0, girths, look)
    path = Path(tempfile.mkdtemp(prefix="glb-")) / "body.glb"
    path.write_bytes(data)
    document, _ = read_glb(path)
    names = {m["name"] for m in document["materials"]}
    assert {"skin", "hair", "eyes"} <= names  # a body with skin, hair and eyes, never the bare grey mesh
    params = document["nodes"][-1]["extras"]["apparule"]["params"]
    assert (params["hair"], params["hair_colour"], params["skin_tone"]) == ("locs", "burgundy", "deep")
    assert params["gender"] >= 0.5
    shutil.rmtree(path.parent)
