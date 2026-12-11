import json

import numpy as np
from pygltflib import GLTF2
from scipy.spatial import cKDTree

from tryon import post3d


def tube(radius, n=40, rows=30, h=170.0):
    th = np.linspace(0, 2 * np.pi, n, endpoint=False)
    ys = np.linspace(0, h, rows)
    v = np.array([[radius * np.cos(t), y, radius * np.sin(t)] for y in ys for t in th])
    f = []
    for r in range(rows - 1):
        for c in range(n):
            a, b, c2, d = r * n + c, r * n + (c + 1) % n, (r + 1) * n + c, (r + 1) * n + (c + 1) % n
            f += [[a, b, c2], [b, d, c2]]
    return v, np.array(f)


def test_transfer_follows_a_wider_body_and_stays_off_the_skin():
    ref, _ = tube(15)
    new, nf = tube(20)
    cloth, cf = tube(17)
    out = post3d.transfer(cloth, cf, ref, new, nf)
    r = np.hypot(out[:, 0], out[:, 2])
    assert r.mean() > 21 and r.min() > 19.9
    d, _ = cKDTree(new).query(out)
    assert d.min() >= 0.2


def test_transfer_rejects_different_topologies():
    a, af = tube(15)
    b, bf = tube(15, rows=20)
    try:
        post3d.transfer(a, af, a, b, bf)
    except ValueError:
        return
    raise AssertionError("no error")


def test_body_measures_read_a_cylinder():
    v, _ = tube(15, rows=300)
    m = post3d.body_measures(v)
    assert abs(m["height"] - 170) < 1 and abs(m["waist"] - 2 * np.pi * 15) < 2


def test_fit_phenotype_matches_measures_with_a_fake_builder():
    def build(ph):
        v, _ = tube(10 + 12 * ph["weight"], rows=300, h=140 + 50 * ph["height"])
        return v

    want = post3d.body_measures(build(dict(weight=0.7, height=0.4)))
    ph, body = post3d.fit_phenotype(want, build, "female")
    got = post3d.body_measures(body)
    assert abs(got["waist"] - want["waist"]) / want["waist"] < 0.03 and abs(got["height"] - want["height"]) < 3


def test_check_design():
    schema = {"meta.upper": {"type": "select_null", "range": ["FittedShirt", "Shirt", None]}, "shirt.length": {"type": "float", "range": [0.5, 3.5]}}
    assert post3d.check_design({"meta.upper": "Shirt", "shirt.length": 1.0}, schema) == []
    assert len(post3d.check_design({"meta.upper": "Cape", "shirt.length": 9, "x": 1}, schema)) == 3
    assert post3d.check_design({}, schema)


def test_write_glb_names_the_material_garment(tmp_path):
    bv, bf = tube(15)
    gv, gf = tube(17)
    p = tmp_path / "a.glb"
    post3d.write_glb(p, gv, gf, bv, bf, "#b8592f")
    g = GLTF2().load_binary(str(p))
    assert [m.name for m in g.materials] == ["skin", "garment"]
    assert [m.name for m in g.meshes] == ["body", "garment"]
    assert g.materials[1].pbrMetallicRoughness.baseColorFactor[:3] == [184 / 255, 89 / 255, 47 / 255]


def test_run_job_ready_and_failed(tmp_path):
    bv, bf = tube(15)
    gv, gf = tube(17)
    ad = post3d.Adapters(read_design=lambda im, w: {"design": {}, "wearer": "female", "base_colour": "#336699"}, drape=lambda r, j: (gv, gf, bv), body=lambda w: (bv, bf))
    ok = post3d.run_job({"job_id": "j1", "post_id": "p1"}, [], tmp_path, ad)
    assert ok["status"] == "ready" and (tmp_path / "j1.glb").exists() and json.loads((tmp_path / "j1.design.json").read_text())["wearer"] == "female"
    bad = post3d.Adapters(read_design=lambda im, w: (_ for _ in ()).throw(RuntimeError("no garment in photo")), drape=ad.drape, body=ad.body)
    f = post3d.run_job({"job_id": "j2", "sketch_id": "s"}, [], tmp_path, bad)
    assert f["status"] == "failed" and "no garment" in f["reason"] and f["sketch_id"] == "s"


def test_refit_writes_a_glb_with_the_new_body(tmp_path):
    ref, bf = tube(15)
    cloth, cf = tube(17)
    np.savez(tmp_path / "c.npz", v=cloth, f=cf, ref=ref)
    new, _ = tube(19)
    post3d.refit(tmp_path / "c.npz", new, bf, "#112233", tmp_path / "o.glb")
    g = GLTF2().load_binary(str(tmp_path / "o.glb"))
    assert [m.name for m in g.meshes] == ["body", "garment"]


def test_lift_off_skin_clears_a_cloth_that_sinks_into_the_body():
    body, bf = tube(15)
    cloth, cf = tube(14.5)
    out = post3d.lift_off_skin(cloth, cf, body, bf, 0.5)
    assert np.hypot(out[:, 0], out[:, 2]).min() > 15.3
    far, _ = tube(20)
    assert np.allclose(post3d.lift_off_skin(far, cf, body, bf, 0.5), far, atol=1e-6)
