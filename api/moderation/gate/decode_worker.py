"""Decodes one clip in a child process the parent can kill on a deadline.

Run as `python -I decode_worker.py <clip> <container> <result.npz> <limits json>`;
it imports nothing from the service (isolated mode), only PyAV and numpy.
It prints one JSON line on stdout: {"ok": true, ...} or {"ok": false, "error": <code>,
"message": ...}. Nothing the header says is believed: the frame count must be
known and equal to the frames that decode, the length and the frame spacing
come from the presentation timestamps of the decoded frames, and the clip is
read once, keeping a bounded set of candidate frames for sampling by time and
the frames where the picture cuts. The child holds no secret and may use no
more than `max_memory_bytes` of address space, so a frame size the header
never named cannot take the service down.
"""

import json
import random
import statistics
import sys

import numpy as np

# Ceiling on the frame rate a clip may claim; a median spacing under 1/MAX_FPS
# is refused, so a lying clock cannot shrink the length.
MAX_FPS = 120.0
EDGE = 2048
# A frame whose 16 x 16 grey thumbnail differs from the last frame's by more
# than this (mean of 0 to 255) is a cut; the biggest cuts are always scored.
THUMB, CUT = 16, 16.0
# Decoder threads: few and fixed, so the address space the child needs does not
# grow with the machine's cores (each thread reserves a stack and an arena).
DECODE_THREADS = 2
# At most a third of VIDEO_MAX_FRAMES more frames are scored, at the cuts.
CUT_SHARE = 3


class Refused(Exception):
    def __init__(self, error: str, message: str):
        super().__init__(message)
        self.error, self.message = error, message


def unreadable(message: str) -> Refused:
    return Refused("unreadable", message)


def confine(limits: dict) -> None:
    """Cap the child's address space. Where the platform cannot enforce one
    (macOS, development only) the pixel limits alone apply; anywhere else a
    limit that cannot be set stops the child, and the clip is refused."""
    cap = limits.get("max_memory_bytes", 0)
    if not cap:
        return
    import resource

    try:
        resource.setrlimit(resource.RLIMIT_AS, (cap, cap))
    except (ValueError, OSError):
        if sys.platform != "darwin":
            raise


def sample_phase(limits: dict) -> float:
    """Where the sampling grid starts, in seconds: random for every clip, so
    which frames are scored cannot be known in advance (`sample_phase`, 0 to
    1 of a slice, fixes it for tests)."""
    spacing = 1.0 / limits["sample_fps"]
    fraction = limits.get("sample_phase")
    return spacing * (random.random() if fraction is None else fraction)


def _thumb(frame) -> np.ndarray:
    return frame.reformat(width=THUMB, height=THUMB, format="gray", interpolation="AREA").to_ndarray().astype(np.int16)


def _fit(frame) -> np.ndarray:
    scale = EDGE / max(frame.width, frame.height)
    if scale >= 1:
        return frame.to_ndarray(format="rgb24")
    size = {"width": max(1, round(frame.width * scale)), "height": max(1, round(frame.height * scale))}
    return frame.reformat(format="rgb24", interpolation="AREA", **size).to_ndarray()


class Candidates:
    """The frames kept for sampling, bounded to 2 x `limit`.

    One frame per `spacing` seconds, the first to land in each slice (the grid
    starts `phase` seconds before the clip does); when more
    than 2 x `limit` are held the spacing doubles and every other slice is
    dropped, so memory stays flat however long the clip and the whole length
    stays covered."""

    def __init__(self, first_spacing: float, limit: int, phase: float = 0.0):
        self.spacing, self.limit, self.phase = first_spacing, limit, phase
        self.kept: list[tuple[float, int, np.ndarray]] = []  # (seconds from start, slice, rgb)
        self.last_slice = -1

    def wants(self, at: float) -> bool:
        return int((at + self.phase) / self.spacing) > self.last_slice

    def add(self, at: float, rgb: np.ndarray) -> None:
        index = int((at + self.phase) / self.spacing)
        self.kept.append((at, index, rgb))
        self.last_slice = index
        while len(self.kept) > 2 * self.limit:
            self.spacing *= 2
            thinned, seen = [], set()
            for item in self.kept:
                slot = int((item[0] + self.phase) / self.spacing)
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


class Cuts:
    """The frames where the picture jumps most, whatever the clock says: the
    `keep` biggest differences from the frame before, at or over CUT. A frame
    that appears for an instant among others is found here even when no time
    slice lands on it. They are scored for safety on top of the frames sampled
    by time, never in place of them and never for fashion."""

    def __init__(self, keep: int):
        self.keep = keep
        self.found: list[tuple[float, float, np.ndarray]] = []  # (difference, seconds from start, rgb), smallest first

    def wants(self, difference: float) -> bool:
        return self.keep > 0 and difference >= CUT and (len(self.found) < self.keep or difference > self.found[0][0])

    def add(self, difference: float, at: float, rgb: np.ndarray) -> None:
        self.found.append((difference, at, rgb))
        self.found.sort(key=lambda item: item[0])
        del self.found[: -self.keep]

    def frames(self, already: list[np.ndarray]) -> list[np.ndarray]:
        """The cut frames in clip order, less any that are already among `already`."""
        taken = {id(frame) for frame in already}
        return [rgb for _, _, rgb in sorted(self.found, key=lambda item: item[1]) if id(rgb) not in taken]


def open_options(limits: dict) -> dict:
    """What FFmpeg may do with the file: open only local files (no network, no
    other protocol), follow no external data references, and stop at the first
    decode error."""
    return {"protocol_whitelist": "file", "enable_drefs": "0", "err_detect": "explode"}


def codec_options(limits: dict) -> dict:
    """What the decoder may do: refuse a picture size past twice the pixel
    limit whatever the header says, before it allocates the frame. It reads the
    size from the stream's own parameter sets, which can differ from the
    header's; the limit is twice because it is checked on the coded size, which
    pads each side to a multiple of 16 (1920 x 1080 is coded 1920 x 1088). The
    exact limit is checked on the header and then on every decoded frame."""
    return {"max_pixels": str(2 * limits["max_pixels"])}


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
    stream.codec_context.options = codec_options(limits)
    stream.thread_type, stream.thread_count = "FRAME", DECODE_THREADS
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

    candidates = Candidates(1.0 / limits["sample_fps"], limits["max_frames"], sample_phase(limits))
    cuts = Cuts(limits["max_frames"] // CUT_SHARE)
    times: list[float] = []
    previous = None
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
            thumb = _thumb(frame)
            difference = 0.0 if previous is None else float(np.abs(thumb - previous).mean())
            previous = thumb
            on_time, on_cut = candidates.wants(at), cuts.wants(difference)
            fitted = _fit(frame) if on_time or on_cut else None
            if on_time:
                candidates.add(at, fitted)
            if on_cut:
                cuts.add(difference, at, fitted)

    if len(times) != claimed:
        raise unreadable(f"video says {claimed} frames and {len(times)} decode")
    if end_of_data == 0 and claimed > 0:
        raise unreadable("video packets have no position")

    seconds = measure(times, limits)
    by_time = candidates.pick(seconds, len(times), limits["sample_fps"])
    at_cuts = cuts.frames(by_time)
    return by_time + at_cuts, {"frames": len(times), "seconds": seconds, "end_of_data": end_of_data, "cut_frames": len(at_cuts)}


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
    limits = json.loads(raw)
    try:
        confine(limits)
        frames, facts = scan(path, container, limits)
        np.savez(out, frames=np.stack(frames))
        print(json.dumps({"ok": True, **facts, "sampled": len(frames)}))
    except Refused as exc:
        print(json.dumps({"ok": False, "error": exc.error, "message": exc.message}))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
