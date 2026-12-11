"""Bake the drape of the landing gown into assets.

usage: bake_garment.py <boxmesh.obj> <sim.npz> <chosen_geom.npz> <out_dir> [--keys N]
Writes garment-drape.glb (the settled gown: positions, normals, fabric uv in TEXCOORD_0, layout uv in TEXCOORD_1, _WELD),
garment-motion.bin (flat sheet, box position and sim keyframes, int16) and garment-sketch.webp (the pattern sheet drawn in pencil).
Scene frame: metres, y up, floor 0, +z front (the frame of chosen.glb).
The landing run: mermaid design (FittedShirt, sleeveless, GodetSkirt over PencilSkirt, 8 godets, hem 6 cm off the floor) on the chosen body, box mesh 1.0 cm,
Warp sim of GarmentCode defaults on an MX250 (max_sim_steps 2400, max_frame_time 900, max_sim_time 3600, a frame stored every 6 steps), static after 585 steps,
0 body and 0 self collisions; 16 keyframes picked.
"""

import argparse
import json
import struct
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from pygltflib import (
    ARRAY_BUFFER,
    ELEMENT_ARRAY_BUFFER,
    FLOAT,
    UNSIGNED_INT,
    UNSIGNED_SHORT,
    Accessor,
    Asset,
    Attributes,
    Buffer,
    BufferView,
    GLTF2,
    Material,
    Mesh,
    Node,
    PbrMetallicRoughness,
    Primitive,
    Scene,
)

TILE_M = 0.4  # fabric repeat, as the scene's old dress
STEP = 0.0005  # m per integer step in the motion file
SHEET_HEIGHT_M = 1.6  # the flat sheet is drawn at most this tall


def parse_obj(path):
    v, vt, f, ft = [], [], [], []
    for line in open(path):
        p = line.split()
        if not p:
            continue
        if p[0] == "v":
            v.append([float(x) for x in p[1:4]])
        elif p[0] == "vt":
            vt.append([float(x) for x in p[1:3]])
        elif p[0] == "f":
            ids = [q.split("/") for q in p[1:]]
            assert len(ids) == 3
            f.append([int(i[0]) - 1 for i in ids])
            ft.append([int(i[1]) - 1 for i in ids])
    return np.array(v), np.array(vt), np.array(f), np.array(ft)


def welded_normals(pos, faces_w, nv):
    tri = pos[faces_w]
    fn = np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0])
    n = np.zeros((nv, 3))
    for k in range(3):
        np.add.at(n, faces_w[:, k], fn)
    return n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)


def sketch_image(vt, ft, size=2048):
    """Pattern sheet in pencil: paper, a light grid, every piece's cut line, and a grain arrow."""
    ss = 2
    w = size * ss
    img = Image.new("RGB", (w, w), (246, 241, 231))
    d = ImageDraw.Draw(img)
    for i in range(0, w + 1, 64 * ss // 2):
        d.line([(i, 0), (i, w)], fill=(226, 220, 207), width=1)
        d.line([(0, i), (w, i)], fill=(226, 220, 207), width=1)
    px = lambda uv: (uv[0] * w, (1 - uv[1]) * w)
    # edges used by one triangle only, per piece
    edges = {}
    for tri in ft:
        for a, b in ((0, 1), (1, 2), (2, 0)):
            e = tuple(sorted((int(tri[a]), int(tri[b]))))
            edges[e] = edges.get(e, 0) + 1
    border = [e for e, c in edges.items() if c == 1]
    # pieces: connected components over uv vertices
    parent = list(range(len(vt)))

    def find(x):
        while parent[x] != x:
            parent[x] = parent[parent[x]]
            x = parent[x]
        return x

    for tri in ft:
        for a in (1, 2):
            parent[find(int(tri[a]))] = find(int(tri[0]))
    # fill pieces slightly paler than the sheet, then outline
    for tri in ft:
        d.polygon([px(vt[i]) for i in tri], fill=(251, 248, 241), outline=(251, 248, 241))
    pencil = (46, 42, 54)
    rng = np.random.default_rng(3)
    for a, b in border:
        pa, pb = np.array(px(vt[a])), np.array(px(vt[b]))
        d.line([tuple(pa), tuple(pb)], fill=pencil, width=11)
    comps = {}
    for i in set(int(x) for x in ft.ravel()):
        comps.setdefault(find(i), []).append(i)
    for members in comps.values():
        pts = np.array([px(vt[i]) for i in members])
        c = pts.mean(0)
        # grain arrow through the piece's centre
        top, bottom = pts[:, 1].min(), pts[:, 1].max()
        length = (bottom - top) * 0.34
        x = c[0]
        y0, y1 = c[1] - length / 2, c[1] + length / 2
        d.line([(x, y0), (x, y1)], fill=pencil, width=8)
        for yy, s in ((y0, 1), (y1, -1)):
            d.line([(x - 16 * ss // 2, yy + s * 36 * ss // 2), (x, yy)], fill=pencil, width=8)
            d.line([(x + 16 * ss // 2, yy + s * 36 * ss // 2), (x, yy)], fill=pencil, width=8)
    img = img.filter(ImageFilter.GaussianBlur(0.6))
    return img.resize((size, size), Image.LANCZOS)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("box")
    ap.add_argument("sim")
    ap.add_argument("geom")
    ap.add_argument("out")
    ap.add_argument("--keys", type=int, default=14)
    ap.add_argument("--picks", default="", help="comma list of sim frame indices (into the stored frames) to keep; default spaced")
    a = ap.parse_args()
    out = Path(a.out)
    out.mkdir(parents=True, exist_ok=True)

    v, vt, f, ft = parse_obj(a.box)
    z = np.load(a.sim)
    frames = z["frames"].astype(np.float64)  # (F, V, 3) cm in the sim frame
    assert frames.shape[1] == len(v), (frames.shape, len(v))
    geom = np.load(a.geom)
    body_cm = geom["v"] * 100.0
    sim_body = z["body_v"].astype(np.float64)
    shift = (sim_body - body_cm).mean(0)
    resid = np.abs(sim_body - body_cm - shift).max()
    print("sim body shift cm", shift, "max residual cm", round(float(resid), 4))
    assert resid < 0.05, "sim body is not the chosen body"
    scene = (frames - shift) / 100.0

    # split vertices on (v, vt)
    key = f.astype(np.int64) * (len(vt) + 1) + ft
    uniq, inv = np.unique(key.reshape(-1), return_inverse=True)
    src_v, src_t = uniq // (len(vt) + 1), uniq % (len(vt) + 1)
    faces = inv.reshape(-1, 3).astype(np.uint32)
    nsplit = len(uniq)
    nweld = len(v)
    print("welded", nweld, "split", nsplit, "faces", len(faces))
    assert nweld < 65536 and nsplit < 65536

    # sheet: layout uv to metres through the 3D edge lengths of the cut pieces
    e3, euv = [], []
    for tri, tt in zip(f[::7], ft[::7]):
        for a_, b_ in ((0, 1), (1, 2)):
            l3 = np.linalg.norm(v[tri[a_]] - v[tri[b_]])
            luv = np.linalg.norm(vt[tt[a_]] - vt[tt[b_]])
            if luv > 1e-6:
                e3.append(l3)
                euv.append(luv)
    cm_per_uv = float(np.median(np.array(e3) / np.array(euv)))
    print("cm per uv unit", round(cm_per_uv, 1))
    uvs = vt[src_t]
    used = vt[np.unique(ft)]
    lo, hi = used.min(0), used.max(0)
    centre = (lo + hi) / 2
    sheet_h = (hi[1] - lo[1]) * cm_per_uv / 100.0
    sheet_scale = min(1.0, SHEET_HEIGHT_M / sheet_h)
    flat = np.zeros((nsplit, 3))
    flat[:, 0] = (uvs[:, 0] - centre[0]) * cm_per_uv / 100.0 * sheet_scale
    flat[:, 1] = (uvs[:, 1] - centre[1]) * cm_per_uv / 100.0 * sheet_scale
    print("sheet size m", (hi - lo) * cm_per_uv / 100.0 * sheet_scale)

    # fabric uv: the piece in metres, so the print keeps its scale and is not stretched
    fabric_uv = np.stack([(uvs[:, 0] - lo[0]) * cm_per_uv / 100.0 / TILE_M, (uvs[:, 1] - lo[1]) * cm_per_uv / 100.0 / TILE_M], axis=1)

    # keyframes: box position first, then picked sim frames, last is the settled frame
    nf = len(scene)
    if a.picks:
        picks = [int(x) for x in a.picks.split(",")]
    else:
        # denser early, where the cloth moves most
        t = np.linspace(0, 1, a.keys) ** 1.6
        picks = sorted(set(int(round(x * (nf - 1))) for x in t))
    print("frames stored", nf, "picked", picks)
    # no keyframe leaves cloth inside or closer than 4 mm to the skin (the fall passes through the bust and hips)
    sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "api" / "tryon"))
    from tryon.post3d import lift_off_skin

    lifted = {i: lift_off_skin(frames[i], f, body_cm, geom["f"], 0.4) for i in picks}
    scene = {i: (lifted[i] - shift) / 100.0 for i in picks}
    key_pos = [scene[i][src_v] for i in picks]
    final = scene[picks[-1]]
    final_split = final[src_v]

    # motion file: flat sheet, then the picks (box position is picks[0])
    allf = [flat] + key_pos
    stack = np.stack(allf)
    origin = stack.reshape(-1, 3).min(0) - 0.01
    q = np.round((stack - origin) / STEP)
    assert q.max() < 32767 and q.min() >= 0
    q = q.astype(np.int16)
    with open(out / "garment-motion.bin", "wb") as fh:
        fh.write(struct.pack("<4sIIf3f", b"GMOT", len(allf), nsplit, STEP, *origin))
        fh.write(q.tobytes())
    print("motion bytes", (out / "garment-motion.bin").stat().st_size)

    # glb of the settled garment
    final_w = final.astype(np.float64)
    nrm_w = welded_normals(final_w, f, nweld)
    nrm = nrm_w[src_v].astype(np.float32)
    pos = final_split.astype(np.float32)
    weld = src_v.astype(np.float32)  # index of the welded vertex, for normals while the cloth moves
    gl = GLTF2(asset=Asset(version="2.0", generator="apparule landing drape"))
    blob = bytearray()
    views, accs = [], []

    def add(arr, target, comp, kind, minmax=False):
        raw = arr.tobytes()
        off = len(blob)
        blob.extend(raw)
        while len(blob) % 4:
            blob.append(0)
        views.append(BufferView(buffer=0, byteOffset=off, byteLength=len(raw), target=target))
        acc = Accessor(bufferView=len(views) - 1, componentType=comp, count=len(arr), type=kind)
        if minmax:
            acc.min, acc.max = arr.min(0).tolist(), arr.max(0).tolist()
        accs.append(acc)
        return len(accs) - 1

    p = add(pos, ARRAY_BUFFER, FLOAT, "VEC3", True)
    n = add(nrm, ARRAY_BUFFER, FLOAT, "VEC3")
    t0 = add(fabric_uv.astype(np.float32), ARRAY_BUFFER, FLOAT, "VEC2")
    t1 = add(uvs.astype(np.float32), ARRAY_BUFFER, FLOAT, "VEC2")
    w = add(weld.reshape(-1), ARRAY_BUFFER, FLOAT, "SCALAR")
    i = add(faces.reshape(-1), ELEMENT_ARRAY_BUFFER, UNSIGNED_INT, "SCALAR")
    gl.accessors, gl.bufferViews = accs, views
    gl.buffers = [Buffer(byteLength=len(blob))]
    gl.materials = [Material(name="garment", doubleSided=True, pbrMetallicRoughness=PbrMetallicRoughness(baseColorFactor=[1, 1, 1, 1], metallicFactor=0.0, roughnessFactor=0.65))]
    gl.meshes = [Mesh(name="garment", primitives=[Primitive(attributes=Attributes(POSITION=p, NORMAL=n, TEXCOORD_0=t0, TEXCOORD_1=t1, _WELD=w), indices=i, material=0)])]
    gl.nodes = [Node(mesh=0, name="garment")]
    gl.scenes = [Scene(nodes=[0])]
    gl.scene = 0
    gl.set_binary_blob(bytes(blob))
    gl.save(str(out / "garment-drape.glb"))
    print("glb bytes", (out / "garment-drape.glb").stat().st_size)

    sk = sketch_image(vt, ft)
    sk.save(out / "garment-sketch.webp", quality=88, method=6)
    print("sketch bytes", (out / "garment-sketch.webp").stat().st_size)
    json.dump(dict(picks=picks, cm_per_uv=cm_per_uv, sheet_scale=sheet_scale, nsplit=nsplit, nweld=nweld), open(out / "bake.json", "w"))


if __name__ == "__main__":
    main()
