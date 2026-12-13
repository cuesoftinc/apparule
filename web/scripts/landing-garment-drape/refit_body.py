"""Refit the baked landing gown to the current chosen body: push every garment vertex that the body now covers out to its surface.

usage: refit_body.py MODELS_DIR OUT_DIR   (public/landing/models; needs numpy, trimesh, rtree, pygltflib)
Reads garment-drape.glb and garment-motion.bin (draped on the body before the F1 head and its blended neck and shoulders) and chosen.glb;
writes both garment files to OUT_DIR with each keyframe's vertices moved clear of the current body (margin MARGIN), the displacement
smoothed over the cloth so no vertex stands alone, then the settled frame written into the glb with its normals.
"""
import struct, sys
from pathlib import Path
import numpy as np
import trimesh
from pygltflib import GLTF2

MARGIN = 0.004  # cloth floats this far (m) off the skin
Y_FROM = 1.15  # only the bodice reaches the shoulders
SMOOTH = 8

models, out = Path(sys.argv[1]), Path(sys.argv[2])
out.mkdir(parents=True, exist_ok=True)


def accessor(g, blob, i):
    a = g.accessors[i]
    bv = g.bufferViews[a.bufferView]
    off = (bv.byteOffset or 0) + (a.byteOffset or 0)
    ct = {5126: np.float32, 5123: np.uint16, 5125: np.uint32}[a.componentType]
    n = {"VEC3": 3, "VEC2": 2, "SCALAR": 1}[a.type]
    return np.frombuffer(blob, dtype=ct, count=a.count * n, offset=off).reshape(a.count, n)


# the body the cloth must clear: the skin and the head's skin
b = GLTF2().load_binary(str(models / "chosen.glb"))
bb = b.binary_blob()
parts = []
for mesh in b.meshes:
    if mesh.name != "body":
        continue
    for p in mesh.primitives:
        v = accessor(b, bb, p.attributes.POSITION).astype(np.float64)
        f = accessor(b, bb, p.indices).reshape(-1, 3).astype(np.int64)
        parts.append((v, f))
verts = np.concatenate([v for v, _ in parts])
faces, base = [], 0
for v, f in parts:
    faces.append(f + base)
    base += len(v)
body = trimesh.Trimesh(verts, np.concatenate(faces), process=False)
print("body", len(body.vertices), "watertight", body.is_watertight)
# the head and the body are two shells; contains() needs each closed, so test inside by ray parity per shell
shells = [trimesh.Trimesh(v, f, process=False) for v, f in parts]

g = GLTF2().load_binary(str(models / "garment-drape.glb"))
gb = g.binary_blob()
prim = g.meshes[0].primitives[0]
idx = accessor(g, gb, prim.indices).reshape(-1, 3).astype(np.int64)
weld = accessor(g, gb, prim.attributes._WELD).reshape(-1).astype(np.int64)

raw = (models / "garment-motion.bin").read_bytes()
magic, count, nv, step, ox, oy, oz = struct.unpack("<IIIffff", raw[:28])
origin = np.array([ox, oy, oz], np.float32)
frames = np.frombuffer(raw, dtype=np.int16, offset=28).reshape(count, nv, 3).astype(np.float64) * step + origin

# adjacency over welded vertices
w = int(weld.max()) + 1
edges = np.concatenate([idx[:, [0, 1]], idx[:, [1, 2]], idx[:, [2, 0]]])
we = np.unique(np.sort(weld[edges], axis=1), axis=0)
we = we[we[:, 0] != we[:, 1]]
deg = np.zeros(w)
np.add.at(deg, we[:, 0], 1)
np.add.at(deg, we[:, 1], 1)


def smooth_welded(d_w, mask_w):
    """Average the displacement over neighbours; vertices already moved keep at least their own push."""
    d = d_w.copy()
    for _ in range(SMOOTH):
        acc = np.zeros_like(d)
        np.add.at(acc, we[:, 0], d[we[:, 1]])
        np.add.at(acc, we[:, 1], d[we[:, 0]])
        avg = acc / np.maximum(deg, 1)[:, None]
        d = np.where(mask_w[:, None], d, 0.5 * d + 0.5 * avg)
    return d


def clear_of_body(P):
    """Move each point inside or within MARGIN of the body to MARGIN outside its surface."""
    P = P.copy()
    sel = np.where(P[:, 1] > Y_FROM)[0]
    pts = P[sel]
    inside = np.zeros(len(pts), bool)
    for s in shells:
        inside |= s.contains(pts)
    closest, dist, tri = trimesh.proximity.closest_point(body, pts)
    near = dist < MARGIN
    hit = inside | near
    if not hit.any():
        return P, 0
    bary = trimesh.triangles.points_to_barycentric(body.triangles[tri[hit]], closest[hit])
    nrm = (body.vertex_normals[body.faces[tri[hit]]] * bary[:, :, None]).sum(1)
    nrm /= np.linalg.norm(nrm, axis=1, keepdims=True)
    target = closest[hit] + nrm * MARGIN
    d = np.zeros_like(P)
    d[sel[hit]] = target - pts[hit]
    # welded copies of one point move together, then the push spreads to the cloth round it
    dw = np.zeros((w, 3))
    mw = np.zeros(w, bool)
    cnt = np.zeros(w)
    np.add.at(dw, weld, d)
    np.add.at(cnt, weld, 1)
    np.add.at(mw, weld[sel[hit]], True)
    dw = dw / np.maximum(cnt, 1)[:, None]
    dw = smooth_welded(dw, mw)
    P2 = P + dw[weld]
    return P2, int(hit.sum())


fixed = frames.copy()
for k in range(1, count):
    P, n = clear_of_body(frames[k])
    # one more pass: the smoothing can leave a neighbour inside
    P, n2 = clear_of_body(P)
    fixed[k] = P
    print("frame", k, "moved", n, "then", n2, "max push mm", round(float(np.abs(P - frames[k]).max() * 1000), 1))

# motion file: same header and origin, requantised
q = np.rint((fixed - origin) / step)
assert np.abs(q).max() < 32767, "motion left int16"
(out / "garment-motion.bin").write_bytes(raw[:28] + q.astype(np.int16).tobytes())

# glb: the settled frame and its welded normals
final = fixed[count - 1].astype(np.float32)
fn = np.cross(final[idx[:, 1]] - final[idx[:, 0]], final[idx[:, 2]] - final[idx[:, 0]])
acc = np.zeros((w, 3))
for c in range(3):
    np.add.at(acc, weld[idx[:, c]], fn)
normals = (acc / np.maximum(np.linalg.norm(acc, axis=1, keepdims=True), 1e-12))[weld].astype(np.float32)


def put(i, arr):
    a = g.accessors[i]
    bv = g.bufferViews[a.bufferView]
    off = (bv.byteOffset or 0) + (a.byteOffset or 0)
    raw_arr = arr.astype(np.float32).tobytes()
    gb_mut[off : off + len(raw_arr)] = raw_arr


gb_mut = bytearray(gb)
put(prim.attributes.POSITION, final)
put(prim.attributes.NORMAL, normals)
pa = g.accessors[prim.attributes.POSITION]
pa.min = [float(x) for x in final.min(0)]
pa.max = [float(x) for x in final.max(0)]
g.set_binary_blob(bytes(gb_mut))
g.save_binary(str(out / "garment-drape.glb"))
print("wrote", out)
