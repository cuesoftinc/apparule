"""Writes an H.264 MP4 whose header names one frame size and whose later data carries another.

Run in its own interpreter (`python make_h264_lie.py out.mp4 HEADER_WxH INBAND_WxH`):
PyAV and OpenCV bundle the same FFmpeg libraries and must not share a process.

The clip has two frames. The sample description (avcC) and the first frame are
the header size's. The second frame is an IDR picture that opens with its own
in-band SPS and PPS for the other size, so a decoder that follows the stream
allocates frames the header never mentioned, after the header has been read
and trusted.
"""

import struct
import sys

import av
import numpy as np

CONTAINERS = {b"moov", b"trak", b"mdia", b"minf", b"stbl", b"dinf", b"edts"}


def size_of(text: str) -> tuple[int, int]:
    w, h = text.split("x")
    return int(w), int(h)


def annexb_nals(data: bytes) -> list[bytes]:
    starts, i = [], 0
    while (i := data.find(b"\x00\x00\x01", i)) != -1:
        starts.append(i + 3)
        i += 3
    ends = [s - 3 for s in starts[1:]] + [len(data)]
    return [data[s:e] for s, e in zip(starts, ends, strict=True)]


def length_prefixed(annexb: bytes) -> bytes:
    return b"".join(struct.pack(">I", len(nal)) + nal for nal in annexb_nals(annexb))


def encode(path: str, width: int, height: int, frames: int, container: str) -> list[bytes]:
    out = av.open(path, "w", format=container)
    stream = out.add_stream("libx264", rate=10)
    stream.width, stream.height, stream.pix_fmt = width, height, "yuv420p"
    stream.codec_context.options = {"preset": "ultrafast", "bf": "0", "x264-params": "keyint=1:repeat-headers=1"}
    packets = []
    for n in range(frames):
        frame = av.VideoFrame.from_ndarray(np.full((height, width, 3), 100 + 40 * n, np.uint8), format="rgb24")
        for packet in stream.encode(frame):
            packets.append(bytes(packet))
            out.mux(packet)
    for packet in stream.encode():
        packets.append(bytes(packet))
        out.mux(packet)
    out.close()
    return packets


def boxes(data: bytes) -> list[list]:
    """[type, payload] for a leaf, [type, [children]] for a container."""
    out, at = [], 0
    while at < len(data):
        size, kind = struct.unpack_from(">I4s", data, at)
        payload = data[at + 8 : at + size]
        out.append([kind, boxes(payload) if kind in CONTAINERS else payload])
        at += size
    return out


def pack(items: list[list]) -> bytes:
    out = b""
    for kind, body in items:
        payload = pack(body) if isinstance(body, list) else body
        out += struct.pack(">I4s", 8 + len(payload), kind) + payload
    return out


def find(items: list[list], kind: bytes) -> list:
    for item in items:
        if item[0] == kind:
            return item
        if isinstance(item[1], list) and (found := find(item[1], kind)):
            return found
    return []


def main(out_path: str, header: tuple[int, int], inband: tuple[int, int]) -> None:
    small = encode(out_path + ".small.mp4", *header, 2, "mp4")
    big = encode(out_path + ".big.h264", *inband, 1, "h264")
    samples = [length_prefixed(small[0]), length_prefixed(big[0])]
    top = boxes(open(out_path + ".small.mp4", "rb").read())
    ftyp_size = len(pack([top[0]]))
    find(top, b"mdat")[1] = b"".join(samples)
    find(top, b"stsz")[1] = struct.pack(">III", 0, 0, len(samples)) + b"".join(struct.pack(">I", len(s)) for s in samples)
    find(top, b"stsc")[1] = struct.pack(">IIIII", 0, 1, 1, len(samples), 1)
    find(top, b"stco")[1] = struct.pack(">III", 0, 1, ftyp_size + 8)  # the media data follows ftyp, after its own box header
    order = {b"ftyp": 0, b"mdat": 1, b"moov": 2}
    kept = sorted((item for item in top if item[0] in order), key=lambda item: order[item[0]])
    with open(out_path, "wb") as handle:
        handle.write(pack(kept))


if __name__ == "__main__":
    main(sys.argv[1], size_of(sys.argv[2]), size_of(sys.argv[3]))
