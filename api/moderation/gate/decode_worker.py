"""Decodes one clip in a child process the parent can kill on a deadline.

Run as `python -I decode_worker.py <clip> <container> <result.npz> <limits json>`;
it imports nothing from the service (isolated mode), only PyAV and numpy.
It prints one JSON line on stdout: {"ok": true, ...} or {"ok": false, "error": <code>,
"message": ...}. Nothing the header says is believed: the frame count must be
known and equal to the frames that decode, and the length and the frame spacing
come from the presentation timestamps.

Two passes over the file. The first only demuxes: it reads every packet's
timestamp and position (nothing is decoded), so the clip's final length is
known before any frame is picked. The second decodes every frame, keeps the
frame at one random time inside each of the equal slices of that length, and
keeps the frame of biggest cut in each equal share of it; the timestamps the
decoder produces must be the ones the packets carried. The child holds no
secret and may use no more than `max_memory_bytes` of address space, so a frame
size the header never named cannot take the service down.
"""

import json
import random
import statistics
import sys
from bisect import bisect_right

import numpy as np

# Ceiling on the frame rate a clip may claim; a median spacing under 1/MAX_FPS
# is refused, so a lying clock cannot shrink the length.
MAX_FPS = 120.0
EDGE = 2048
# A frame whose 16 x 16 grey thumbnail differs from the last frame's by more
# than this (mean of 0 to 255) is a cut; the biggest cut of each share of the
# clip is always scored.
THUMB, CUT = 16, 16.0
# Decoder threads: few and fixed, so the address space the child needs does not
# grow with the machine's cores (each thread reserves a stack and an arena).
DECODE_THREADS = 2
# At most a third of VIDEO_MAX_FRAMES more frames are scored, one cut for each
# equal share of the clip, so a few decoy flashes cannot crowd out a cut elsewhere.
CUT_SHARE = 3
# How far a decoded timestamp may stray from the one its packet carried (seconds).
TIME_TOLERANCE = 1e-4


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


def _thumb(frame) -> np.ndarray:
    return frame.reformat(width=THUMB, height=THUMB, format="gray", interpolation="AREA").to_ndarray().astype(np.int16)


def _fit(frame) -> np.ndarray:
    scale = EDGE / max(frame.width, frame.height)
    if scale >= 1:
        return frame.to_ndarray(format="rgb24")
    size = {"width": max(1, round(frame.width * scale)), "height": max(1, round(frame.height * scale))}
    return frame.reformat(format="rgb24", interpolation="AREA", **size).to_ndarray()


def sample_times(seconds: float, frames: int, limits: dict) -> list[float]:
    """When the frames scored by time are taken, in seconds from the clip's
    start: the clip is cut into equal slices, at most `max_frames` and one per
    1/`sample_fps` seconds, and each gets one time at a random point inside it,
    drawn separately, so no frame that is scored can be known in advance and
    every slice of the clip is covered. (`sample_phase`, 0 to under 1 of a
    slice, fixes the point for tests.)"""
    count = min(max(1, int(seconds * limits["sample_fps"])), limits["max_frames"], frames)
    fixed = limits.get("sample_phase")
    return [(i + (random.random() if fixed is None else fixed)) * seconds / count for i in range(count)]


class Cuts:
    """The frame where the picture jumps most in each of `keep` equal shares of
    the clip, at or over CUT: a frame that appears for an instant among others
    is found here even when no time lands on it, and decoy flashes in one share
    cannot evict the cut of another. They are scored for safety on top of the
    frames sampled by time, never in place of them and never for fashion."""

    def __init__(self, keep: int, seconds: float):
        self.keep, self.seconds = keep, seconds
        self.best: dict[int, tuple[float, float, np.ndarray]] = {}  # share -> (difference, seconds from start, rgb)

    def _share(self, at: float) -> int:
        return min(max(int(at / self.seconds * self.keep), 0), self.keep - 1)

    def wants(self, difference: float, at: float) -> bool:
        if self.keep <= 0 or difference < CUT:
            return False
        held = self.best.get(self._share(at))
        return held is None or difference > held[0]

    def add(self, difference: float, at: float, rgb: np.ndarray) -> None:
        self.best[self._share(at)] = (difference, at, rgb)

    def frames(self, already: list[np.ndarray]) -> list[np.ndarray]:
        """The cut frames in clip order, less any that are already among `already`."""
        taken = {id(frame) for frame in already}
        return [rgb for _, _, rgb in sorted(self.best.values(), key=lambda item: item[1]) if id(rgb) not in taken]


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
        timeline, end_of_data = _read_packets(path, container, limits)
        return _decode(path, container, limits, timeline, end_of_data)
    except av.error.FFmpegError as exc:
        raise unreadable(f"video does not decode: {exc}") from exc


def same_times(decoded: list[float], packets: list[float]) -> bool:
    """Whether the decoder's frame times are the packets' (within TIME_TOLERANCE), one for one."""
    return len(decoded) == len(packets) and all(abs(a - b) <= TIME_TOLERANCE for a, b in zip(decoded, packets, strict=True))


def frames_at(timeline: list[float], times: list[float]) -> set[int]:
    """Which frames (by index) are on screen at `times`, seconds from the first
    frame: the last one at or before each. Two times on one frame take the next
    free frame instead, so the number of frames scored is the number of times
    (never more than there are frames)."""
    shown = [t - timeline[0] for t in timeline]
    chosen: set[int] = set()
    for at in times:
        index = max(0, bisect_right(shown, at) - 1)
        while index in chosen:
            index = index + 1 if index + 1 < len(shown) else 0
        chosen.add(index)
    return chosen


def _open(path: str, container: str, limits: dict):
    """The clip, opened under the gate's options, after the checks on what its
    header says: one video stream and nothing else, a frame count, a frame size.
    Returns the clip, its stream and the number of frames the header claims."""
    import av

    try:
        clip = av.open(path, format=container, options=open_options(limits))
    except av.error.FFmpegError as exc:
        raise unreadable(f"video does not open: {exc}") from exc
    try:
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
    except BaseException:
        clip.close()
        raise
    return clip, stream, claimed


def _read_packets(path: str, container: str, limits: dict) -> tuple[list[float], int]:
    """First pass: demux without decoding. Returns the presentation time of
    every packet in order of time, and where the last packet's data ends."""
    clip, stream, claimed = _open(path, container, limits)
    try:
        times, end_of_data = packet_times(clip.demux(stream), stream.time_base, claimed, _file_size(path))
    finally:
        clip.close()
    timeline = sorted(times)
    measure(timeline, limits)  # a clip too long, or on a bad clock, is refused before anything decodes
    return timeline, end_of_data


def packet_times(packets, time_base, claimed: int, file_size: int) -> tuple[list[float], int]:
    """The presentation time (seconds) of each packet and the end of the last
    packet's data. A packet must lie inside the file, say where, and carry a
    timestamp; no more of them may exist than the header says frames."""
    times: list[float] = []
    end_of_data = 0
    for packet in packets:
        if not packet.size:  # the demuxer's end-of-stream flush
            continue
        if packet.pos is not None and packet.pos >= 0:
            if packet.pos + packet.size > file_size:
                raise unreadable("a packet runs past the end of the file")
            end_of_data = max(end_of_data, packet.pos + packet.size)
        if packet.pts is None:
            raise unreadable("a video frame has no timestamp")
        times.append(float(packet.pts * (packet.time_base or time_base)))
        if len(times) > claimed:
            raise unreadable("video holds more frames than it says")
    if end_of_data == 0 and claimed > 0:
        raise unreadable("video packets have no position")
    return times, end_of_data


def _decode(path: str, container: str, limits: dict, timeline: list[float], end_of_data: int) -> tuple[list[np.ndarray], dict]:
    """Second pass: decode every frame, keeping the ones the first pass's final
    length says to keep."""
    clip, stream, claimed = _open(path, container, limits)
    try:
        width, height = stream.codec_context.width, stream.codec_context.height
        seconds = measure(timeline, limits)
        chosen = frames_at(timeline, sample_times(seconds, len(timeline), limits))
        cuts = Cuts(limits["max_frames"] // CUT_SHARE, seconds)
        picked: list[np.ndarray] = []
        times: list[float] = []
        previous = None
        decoded_pixels, first = 0, 0.0
        for packet in clip.demux(stream):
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
                on_time, on_cut = len(times) - 1 in chosen, cuts.wants(difference, at)
                fitted = _fit(frame) if on_time or on_cut else None
                if on_time:
                    picked.append(fitted)
                if on_cut:
                    cuts.add(difference, at, fitted)
    finally:
        clip.close()

    if len(times) != claimed:
        raise unreadable(f"video says {claimed} frames and {len(times)} decode")
    if not same_times(times, timeline):
        raise unreadable("video frames do not carry the timestamps of their packets")

    at_cuts = cuts.frames(picked)
    return picked + at_cuts, {"frames": len(times), "seconds": seconds, "end_of_data": end_of_data, "cut_frames": len(at_cuts)}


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
