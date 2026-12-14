"""The ffmpeg adapter (TRANSCODER=ffmpeg): one clip in, an HLS ladder and a
poster out. The Google Transcoder API adapter of the cloud edition answers the
same call from the job templates in cuesoft-iac (projects/apparule/media.ts),
which carry this same ladder. The clip arrives already re-encoded by api/uploads (one H.264 video
stream, its original audio as AAC when it has one, no metadata), so this only reads it, scales it and cuts it
into segments; ffmpeg never opens a URL or a playlist.

The ladder (LADDER): H.264 High at a capped CRF, so a simple clip takes far fewer bits than the cap and a busy one
never more, 2 s GOPs cut into 2 s segments, rungs at a 1080, 720, 540 and 360 short edge (never enlarged), and the
master playlist leading with the start rung (START_RUNG, about 1.5 Mbps), since AVPlayer and hls.js start on the first
variant listed. Output names carry LADDER_VERSION, so a re-encode never overwrites a file a CDN still caches."""

import asyncio
import json
import logging
import tempfile
import uuid
from dataclasses import dataclass
from pathlib import Path

from app.config import Settings

log = logging.getLogger(__name__)

# error_code of media.transcode_result.
FAILED = "transcode_failed"
UNSUPPORTED = "unsupported_codec"

SEGMENT_SECONDS = 2
# One keyframe every segment, so every segment starts clean and the rungs switch on any boundary.
GOP_SECONDS = 2
# The quality the encoder aims for (lower is better): 21 kept VMAF within a point of the clip as uploaded on the
# December 2026 production reels, at 7 to 45 percent fewer bytes than the fixed-bitrate ladder it replaced.
CRF = 21
PRESET = "medium"
PROFILE = "high"
AUDIO_BPS = 128_000
# The most each rung may spend, by short edge (the VBV cap on the CRF); other edges scale with the pixel count.
CAPS = {1080: 4_500_000, 720: 2_500_000, 540: 1_400_000, 360: 700_000}
LADDER = (1080, 720, 540, 360)
# The rung a player starts on: listed first in the master playlist.
START_RUNG = 540
# In every output name: a re-encode writes new names beside the old ones.
LADDER_VERSION = "r2"


class TranscodeError(Exception):
    """The clip cannot become a ladder. `code` is the result's error_code."""

    def __init__(self, code: str, detail: str = ""):
        super().__init__(detail or code)
        self.code = code


@dataclass(frozen=True)
class Probe:
    width: int
    height: int
    duration: float
    has_audio: bool


@dataclass(frozen=True)
class Ladder:
    """Every output file, by name, with its content type."""

    files: dict[str, tuple[bytes, str]]
    rungs: list[int]
    duration_ms: int
    run_id: str


def rungs(short_edge: int, top: int = 1080) -> list[int]:
    """The ladder's short edges, highest first: `top` (or the source's own
    edge when smaller, never enlarged), then the LADDER rungs below it."""
    first = max(2, min(top, short_edge) // 2 * 2)
    return [first] + [r for r in LADDER if r < first]


def bitrate(rung: int) -> int:
    """The cap on one rung's video, in bits per second."""
    return CAPS.get(rung, max(300_000, round(CAPS[720] * (rung / 720) ** 2)))


def play_order(heights: list[int]) -> list[int]:
    """The rungs as the master playlist lists them: the start rung (START_RUNG, else the highest under it, else the
    lowest) first, the rest highest first."""
    under = [h for h in heights if h <= START_RUNG]
    start = max(under) if under else min(heights)
    return [start] + [h for h in heights if h != start]


def scale(width: int, height: int, rung: int) -> str:
    """Scale so the short edge is `rung`, keeping the aspect ratio and even sides."""
    return f"scale={rung}:-2" if width <= height else f"scale=-2:{rung}"


async def _run(binary: str, args: list[str], timeout: float) -> tuple[int, str, str]:
    proc = await asyncio.create_subprocess_exec(binary, *args, stdin=asyncio.subprocess.DEVNULL, stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.PIPE)
    try:
        out, err = await asyncio.wait_for(proc.communicate(), timeout)
    except TimeoutError:
        proc.kill()
        await proc.wait()
        raise TranscodeError(FAILED, "timed out") from None
    return proc.returncode or 0, out.decode(errors="replace"), err.decode(errors="replace")[:2000]


async def probe(settings: Settings, source: Path) -> Probe:
    try:
        code, out, err = await _run(
            settings.ffprobe,
            ["-v", "error", "-protocol_whitelist", "file", "-f", "mov", "-print_format", "json", "-show_streams", "-show_format", str(source)],
            settings.transcode_timeout_seconds,
        )
    except FileNotFoundError as exc:
        raise TranscodeError(FAILED, "ffprobe is missing") from exc
    if code != 0:
        raise TranscodeError(UNSUPPORTED, err.strip() or "unreadable")
    info = json.loads(out)
    video = next((s for s in info.get("streams", []) if s.get("codec_type") == "video"), None)
    if video is None or not video.get("width") or not video.get("height"):
        raise TranscodeError(UNSUPPORTED, "no video stream")
    width, height = int(video["width"]), int(video["height"])
    for side in video.get("side_data_list", []):
        if abs(int(side.get("rotation", 0))) % 180 == 90:
            width, height = height, width
    duration = float(info.get("format", {}).get("duration") or video.get("duration") or 0)
    if duration <= 0:
        raise TranscodeError(UNSUPPORTED, "no length")
    return Probe(width, height, duration, any(s.get("codec_type") == "audio" for s in info.get("streams", [])))


def ladder_args(source: Path, out: Path, info: Probe, heights: list[int]) -> list[str]:
    """`heights` in play order: the first is the master playlist's first variant."""
    n = len(heights)
    split = "".join(f"[s{i}]" for i in range(n))
    chains = ";".join(f"[s{i}]{scale(info.width, info.height, h)}[v{i}]" for i, h in enumerate(heights))
    args = ["-hide_banner", "-nostdin", "-v", "error", "-y", "-protocol_whitelist", "file", "-f", "mov", "-i", str(source), "-filter_complex", f"[0:v]split={n}{split};{chains}"]
    for i, h in enumerate(heights):
        cap = bitrate(h)
        args += ["-map", f"[v{i}]", f"-c:v:{i}", "libx264", f"-crf:v:{i}", str(CRF), f"-maxrate:v:{i}", str(cap), f"-bufsize:v:{i}", str(2 * cap)]
    if info.has_audio:
        for _ in heights:
            args += ["-map", "0:a:0"]
        args += ["-c:a", "aac", "-b:a", str(AUDIO_BPS), "-ac", "2"]
    streams = " ".join(f"v:{i},a:{i}" if info.has_audio else f"v:{i}" for i in range(n))
    args += [
        "-preset", PRESET,
        "-profile:v", PROFILE,
        "-pix_fmt", "yuv420p",
        "-force_key_frames", f"expr:gte(t,n_forced*{GOP_SECONDS})",
        "-sc_threshold", "0",
        "-f", "hls",
        "-hls_time", str(SEGMENT_SECONDS),
        "-hls_playlist_type", "vod",
        "-hls_flags", "independent_segments",
        "-hls_segment_type", "mpegts",
        "-master_pl_name", "master.m3u8",
        "-var_stream_map", streams,
        "-hls_segment_filename", str(out / f"{LADDER_VERSION}_%v_%03d.ts"),
        str(out / f"{LADDER_VERSION}_%v.m3u8"),
    ]  # fmt: skip
    return args


def poster_args(source: Path, out: Path, info: Probe, edge: int) -> list[str]:
    return [
        "-hide_banner", "-nostdin", "-v", "error", "-y",
        "-protocol_whitelist", "file", "-f", "mov",
        "-ss", f"{min(1.0, info.duration / 2):.3f}",
        "-i", str(source),
        "-frames:v", "1",
        "-vf", scale(info.width, info.height, edge),
        "-q:v", "3",
        "-f", "mjpeg",
        str(out / "poster.jpg"),
    ]  # fmt: skip


CONTENT_TYPES = {".m3u8": "application/vnd.apple.mpegurl", ".ts": "video/mp2t", ".jpg": "image/jpeg"}


async def make_ladder(settings: Settings, clip: bytes, purpose: str) -> Ladder:
    """Raises TranscodeError for a clip that cannot be made into a ladder."""
    run_id = str(uuid.uuid4())
    with tempfile.TemporaryDirectory(prefix="apparule-media-") as work:
        root = Path(work)
        source, out = root / "in.bin", root / "out"
        out.mkdir()
        source.write_bytes(clip)
        info = await probe(settings, source)
        if purpose == "reel" and info.duration > settings.reel_max_seconds + 0.5:
            raise TranscodeError(FAILED, f"longer than {settings.reel_max_seconds:g} s")
        heights = rungs(min(info.width, info.height), settings.top_rung)
        try:
            for args in (ladder_args(source, out, info, play_order(heights)), poster_args(source, out, info, heights[0])):
                code, _, err = await _run(settings.ffmpeg, args, settings.transcode_timeout_seconds)
                if code != 0:
                    raise TranscodeError(FAILED, err.strip() or f"ffmpeg exited {code}")
        except FileNotFoundError as exc:
            raise TranscodeError(FAILED, "ffmpeg is missing") from exc
        files = {p.name: (p.read_bytes(), CONTENT_TYPES.get(p.suffix, "application/octet-stream")) for p in sorted(out.iterdir()) if p.is_file()}
    if "master.m3u8" not in files or "poster.jpg" not in files:
        raise TranscodeError(FAILED, "ffmpeg wrote no playlist")
    log.info("ladder made", extra={"step": "ffmpeg", "run_id": run_id, "rungs": heights, "files": len(files), "seconds": round(info.duration, 2)})
    return Ladder(files, heights, max(1, round(info.duration * 1000)), run_id)


@dataclass(frozen=True)
class Prepared:
    """What the Google Transcoder path needs from one read of the clip."""

    poster: bytes
    duration_ms: int
    # The clip the Transcoder reads: the upload, or the upload with a silent AAC track added when it has none (a job
    # whose ladder carries audio fails as AudioMissing on a clip without any).
    clip: bytes
    content_type: str | None
    # Taller than wide once rotation is applied: the portrait template sizes rungs by width, so the aspect ratio is kept.
    portrait: bool
    # The clip's short edge in pixels: a clip of 1080 or more takes the template with a 1080 rung, a smaller one the
    # template that tops out at 720, so no rung is ever enlarged.
    short_edge: int = 0


def silent_track_args(source: Path, out: Path) -> list[str]:
    return [
        "-hide_banner", "-nostdin", "-v", "error", "-y",
        "-protocol_whitelist", "file", "-f", "mov", "-i", str(source),
        "-f", "lavfi", "-i", "anullsrc=channel_layout=stereo:sample_rate=44100",
        "-map", "0:v:0", "-map", "1:a:0",
        "-c:v", "copy", "-c:a", "aac", "-b:a", "96k", "-shortest",
        "-movflags", "+faststart", "-f", "mp4",
        str(out / "silent.mp4"),
    ]  # fmt: skip


async def prepare_clip(settings: Settings, clip: bytes, purpose: str) -> Prepared:
    """One still of the clip, its duration, its orientation and the clip with sound, for the Google Transcoder path (its
    templates make the ladder only). Raises TranscodeError for a clip that cannot be read or is too long for a Reel."""
    with tempfile.TemporaryDirectory(prefix="apparule-media-") as work:
        root = Path(work)
        source, out = root / "in.bin", root / "out"
        out.mkdir()
        source.write_bytes(clip)
        info = await probe(settings, source)
        if purpose == "reel" and info.duration > settings.reel_max_seconds + 0.5:
            raise TranscodeError(FAILED, f"longer than {settings.reel_max_seconds:g} s")
        try:
            code, _, err = await _run(
                settings.ffmpeg, poster_args(source, out, info, rungs(min(info.width, info.height), settings.top_rung)[0]), settings.transcode_timeout_seconds
            )
            poster = out / "poster.jpg"
            if code != 0 or not poster.is_file():
                raise TranscodeError(FAILED, err.strip() or f"ffmpeg exited {code}")
            prepared, content_type = clip, None
            if not info.has_audio:
                code, _, err = await _run(settings.ffmpeg, silent_track_args(source, out), settings.transcode_timeout_seconds)
                silent = out / "silent.mp4"
                if code != 0 or not silent.is_file():
                    raise TranscodeError(FAILED, err.strip() or f"ffmpeg exited {code}")
                prepared, content_type = silent.read_bytes(), "video/mp4"
        except FileNotFoundError as exc:
            raise TranscodeError(FAILED, "ffmpeg is missing") from exc
        return Prepared(poster.read_bytes(), max(1, round(info.duration * 1000)), prepared, content_type, info.width < info.height, min(info.width, info.height))
