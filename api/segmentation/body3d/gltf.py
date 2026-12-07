"""Minimal glTF 2.0 binary (.glb) writer: meshes, PBR materials, embedded images.

Only what the body export needs. Every extension used is listed in
`extensionsUsed` and none is required, so a viewer without one still loads the file.
"""

from __future__ import annotations

import json
import struct
from pathlib import Path
from typing import Any

import numpy as np

FLOAT = 5126
UNSIGNED_BYTE = 5121
UNSIGNED_SHORT = 5123
UNSIGNED_INT = 5125
ARRAY_BUFFER = 34962
ELEMENT_ARRAY_BUFFER = 34963

MODE_POINTS = 0
MODE_LINES = 1
MODE_TRIANGLES = 4

_TYPES = {1: "SCALAR", 2: "VEC2", 3: "VEC3", 4: "VEC4"}


class GltfBuilder:
    def __init__(self, generator: str = "apparule body3d") -> None:
        self.generator = generator
        self._bin = bytearray()
        self.buffer_views: list[dict[str, Any]] = []
        self.accessors: list[dict[str, Any]] = []
        self.images: list[dict[str, Any]] = []
        self.textures: list[dict[str, Any]] = []
        self.materials: list[dict[str, Any]] = []
        self.meshes: list[dict[str, Any]] = []
        self.nodes: list[dict[str, Any]] = []
        self.extensions_used: set[str] = set()
        self.asset_extras: dict[str, Any] = {}
        self._samplers = [{"magFilter": 9729, "minFilter": 9987, "wrapS": 10497, "wrapT": 10497}]

    def _view(self, data: bytes, target: int | None = None) -> int:
        while len(self._bin) % 4:
            self._bin.append(0)
        view: dict[str, Any] = {"buffer": 0, "byteOffset": len(self._bin), "byteLength": len(data)}
        if target:
            view["target"] = target
        self._bin.extend(data)
        self.buffer_views.append(view)
        return len(self.buffer_views) - 1

    def add_accessor(self, array: np.ndarray, target: int | None = None, bounds: bool = False) -> int:
        array = np.ascontiguousarray(array)
        if array.dtype == np.float64:
            array = array.astype(np.float32)
        if array.dtype == np.int64:
            array = array.astype(np.uint32)
        if array.dtype not in (np.float32, np.uint32, np.uint16, np.uint8):
            raise ValueError(f"unsupported accessor dtype {array.dtype}")
        comps = 1 if array.ndim == 1 else array.shape[1]
        component = {np.dtype(np.float32): FLOAT, np.dtype(np.uint32): UNSIGNED_INT, np.dtype(np.uint16): UNSIGNED_SHORT, np.dtype(np.uint8): UNSIGNED_BYTE}[array.dtype]
        accessor: dict[str, Any] = {"bufferView": self._view(array.tobytes(), target), "componentType": component, "count": int(array.shape[0]), "type": _TYPES[comps]}
        if array.dtype == np.uint8:
            if comps != 4:
                raise ValueError("uint8 vertex attributes must be 4 components so each element stays 4-byte aligned")
            accessor["normalized"] = True
        if bounds:
            accessor["min"] = [float(x) for x in array.min(axis=0)]
            accessor["max"] = [float(x) for x in array.max(axis=0)]
        self.accessors.append(accessor)
        return len(self.accessors) - 1

    def add_image(self, data: bytes, mime: str, name: str) -> int:
        self.images.append({"bufferView": self._view(data), "mimeType": mime, "name": name})
        return len(self.images) - 1

    def add_texture(self, image: int, repeat: bool = True) -> int:
        sampler = 0 if repeat else self._clamp_sampler()
        self.textures.append({"source": image, "sampler": sampler})
        return len(self.textures) - 1

    def _clamp_sampler(self) -> int:
        clamp = {"magFilter": 9729, "minFilter": 9987, "wrapS": 33071, "wrapT": 33071}
        if clamp not in self._samplers:
            self._samplers.append(clamp)
        return self._samplers.index(clamp)

    def add_material(self, material: dict[str, Any]) -> int:
        for name in material.get("extensions", {}):
            self.extensions_used.add(name)
        self.materials.append(material)
        return len(self.materials) - 1

    def add_mesh(self, name: str, primitives: list[dict[str, Any]]) -> int:
        built = []
        for prim in primitives:
            attributes = {}
            for key, array in prim["attributes"].items():
                attributes[key] = self.add_accessor(array, ARRAY_BUFFER, bounds=key == "POSITION")
            indices = np.asarray(prim["indices"]).reshape(-1)
            indices = indices.astype(np.uint16 if indices.size and indices.max() < 65535 else np.uint32)
            entry: dict[str, Any] = {"attributes": attributes, "indices": self.add_accessor(indices, ELEMENT_ARRAY_BUFFER), "mode": prim.get("mode", MODE_TRIANGLES)}
            if prim.get("material") is not None:
                entry["material"] = prim["material"]
            if prim.get("extras"):
                entry["extras"] = prim["extras"]
            built.append(entry)
        self.meshes.append({"name": name, "primitives": built})
        return len(self.meshes) - 1

    def add_node(self, name: str, mesh: int | None = None, children: list[int] | None = None, extras: dict[str, Any] | None = None) -> int:
        node: dict[str, Any] = {"name": name}
        if mesh is not None:
            node["mesh"] = mesh
        if children:
            node["children"] = children
        if extras:
            node["extras"] = extras
        self.nodes.append(node)
        return len(self.nodes) - 1

    def to_glb(self, scene_nodes: list[int], scene_extras: dict[str, Any] | None = None) -> bytes:
        asset: dict[str, Any] = {"version": "2.0", "generator": self.generator}
        if self.asset_extras:
            asset["extras"] = self.asset_extras
        doc: dict[str, Any] = {
            "asset": asset,
            "scene": 0,
            "scenes": [{"nodes": scene_nodes, **({"extras": scene_extras} if scene_extras else {})}],
            "nodes": self.nodes,
            "meshes": self.meshes,
            "materials": self.materials,
            "accessors": self.accessors,
            "bufferViews": self.buffer_views,
            "buffers": [{"byteLength": len(self._bin)}],
        }
        if self.images:
            doc["images"] = self.images
            doc["textures"] = self.textures
            doc["samplers"] = self._samplers
        if self.extensions_used:
            doc["extensionsUsed"] = sorted(self.extensions_used)
        json_bytes = json.dumps(doc, separators=(",", ":")).encode("utf-8")
        json_bytes += b" " * (-len(json_bytes) % 4)
        bin_bytes = bytes(self._bin) + b"\x00" * (-len(self._bin) % 4)
        total = 12 + 8 + len(json_bytes) + 8 + len(bin_bytes)
        return b"".join(
            [
                struct.pack("<4sII", b"glTF", 2, total),
                struct.pack("<I4s", len(json_bytes), b"JSON"),
                json_bytes,
                struct.pack("<I4s", len(bin_bytes), b"BIN\x00"),
                bin_bytes,
            ]
        )

    def write(self, path: str | Path, scene_nodes: list[int], scene_extras: dict[str, Any] | None = None) -> Path:
        path = Path(path)
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(self.to_glb(scene_nodes, scene_extras))
        return path


def read_glb(path: str | Path) -> tuple[dict[str, Any], bytes]:
    """Return (json document, binary chunk) of a .glb; used by tests and tools."""
    data = Path(path).read_bytes()
    magic, version, length = struct.unpack_from("<4sII", data, 0)
    if magic != b"glTF" or version != 2 or length != len(data):
        raise ValueError("not a glTF 2.0 binary")
    offset = 12
    doc: dict[str, Any] = {}
    binary = b""
    while offset < len(data):
        size, kind = struct.unpack_from("<I4s", data, offset)
        chunk = data[offset + 8 : offset + 8 + size]
        if kind == b"JSON":
            doc = json.loads(chunk)
        elif kind == b"BIN\x00":
            binary = chunk
        offset += 8 + size
    return doc, binary
