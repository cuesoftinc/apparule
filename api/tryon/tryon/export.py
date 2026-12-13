"""Write a body and its garments as one .glb (glTF 2.0, y up, metres, facing +z)."""

from __future__ import annotations

import io
import json
from pathlib import Path

import numpy as np
from pygltflib import (
    ARRAY_BUFFER,
    ELEMENT_ARRAY_BUFFER,
    GLTF2,
    Accessor,
    Asset,
    Attributes,
    Buffer,
    BufferView,
    Material,
    Mesh,
    Node,
    NormalMaterialTexture,
    OcclusionTextureInfo,
    PbrMetallicRoughness,
    Primitive,
    Sampler,
    Scene,
    Texture,
    TextureInfo,
)
from pygltflib import (
    Image as GImage,
)

from .body import Body
from .materials import Fabric
from .mesh import GarmentMesh

FLOAT, UINT, UBYTE = 5126, 5125, 5121


def to_gltf(a: np.ndarray) -> np.ndarray:
    """Anny (x left, y back, z up, cm) to glTF (x left, y up, z front, m)."""
    return np.stack([a[:, 0], a[:, 2], -a[:, 1]], axis=1) / 100.0


def _dir(a: np.ndarray) -> np.ndarray:
    return np.stack([a[:, 0], a[:, 2], -a[:, 1]], axis=1)


class _Builder:
    def __init__(self) -> None:
        self.g = GLTF2(asset=Asset(version="2.0", generator="apparule tryon"))
        self.blob = bytearray()
        self.g.scenes = [Scene(nodes=[])]
        self.g.scene = 0
        self.g.samplers = [Sampler(magFilter=9729, minFilter=9987, wrapS=10497, wrapT=10497)]
        self.g.extensionsUsed = []

    def view(self, data: bytes, target: int | None = None) -> int:
        while len(self.blob) % 4:
            self.blob.append(0)
        self.g.bufferViews.append(BufferView(buffer=0, byteOffset=len(self.blob), byteLength=len(data), target=target))
        self.blob += data
        return len(self.g.bufferViews) - 1

    def accessor(self, arr: np.ndarray, comp: int, typ: str, target: int, minmax: bool = False, normalized: bool = False) -> int:
        bv = self.view(arr.tobytes(), target)
        acc = Accessor(bufferView=bv, componentType=comp, count=len(arr), type=typ, normalized=normalized or None)
        if minmax:
            acc.min, acc.max = arr.min(0).tolist(), arr.max(0).tolist()
        self.g.accessors.append(acc)
        return len(self.g.accessors) - 1

    def image(self, im, fmt: str) -> int:
        buf = io.BytesIO()
        im.save(buf, format=fmt, quality=92) if fmt == "JPEG" else im.save(buf, format=fmt, optimize=False)
        bv = self.view(buf.getvalue())
        self.g.images.append(GImage(bufferView=bv, mimeType="image/jpeg" if fmt == "JPEG" else "image/png"))
        self.g.textures.append(Texture(source=len(self.g.images) - 1, sampler=0))
        return len(self.g.textures) - 1

    def fabric_material(self, f: Fabric) -> int:
        base, nrm, orm = self.image(f.base_color, "JPEG"), self.image(f.normal, "PNG"), self.image(f.orm, "PNG")
        m = Material(
            name=f.name,
            pbrMetallicRoughness=PbrMetallicRoughness(
                baseColorTexture=TextureInfo(index=base),
                metallicRoughnessTexture=TextureInfo(index=orm),
                metallicFactor=0.0,
                roughnessFactor=1.0,
            ),
            normalTexture=NormalMaterialTexture(index=nrm, scale=1.0),
            occlusionTexture=OcclusionTextureInfo(index=orm, strength=0.8),
            doubleSided=True,
            extensions={"KHR_materials_sheen": {"sheenColorFactor": list(f.sheen_color), "sheenRoughnessFactor": f.sheen_roughness}},
            extras={"licences": f.licences, "tile_cm": f.tile_cm},
        )
        self.g.materials.append(m)
        if "KHR_materials_sheen" not in self.g.extensionsUsed:
            self.g.extensionsUsed.append("KHR_materials_sheen")
        return len(self.g.materials) - 1

    def skin_material(self, rgb: tuple[float, float, float]) -> int:
        self.g.materials.append(
            Material(
                name="skin",
                pbrMetallicRoughness=PbrMetallicRoughness(baseColorFactor=[*rgb, 1.0], metallicFactor=0.0, roughnessFactor=0.55),
            )
        )
        return len(self.g.materials) - 1

    def mesh(self, name: str, pos, nrm, uv, idx, material: int, colours=None) -> None:
        attrs = Attributes(
            POSITION=self.accessor(pos.astype(np.float32), FLOAT, "VEC3", ARRAY_BUFFER, True),
            NORMAL=self.accessor(nrm.astype(np.float32), FLOAT, "VEC3", ARRAY_BUFFER),
        )
        if uv is not None:
            attrs.TEXCOORD_0 = self.accessor(uv.astype(np.float32), FLOAT, "VEC2", ARRAY_BUFFER)
        if colours is not None:
            attrs.COLOR_0 = self.accessor(np.ascontiguousarray(colours, dtype=np.uint8), UBYTE, "VEC4", ARRAY_BUFFER, normalized=True)
        ia = self.accessor(idx.astype(np.uint32).reshape(-1), UINT, "SCALAR", ELEMENT_ARRAY_BUFFER)
        self.g.meshes.append(Mesh(name=name, primitives=[Primitive(attributes=attrs, indices=ia, material=material)]))
        self.g.nodes.append(Node(name=name, mesh=len(self.g.meshes) - 1))
        self.g.scenes[0].nodes.append(len(self.g.nodes) - 1)

    def save(self, path: Path) -> None:
        self.g.buffers = [Buffer(byteLength=len(self.blob))]
        self.g.set_binary_blob(bytes(self.blob))
        self.g.save_binary(str(path))


def _add_garments(b: _Builder, garments: list[tuple[str, GarmentMesh, dict[str, Fabric]]], floor_cm: float = 0.0) -> int:
    """One mesh per garment part, UVs in fabric tiles; `floor_cm` is subtracted from the height. Returns the triangle count."""
    n_tri = 0
    mats: dict[str, int] = {}
    for gname, mesh, fabrics in garments:
        nrm = _dir(mesh.normals())
        pos = to_gltf(mesh.vertices - np.array([0.0, 0.0, floor_cm]))
        for pi, part in enumerate(mesh.part_names):
            f = fabrics[part]
            if f.name not in mats:
                mats[f.name] = b.fabric_material(f)
            sel = mesh.face_part == pi
            faces = mesh.faces[sel]
            used, inv = np.unique(faces, return_inverse=True)
            uv = mesh.print_uv[used] / f.tile_cm
            b.mesh(f"{gname}_{part}", pos[used], nrm[used], uv, inv.reshape(-1, 3), mats[f.name])
            n_tri += len(faces)
    return n_tri


def export_glb(
    path: Path,
    body: Body,
    skin_rgb: tuple[float, float, float],
    garments: list[tuple[str, GarmentMesh, dict[str, Fabric]]],
    meta: dict | None = None,
) -> dict:
    """Body plus garments. `fabrics` maps a part name to its Fabric. Returns size and counts."""
    b = _Builder()
    b.mesh("body", to_gltf(body.vertices), _dir(body.normals()), None, body.faces, b.skin_material(skin_rgb))
    n_tri = len(body.faces) + _add_garments(b, garments)
    b.g.asset.extras = {"meta": json.dumps(meta or {})}
    b.save(path)
    return {"bytes": path.stat().st_size, "triangles": n_tri, "materials": len(b.g.materials)}


def export_garments_glb(path: Path, garments: list[tuple[str, GarmentMesh, dict[str, Fabric]]], floor_cm: float = 0.0, meta: dict | None = None) -> dict:
    """The garments alone, for a scene that brings its own body; `floor_cm` moves the floor to height 0."""
    b = _Builder()
    n_tri = _add_garments(b, garments, floor_cm)
    b.g.asset.extras = {"meta": json.dumps(meta or {})}
    b.save(path)
    return {"bytes": path.stat().st_size, "triangles": n_tri, "materials": len(b.g.materials)}
