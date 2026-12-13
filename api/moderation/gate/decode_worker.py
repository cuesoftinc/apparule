"""Decodes one clip in a child process the parent can kill on a deadline.

Run as `python -I decode_worker.py <clip> <container> <result.npz> <limits json>`;
it imports nothing from the service (isolated mode), only PyAV and numpy.
It prints one JSON line on stdout: {"ok": true, ...} or {"ok": false, "error": <code>,
"message": ...}. Nothing the header says is believed: the frame count must be
known and equal to the frames that decode, and the length and the frame spacing
come from the presentation timestamps.

Two passes over the file. The first only demuxes: it reads every packet's
timestamp and position (nothing is decoded), so the clip's final length is
known before any frame is picked. The second decodes every frame and keeps two
kinds: the frame at one random time inside each of the equal slices of that
length, and every frame where the picture cuts (a 64 x 64 picture that differs
from the last frame's by the larger of `cut_threshold` and `cut_adapt` times the
median of the last few differences, and always by `cut_ceiling`), so a stretch of
a single frame that the clock misses is still the first frame after a cut. The frame
before each cut and the frame after it are taken with it, since a patch in one frame
moves the picture by less than a cut and is no cut itself. A cut, or a frame next to
one, is left out only when it is near-identical to a frame already kept, judged at the
exact resolution the classifier is given (PSNR over 40 dB and no 8 x 8 block
that differs): a frame built to match a safe one at 16 x 16, or one with a patch
added, is scored too. More than `max_cuts` cuts to pictures new on the 16 x 16
thumbnail, or more than `max_lookalikes` cuts to pictures that match a kept one
on the thumbnail and differ beyond it, refuse the clip: the gate never judges
part of one. The kept frames are written into one array allocated at the first
frame, so memory is the array and one decoded frame. The timestamps the decoder produces must be the ones
the packets carried. The child holds no secret and may use no more than
`max_memory_bytes` of address space, so a frame size the header never named
cannot take the service down; a clip that needs more is refused as
`out_of_memory`, never as unreadable.
"""

import importlib
import json
import random
import statistics
import sys
from bisect import bisect_right
from collections import deque

import numpy as np

# Ceiling on the frame rate a clip may claim; a median spacing under 1/MAX_FPS
# is refused, so a lying clock cannot shrink the length.
MAX_FPS = 120.0
THUMB = 16
# The picture a cut is judged on: finer than THUMB, so a frame that keeps a neighbour's colours and changes its detail still moves it.
DETAIL = 64
# Decoder threads: few and fixed, so the address space the child needs does not
# grow with the machine's cores (each thread reserves a stack and an arena).
DECODE_THREADS = 2
# How far a decoded timestamp may stray from the one its packet carried (seconds).
TIME_TOLERANCE = 1e-4


class Refused(Exception):
    def __init__(self, error: str, message: str):
        super().__init__(message)
        self.error, self.message = error, message


def unreadable(message: str) -> Refused:
    return Refused("unreadable", message)


def out_of_memory() -> Refused:
    return Refused("out_of_memory", "video needs more memory to decode than the limit allows")


def at_the_cap(limits: dict) -> bool:
    """Whether the child's address space (Linux's VmSize) is within 15% of its cap: FFmpeg answers a damaged clip's
    bogus sizes with the same out-of-memory error a cap breach gets, and only the second is the clip being too large."""
    cap = limits.get("max_memory_bytes", 0)
    if not cap:
        return False
    try:
        with open("/proc/self/status") as status:
            size = next(int(line.split()[1]) * 1024 for line in status if line.startswith("VmSize:"))
    except (OSError, StopIteration, ValueError):
        return False
    return size >= cap * 0.85


def ffmpeg_failed(exc: Exception, limits: dict, what: str) -> Refused:
    """The refusal for an FFmpeg error: too large when it is out of memory (or, as FFmpeg answers when it cannot map a
    thread's stack, "resource temporarily unavailable") at the cap, otherwise unreadable."""
    if isinstance(exc, (MemoryError, BlockingIOError)) and at_the_cap(limits):
        return out_of_memory()
    return unreadable(f"{what}: {exc}")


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
    return frame.reformat(width=THUMB, height=THUMB, format="rgb24", interpolation="AREA").to_ndarray().astype(np.int16)


def _detail(frame) -> np.ndarray:
    return frame.reformat(width=DETAIL, height=DETAIL, format="rgb24", interpolation="AREA").to_ndarray().astype(np.int16)


def _fit(frame, edge: int) -> np.ndarray:
    scale = edge / max(frame.width, frame.height)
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


# Two frames are the same picture only when they are near-identical at the resolution the classifier is given (the
# frames as scored, never a shrunk copy): their PSNR is above SAME_PSNR dB, and no BLOCK x BLOCK block of either differs
# from the other's by more than SAME_BLOCK on average (0 to 255), so a patch too small to move the PSNR still moves its
# block. A re-encode of one picture passes; a different picture, or the same one with a patch changed, does not.
SAME_PSNR = 40.0
BLOCK = 8
SAME_BLOCK = 8.0
# A cut is compared with at most this many kept frames, the ones nearest on the thumbnail, so a clip cannot
# make every frame cost a comparison with all of them.
NEAREST = 4


def worst_block(delta: np.ndarray) -> float:
    """The largest mean absolute difference (0 to 255) of any BLOCK x BLOCK window of `delta`, an int32 array of
    differences, over all its channels."""
    height, width = delta.shape[:2]
    size = min(BLOCK, height, width)
    total = np.zeros((height + 1, width + 1), np.int64)
    total[1:, 1:] = np.abs(delta).sum(axis=2).cumsum(axis=0).cumsum(axis=1)
    windows = total[size:, size:] - total[:-size, size:] - total[size:, :-size] + total[:-size, :-size]
    return float(windows.max()) / (size * size * delta.shape[2])


def same_picture(a: np.ndarray, b: np.ndarray) -> bool:
    """Whether two scored frames show the same picture (see SAME_PSNR, SAME_BLOCK)."""
    if a.shape != b.shape:
        return False
    delta = a.astype(np.int32) - b
    if float(np.square(delta).mean()) * 10 ** (SAME_PSNR / 10) >= 255.0**2:
        return False
    return worst_block(delta) <= SAME_BLOCK


class Lazy:
    """A value made on first use, so a frame that is never scored is never resized."""

    def __init__(self, make):
        self._make, self._value = make, None

    def __call__(self) -> np.ndarray:
        if self._value is None:
            self._value = self._make()
        return self._value


class Frames:
    """The frames to score, in one array allocated at the first frame and never copied again: `clock` rows for the
    frames the clock takes, then `extra` rows for cuts and one spare. A frame is written into the next free row of its kind, and
    stays there only when `commit` says it is kept; the rows are what `Cuts` compares later."""

    def __init__(self, clock: int, extra: int):
        self.clock_rows, self.extra_rows = clock, extra
        self.rows: np.ndarray | None = None
        self.clocked = 0
        self.cut = 0

    def put(self, picture: np.ndarray, clock: bool) -> np.ndarray:
        """Write a frame into the next free row of its kind and return that row."""
        if self.rows is None:
            self.rows = np.empty((self.clock_rows + self.extra_rows + 1, *picture.shape), np.uint8)  # one spare: a cut is written before its budget is checked
        elif picture.shape != self.rows.shape[1:]:
            raise unreadable("video frame size changes")
        at = self.clocked if clock else self.clock_rows + self.cut
        self.rows[at] = picture
        return self.rows[at]

    def commit(self, clock: bool) -> None:
        if clock:
            self.clocked += 1
        else:
            self.cut += 1

    def scored(self) -> np.ndarray:
        """Every kept frame, the clock's first, then the cuts."""
        if self.rows is None or self.clocked != self.clock_rows:
            raise unreadable("video holds fewer frames than the clock asked for")
        return self.rows[: self.clock_rows + self.cut]


class Cuts:
    """Which frames are cuts: the detail picture (a 64 x 64 colour picture, mean of
    0 to 255) differs from the last frame's by at least `threshold`, or by
    `adapt` times the median of the last `window` differences if that is more,
    but never by more than `ceiling` (so a clip that is always moving, shaking
    or flickering is not all cuts, a still one notices a change a fixed
    threshold would let by, and a strobe cannot raise the bar past `ceiling`
    to hide a frame), and the frame
    is not the same picture as one kept so far. The same flash repeated is one
    cut, not many. The frame before a cut and the frame after it are asked the same
    way, so a patch in one frame next to a cut is scored. A frame is asked first whether it is new on the thumbnail (a
    16 x 16 picture: it differs from every kept thumbnail by `distinct` or more:
    counted against `budget`), and if not, whether it is near-identical to one of
    the nearest kept frames as they are scored (`same_picture`): if it is not, it
    is a lookalike, scored and counted against `lookalikes`, because a frame can
    match another at 16 x 16 and show something else (a model who has moved, or
    a frame built to match). Frames the clock already took count as kept but
    against neither; a cut past its budget raises Refused."""

    def __init__(self, threshold: float, distinct: float, budget: int, room: int, lookalikes: int = 0, adapt: float = 0.0, ceiling: float = 8.0, window: int = 15, commit=None):
        self.threshold, self.distinct, self.budget, self.lookalike_budget = threshold, distinct, budget, lookalikes
        self.adapt, self.ceiling = adapt, ceiling
        self.recent: deque[float] = deque(maxlen=window)
        self.kept = np.empty((room + budget + lookalikes + 1, THUMB, THUMB, 3), np.int16)
        self.pictures: list[np.ndarray] = []  # each kept frame as it is scored, beside its thumbnail
        self.count = 0
        self.cuts = 0
        self.lookalikes = 0
        self.previous: np.ndarray | None = None
        self.before: tuple[np.ndarray, Lazy] | None = None  # the last frame, while no cut has asked for it
        self.after = False  # the last frame was a cut: this one is scored as well
        self.commit = commit  # called with whether a frame is the clock's, once its row is kept

    def is_cut(self, detail: np.ndarray) -> bool:
        before, self.previous = self.previous, detail
        if before is None:
            return True
        gap = float(np.abs(detail - before).mean())
        limit = min(self.ceiling, max(self.threshold, self.adapt * statistics.median(self.recent))) if self.adapt and self.recent else self.threshold
        self.recent.append(gap)
        return gap >= limit

    def see(self, thumb: np.ndarray, picture: Lazy, by_clock: bool, detail: np.ndarray | None = None) -> bool:
        """Take the next frame (its thumbnail, its detail picture, and its picture as it is scored, made when asked); whether a
        frame was kept besides the clock's. A cut is considered together with the frame before it and the frame after it, because a
        patch in one frame there moves the picture by less than a cut and is no cut itself."""
        is_cut = self.is_cut(thumb if detail is None else detail)
        kept = False
        if is_cut and self.before is not None:
            kept = self._consider(*self.before)
        considered = by_clock or is_cut or self.after
        if by_clock:
            self._keep(thumb, picture(), True)
        elif considered:
            kept = self._consider(thumb, picture) or kept
        self.after = is_cut
        self.before = None if considered else (thumb, picture)
        return kept

    def _consider(self, thumb: np.ndarray, picture: Lazy) -> bool:
        """Keep a frame next to a cut, or a cut, unless it is the same picture as one kept; whether it was kept."""
        near = self._near(thumb)
        if near:
            seen = picture()
            if any(same_picture(seen, self.pictures[i]) for i in near):
                return False
            if self.lookalikes >= self.lookalike_budget:
                raise Refused("too_many_cuts", f"video cuts to more than {self.lookalike_budget} pictures that look like ones already scored")
            self.lookalikes += 1
        else:
            if self.cuts >= self.budget:
                raise Refused("too_many_cuts", f"video cuts to more than {self.budget} different pictures")
            self.cuts += 1
        self._keep(thumb, picture(), False)
        return True

    def _near(self, thumb: np.ndarray) -> list[int]:
        """The kept frames whose thumbnail is within `distinct` of this one, the nearest few."""
        if not self.count:
            return []
        gaps = np.abs(self.kept[: self.count] - thumb).mean(axis=(1, 2, 3))
        return [int(i) for i in np.argsort(gaps)[:NEAREST] if gaps[i] < self.distinct]

    def _keep(self, thumb: np.ndarray, picture: np.ndarray, by_clock: bool = False) -> None:
        self.kept[self.count] = thumb
        self.pictures.append(picture)
        self.count += 1
        if self.commit:
            self.commit(by_clock)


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


def load_av(limits: dict):
    """PyAV, imported here and not at the top so the sampling logic loads without it. Under the address-space cap
    the dynamic loader fails to map its libraries before any frame is read: that is the clip's memory limit, not a
    missing library."""
    try:
        return importlib.import_module("av")
    except ImportError as exc:
        if limits.get("max_memory_bytes") and "map segment" in str(exc):
            raise out_of_memory() from exc
        raise


def scan(path: str, container: str, limits: dict) -> tuple[np.ndarray, dict]:
    av = load_av(limits)

    try:
        timeline, end_of_data = _read_packets(path, container, limits)
        return _decode(path, container, limits, timeline, end_of_data)
    except av.error.FFmpegError as exc:
        raise ffmpeg_failed(exc, limits, "video does not decode") from exc
    except MemoryError as exc:  # Python's own: numpy or the interpreter hit the address-space cap
        raise out_of_memory() from exc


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
        raise ffmpeg_failed(exc, limits, "video does not open") from exc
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


def _decode(path: str, container: str, limits: dict, timeline: list[float], end_of_data: int) -> tuple[np.ndarray, dict]:
    """Second pass: decode every frame, keeping the ones the first pass's final
    length says to keep."""
    clip, stream, claimed = _open(path, container, limits)
    try:
        width, height = stream.codec_context.width, stream.codec_context.height
        seconds = measure(timeline, limits)
        chosen = frames_at(timeline, sample_times(seconds, len(timeline), limits))
        store = Frames(len(chosen), limits["max_cuts"] + limits["max_lookalikes"])
        cuts = Cuts(
            limits["cut_threshold"],
            limits["cut_distinct"],
            limits["max_cuts"],
            len(chosen),
            limits["max_lookalikes"],
            limits["cut_adapt"],
            limits["cut_ceiling"],
            commit=store.commit,
        )
        times: list[float] = []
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
                # Stop at the first frame whose time is not its packet's, rather than decoding the rest of the clip.
                if len(times) <= len(timeline) and abs(frame.time - timeline[len(times) - 1]) > TIME_TOLERANCE:
                    raise unreadable("video frames do not carry the timestamps of their packets")
                at = frame.time - first
                if at > limits["max_seconds"]:
                    raise Refused("too_long", f"video is longer than {limits['max_seconds']} s")
                if len(times) > claimed:
                    raise unreadable("video holds more frames than it says")
                on_time = len(times) - 1 in chosen
                picture = Lazy(lambda frame=frame, clock=on_time: store.put(_fit(frame, limits["frame_edge"]), clock))
                cuts.see(_thumb(frame), picture, on_time, _detail(frame))
    finally:
        clip.close()

    if len(times) != claimed:
        raise unreadable(f"video says {claimed} frames and {len(times)} decode")
    if not same_times(times, timeline):
        raise unreadable("video frames do not carry the timestamps of their packets")

    facts = {"frames": len(times), "seconds": seconds, "end_of_data": end_of_data, "cut_frames": store.cut, "lookalikes": cuts.lookalikes, "decoded_pixels": decoded_pixels}
    return store.scored(), facts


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
        np.savez(out, frames=frames)
        print(json.dumps({"ok": True, **facts, "sampled": len(frames)}))
    except Refused as exc:
        print(json.dumps({"ok": False, "error": exc.error, "message": exc.message}))
    except MemoryError:  # outside `scan`: the cap was hit saving the frames
        print(json.dumps({"ok": False, "error": "out_of_memory", "message": out_of_memory().message}))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
