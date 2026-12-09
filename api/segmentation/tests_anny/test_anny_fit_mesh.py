"""The body .glb fitted to a measurement set: needs torch and anny (requirements-benchmark.txt), so `make benchmark-test`."""

import numpy as np
import pytest
import trimesh

from anny_fit.mesh import BodyMesher, clean, sex_of


@pytest.fixture(scope="module")
def mesher() -> BodyMesher:
    return BodyMesher()


def test_a_measurement_set_makes_a_glb_of_the_stated_height_that_is_cached(mesher):
    girths = clean({"bust": 90, "waist": 72, "hip": 98})
    key, data = mesher.glb(sex_of(girths), 168.0, girths)
    scene = trimesh.load(trimesh.util.wrap_as_stream(data), file_type="glb")
    ys = np.concatenate([g.vertices[:, 1] for g in scene.geometry.values()])
    assert np.ptp(ys) * 100 == pytest.approx(168.0, abs=0.5)
    assert mesher.glb("women", 168.0, girths) == (key, data)


def test_a_wider_set_makes_a_wider_body(mesher):
    def girth(waist, hip):
        g = clean({"waist": waist, "hip": hip})
        _, data = mesher.glb(sex_of(g), 178.0, g)
        scene = trimesh.load(trimesh.util.wrap_as_stream(data), file_type="glb")
        v = np.concatenate([m.vertices for m in scene.geometry.values()])
        belt = v[np.abs(v[:, 1] - (v[:, 1].min() + 0.55 * 1.78)) < 0.03]
        return np.ptp(belt[:, 0]) * np.ptp(belt[:, 2])

    assert girth(100, 112) > girth(76, 92)
