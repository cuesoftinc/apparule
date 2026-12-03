"""Decodes one clip in a child process the parent can kill on a deadline.

Run as `python -I decode_worker.py <clip> <container> <result.npz> <limits json>`;
it imports nothing from the service (isolated mode), only PyAV and numpy.
It prints one JSON line on stdout: {"ok": true, ...} or {"ok": false, "error": <code>,
"message": ...}. Nothing the header says is believed: the frame count must be
known and equal to the frames that decode, the length and the frame spacing
come from the presentation timestamps of the decoded frames, and the clip is
read once, keeping a bounded set of candidate frames for sampling by time.
"""

import json
import statistics
import sys

import numpy as np

# Ceiling on the frame rate a clip may claim; a median spacing under 1/MAX_FPS
# is refused, so a lying clock cannot shrink the length.
MAX_FPS = 120.0
EDGE = 2048


class Refused(Exception):
    def __init__(self, error: str, message: str):
        super().__init__(message)
        self.error, self.message = error, message


def unreadable(message: str) -> Refused:
    return Refused("unreadable", message)


def _fit(frame) -> np.ndarray:
    scale = EDGE / max(frame.width, frame.height)
    if scale >= 1:
        return frame.to_ndarray(format="rgb24")
    size = {"width": max(1, round(frame.width * scale)), "height": max(1, round(frame.height * scale))}
    return frame.reformat(format="rgb24", interpolation="AREA", **size).to_ndarray()


class Candidates:
    """The frames kept for sampling, bounded to 2 x `limit`.

    One frame per `spacing` seconds, the first to land in each slice; when more
    than 2 x `limit` are held the spacing doubles and every other slice is
    dropped, so memory stays flat however long the clip and the whole length
    stays covered."""

    def __init__(self, first_spacing: float, limit: int):
        self.spacing, self.limit = first_spacing, limit
        self.kept: list[tuple[float, int, np.ndarray]] = []  # (seconds from start, slice, rgb)
        self.last_slice = -1

    def wants(self, at: float) -> bool:
        return int(at / self.spacing) > self.last_slice

    def add(self, at: float, rgb: np.ndarray) -> None:
        index = int(at / self.spacing)
        self.kept.append((at, index, rgb))
        self.last_slice = index
        while len(self.kept) > 2 * self.limit:
            self.spacing *= 2
            thinned, seen = [], set()
            for item in self.kept:
                slot = int(item[0] / self.spacing)
                if slot not in seen:
                    seen.add(slot)
                    thinned.append((item[0], slot, item[2]))
            self.kept = thinned
            self.last_slice = self.kept[-1][1]

    def pick(self, seconds: float, frames: int, sample_fps: float) -> list[np.ndarray]:
        """The kept frames nearest the middle of each of `count` equal slices of the clip."""
        count = min(max(1, int(seconds * sample_fps)), self.limit, frames, len(self.kept))
        chosen = set()
        for i in range(count):
            target = (i + 0.5) * seconds / count
            chosen.add(min(range(len(self.kept)), key=lambda k: abs(self.kept[k][0] - target)))
        return [self.kept[k][2] for k in sorted(chosen)]


def open_options(limits: dict) -> dict:
    """What FFmpeg may do with the file: open only local files (no network, no
    other protocol), follow no external data references, stop at the first
    decode error, and refuse a frame far past the pixel limit whatever the
    header says (the exact limit is checked on the header, then on each frame)."""
    return {
        "protocol_whitelist": "file",
        "enable_drefs": "0",
        "err_detect": "explode",
        "max_pixels": str(4 * limits["max_pixels"]),
    }


def scan(path: str, container: str, limits: dict) -> tuple[list[np.ndarray], dict]:
    import av  # here, not at import, so the sampling logic loads without PyAV

    try:
        clip = av.open(path, format=container, options=open_options(limits))
    except av.error.FFmpegError as exc:
        raise unreadable(f"video does not open: {exc}") from exc
    try:
        return _decode(clip, path, limits)
    except av.error.FFmpegError as exc:
        raise unreadable(f"video does not decode: {exc}") from exc
    finally:
        clip.close()


def _decode(clip, path: str, limits: dict) -> tuple[list[np.ndarray], dict]:
    if len(clip.streams) != 1 or len(clip.streams.video) != 1:
        raise unreadable("video must hold exactly one video stream and nothing else")
    stream = clip.streams.video[0]
    claimed = stream.frames
    if claimed <= 0:
        raise unreadable("video does not say how many frames it holds")
    width, height = stream.codec_context.width, stream.codec_context.height
    if width <= 0 or height <= 0:
        raise unreadable("video has no frame size")
    if width * height > limits["max_pixels"]:
        raise Refused("too_many_pixels", f"frames are {width}x{height}")
    if claimed > limits["max_seconds"] * MAX_FPS:
        raise Refused("too_long", "video claims more frames than the length limit allows")
    file_size = _file_size(path)

    candidates = Candidates(1.0 / limits["sample_fps"], limits["max_frames"])
    times: list[float] = []
    decoded_pixels, end_of_data, first = 0, 0, 0.0
    for packet in clip.demux(stream):
        if packet.size and packet.pos is not None and packet.pos >= 0:
            if packet.pos + packet.size > file_size:
                raise unreadable("a packet runs past the end of the file")
            end_of_data = max(end_of_data, packet.pos + packet.size)
        for frame in packet.decode():
            if (frame.width, frame.height) != (width, height):
                raise unreadable("video frame size changes")
            if frame.time is None:
                raise unreadable("a video frame has no timestamp")
            decoded_pixels += frame.width * frame.height
            if decoded_pixels > limits["max_decoded_pixels"]:
                raise Refused("decode_budget", "video holds more pixels than the decode budget")
            if not times:
                first = frame.time
            times.append(frame.time)
            at = frame.time - first
            if at > limits["max_seconds"]:
                raise Refused("too_long", f"video is longer than {limits['max_seconds']} s")
            if len(times) > claimed:
                raise unreadable("video holds more frames than it says")
            if candidates.wants(at):
                candidates.add(at, _fit(frame))

    if len(times) != claimed:
        raise unreadable(f"video says {claimed} frames and {len(times)} decode")
    if end_of_data == 0 and claimed > 0:
        raise unreadable("video packets have no position")

    seconds = measure(times, limits)
    frames = candidates.pick(seconds, len(times), limits["sample_fps"])
    return frames, {"frames": len(times), "seconds": seconds, "end_of_data": end_of_data}


def measure(times: list[float], limits: dict) -> float:
    """The clip's length from its frames' presentation times (seconds), after
    checking that they increase at a steady rate: the span plus one frame."""
    gaps = [b - a for a, b in zip(times, times[1:], strict=False)]
    if any(gap <= 0 for gap in gaps):
        raise unreadable("video frame timestamps do not increase")
    if not gaps:
        return 1.0 / MAX_FPS
    middle = statistics.median(gaps)
    if middle < 1.0 / MAX_FPS:
        raise unreadable("video frame rate is implausibly high")
    if any(abs(gap - middle) > limits["fps_jitter"] * middle for gap in gaps):
        raise unreadable("video frame spacing is not constant")
    seconds = times[-1] - times[0] + middle
    if seconds > limits["max_seconds"]:
        raise Refused("too_long", f"video is longer than {limits['max_seconds']} s")
    return seconds


def _file_size(path: str) -> int:
    with open(path, "rb") as handle:
        return handle.seek(0, 2)


def main(argv: list[str]) -> int:
    path, container, out, raw = argv
    try:
        frames, facts = scan(path, container, json.loads(raw))
        np.savez(out, frames=np.stack(frames))
        print(json.dumps({"ok": True, **facts, "sampled": len(frames)}))
    except Refused as exc:
        print(json.dumps({"ok": False, "error": exc.error, "message": exc.message}))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
