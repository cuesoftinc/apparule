"""Packs the runway walker for the Runway Walk scene: candidate B (Microsoft Rocketbox
Business_Female_01, MIT) with her catwalk and her simulated skirt, as one .glb.

usage: pack_walker.py <bake dir> <out.glb>

The bake dir holds the walker bake: `model.glb` (her rig, head, hands, hair with a low bun,
heels, bodice and sleeves, and the Rocketbox clips), `clips.json` (root motion per clip) and
`skirt.bin` / `skirt.json` (the Blender cloth bake of her skirt, per clip, in her ground frame).
Only the walk loop is kept: the scene scrubs it with the scroll. The loop is closed with its
first key one frame after its last, so a player wrapping it never holds or jumps. The skirt's
walk frames, triangles and print coordinates go into the same file as buffer views, named in
the root's `extras.apparule_walker`, with the stride the feet are planted on.
"""

import json
import struct
import sys
from pathlib import Path

import numpy as np

SRC, OUT = Path(sys.argv[1]), Path(sys.argv[2])
CLIP = "WALK"

raw = (SRC / "model.glb").read_bytes()
magic, version, _ = struct.unpack_from("<III", raw, 0)
assert magic == 0x46546C67 and version == 2, "not a glb 2.0"
json_len, json_type = struct.unpack_from("<II", raw, 12)
assert json_type == 0x4E4F534A
gltf = json.loads(raw[20 : 20 + json_len])
bin_off = 20 + json_len
bin_len, bin_type = struct.unpack_from("<II", raw, bin_off)
assert bin_type == 0x004E4942
blob = raw[bin_off + 8 : bin_off + 8 + bin_len]

clips = json.loads((SRC / "clips.json").read_text())
skirt_meta = json.loads((SRC / "skirt.json").read_text())
skirt_raw = (SRC / "skirt.bin").read_bytes()
fps = clips["fps"]
frames = clips["clips"][CLIP]["frames"]

COMPONENTS = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}
DTYPE = {5126: np.float32, 5123: np.uint16, 5125: np.uint32, 5121: np.uint8, 5122: np.int16}


def view_bytes(index):
    v = gltf["bufferViews"][index]
    start = v.get("byteOffset", 0)
    return blob[start : start + v["byteLength"]]


def accessor_array(index):
    a = gltf["accessors"][index]
    assert "sparse" not in a and gltf["bufferViews"][a["bufferView"]].get("byteStride") is None
    data = view_bytes(a["bufferView"])
    n = COMPONENTS[a["type"]]
    arr = np.frombuffer(data, dtype=DTYPE[a["componentType"]], count=a["count"] * n, offset=a.get("byteOffset", 0))
    return arr.reshape(a["count"], n)


# new buffer views are appended as (bytes, target) and given indices after the kept ones
extra_views = []


def add_view(data, target=None):
    extra_views.append((bytes(data), target))
    return ("new", len(extra_views) - 1)


def add_accessor(array, kind, component=5126, minmax=False):
    arr = np.ascontiguousarray(array)
    acc = {"bufferView": add_view(arr.tobytes()), "componentType": component, "count": int(arr.shape[0]), "type": kind}
    if minmax:
        acc["min"] = [float(x) for x in arr.min(axis=0)]
        acc["max"] = [float(x) for x in arr.max(axis=0)]
    gltf["accessors"].append(acc)
    return len(gltf["accessors"]) - 1


# ---- the walk loop only, closed --------------------------------------------------------------
walk = next(a for a in gltf["animations"] if a["name"] == CLIP)
gltf["animations"] = [walk]
closed_inputs = {}
for sampler in walk["samplers"]:
    assert sampler.get("interpolation", "LINEAR") in ("LINEAR", "STEP")
    times = accessor_array(sampler["input"])[:, 0]
    assert times[0] == 0 and abs(times[-1] - (frames - 1) / fps) < 1e-4, "every channel spans the loop"
    if sampler["input"] not in closed_inputs:
        closed_inputs[sampler["input"]] = add_accessor(np.append(times, frames / fps).astype(np.float32)[:, None], "SCALAR", minmax=True)
    values = accessor_array(sampler["output"]).astype(np.float32)
    closed = np.concatenate([values, values[:1]], axis=0)
    kind = gltf["accessors"][sampler["output"]]["type"]
    sampler["input"] = closed_inputs[sampler["input"]]
    sampler["output"] = add_accessor(closed, kind)

# eyes open: the blink shapes rest at zero
for mesh in gltf["meshes"]:
    if "weights" in mesh:
        mesh["weights"] = [0.0] * len(mesh["weights"])

# ---- the skirt's walk frames -----------------------------------------------------------------
nv = skirt_meta["verts"]
walk_cloth = skirt_meta["clips"][CLIP]
assert walk_cloth["frames"] == frames and walk_cloth["step"] == 1
cloth = skirt_raw[walk_cloth["offset"] : walk_cloth["offset"] + frames * nv * 3 * 2]
index = skirt_raw[skirt_meta["index_offset"] : skirt_meta["index_offset"] + skirt_meta["index_count"] * 2]
uv = skirt_raw[skirt_meta["uv_offset"] : skirt_meta["uv_offset"] + nv * 2 * 4]
assert len(cloth) == frames * nv * 6 and len(uv) == nv * 8

height = max(gltf["accessors"][p["attributes"]["POSITION"]]["max"][1] for m in gltf["meshes"] for p in m["primitives"])
step = clips["walk_step"]
assert abs(step[0]) < 1e-6, "the walk goes straight ahead"
gltf.setdefault("extras", {})["apparule_walker"] = {
    "fps": fps,
    "frames": frames,
    "stepPerFrame": step[1],
    "height": round(height, 4),
    "skirt": {
        "verts": nv,
        "frames": frames,
        "lo": walk_cloth["lo"],
        "hi": walk_cloth["hi"],
        "positions": add_view(cloth),
        "index": add_view(index),
        "indexCount": skirt_meta["index_count"],
        "uv": add_view(uv),
    },
    "credits": [
        "Microsoft Rocketbox Business_Female_01 and the Rocketbox animation library (f_walk_extremefemale), MIT, Copyright (c) 2020 Microsoft",
        "Hair, gown and cloth simulation generated by this project",
    ],
}

# ---- repack the buffer with only what is still referenced --------------------------------------
used = set()
for a in gltf["accessors"]:
    if isinstance(a.get("bufferView"), int):
        used.add(a["bufferView"])
for img in gltf.get("images", []):
    if "bufferView" in img:
        used.add(img["bufferView"])
referenced = set()
for anim in gltf["animations"]:
    for s in anim["samplers"]:
        referenced.update((s["input"], s["output"]))
for mesh in gltf["meshes"]:
    for p in mesh["primitives"]:
        referenced.update(p["attributes"].values())
        if "indices" in p:
            referenced.add(p["indices"])
        for t in p.get("targets", []):
            referenced.update(t.values())
for skin in gltf.get("skins", []):
    if "inverseBindMatrices" in skin:
        referenced.add(skin["inverseBindMatrices"])
keep_acc = sorted(referenced)
acc_map = {old: new for new, old in enumerate(keep_acc)}
accessors = [gltf["accessors"][i] for i in keep_acc]
used = {a["bufferView"] for a in accessors if isinstance(a.get("bufferView"), int)}
used |= {img["bufferView"] for img in gltf.get("images", []) if "bufferView" in img}

out_views, chunks, offset = [], [], 0
view_map = {}


def put(data, src_view=None, target=None):
    global offset
    pad = (-offset) % 4
    if pad:
        chunks.append(b"\0" * pad)
        offset += pad
    view = {"buffer": 0, "byteOffset": offset, "byteLength": len(data)}
    if src_view is not None:
        for key in ("byteStride", "target"):
            if key in src_view:
                view[key] = src_view[key]
    elif target is not None:
        view["target"] = target
    chunks.append(data)
    offset += len(data)
    out_views.append(view)
    return len(out_views) - 1


for old in sorted(used):
    view_map[old] = put(view_bytes(old), gltf["bufferViews"][old])
new_map = {i: put(data, target=target) for i, (data, target) in enumerate(extra_views)}


def remap_view(ref):
    if isinstance(ref, tuple):
        return new_map[ref[1]]
    return view_map[ref]


for a in accessors:
    a["bufferView"] = remap_view(a["bufferView"])
for img in gltf.get("images", []):
    if "bufferView" in img:
        img["bufferView"] = remap_view(img["bufferView"])
skirt = gltf["extras"]["apparule_walker"]["skirt"]
for key in ("positions", "index", "uv"):
    skirt[key] = remap_view(skirt[key])
gltf["accessors"] = accessors
for anim in gltf["animations"]:
    for s in anim["samplers"]:
        s["input"], s["output"] = acc_map[s["input"]], acc_map[s["output"]]
for mesh in gltf["meshes"]:
    for p in mesh["primitives"]:
        p["attributes"] = {k: acc_map[v] for k, v in p["attributes"].items()}
        if "indices" in p:
            p["indices"] = acc_map[p["indices"]]
        if "targets" in p:
            p["targets"] = [{k: acc_map[v] for k, v in t.items()} for t in p["targets"]]
for skin in gltf.get("skins", []):
    if "inverseBindMatrices" in skin:
        skin["inverseBindMatrices"] = acc_map[skin["inverseBindMatrices"]]
gltf["bufferViews"] = out_views
body = b"".join(chunks)
body += b"\0" * ((-len(body)) % 4)
gltf["buffers"] = [{"byteLength": len(body)}]
gltf["asset"]["generator"] = "apparule pack_walker.py from " + gltf["asset"].get("generator", "")

text = json.dumps(gltf, separators=(",", ":")).encode()
text += b" " * ((-len(text)) % 4)
total = 12 + 8 + len(text) + 8 + len(body)
with open(OUT, "wb") as f:
    f.write(struct.pack("<III", 0x46546C67, 2, total))
    f.write(struct.pack("<II", len(text), 0x4E4F534A))
    f.write(text)
    f.write(struct.pack("<II", len(body), 0x004E4942))
    f.write(body)
print(f"wrote {OUT} {total} bytes, {len(accessors)} accessors, {len(out_views)} views, skirt {nv} verts x {frames} frames")
