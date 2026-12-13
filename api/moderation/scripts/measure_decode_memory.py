"""The decode child's worst-case address space, measured the way the service starts it.

Writes the longest clip the gate accepts (Policy.clip_seconds, 20 s by default, which the frame budget holds at 2 frames a second; 30 fps,
1280 x 1280, the upload gateway's largest picture; MPEG-4 in an MP4, a cut every 4 s between four scenes) and decodes it in a child as
api/moderation does: `python -I`, the service's own environment and limits, the address-space
cap at VIDEO_DECODE_MEMORY_BYTES. The child reports its peak address space (VmPeak) and resident peak (VmHWM) once the frames are
saved. Exits 3 when the peak is over --percent of the cap (85 by default) or the clip is refused, 1 when the script itself broke.

    python scripts/measure_decode_memory.py [--percent 85] [--clip PATH]
"""

import argparse
import json
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
WIDTH = HEIGHT = 1280
FPS, SCENES, PER_SCENE = 30, 4, 4


def write_clip(path: str, seconds: int) -> None:
    import cv2
    import numpy as np

    rng = np.random.default_rng(7)
    pool = []
    for seed in range(SCENES):
        scene = np.random.default_rng(seed)
        low = scene.integers(40, 200, (6, 6, 3)).astype(np.float32)
        picture = cv2.resize(low, (WIDTH, HEIGHT), interpolation=cv2.INTER_CUBIC)
        for _ in range(16):
            x, y = int(scene.integers(0, WIDTH - 80)), int(scene.integers(0, HEIGHT - 60))
            colour = tuple(float(v) for v in scene.integers(30, 220, 3))
            cv2.rectangle(picture, (x, y), (x + int(scene.integers(30, WIDTH // 3)), y + int(scene.integers(20, HEIGHT // 3))), colour, -1)
        pool.append(np.clip(picture, 0, 255).astype(np.uint8))
    noise = [rng.integers(0, 5, (HEIGHT, WIDTH, 3), dtype=np.uint8) for _ in range(8)]
    writer = cv2.VideoWriter(path, cv2.VideoWriter_fourcc(*"mp4v"), FPS, (WIDTH, HEIGHT))
    if not writer.isOpened():
        raise SystemExit("cannot open a video writer")
    for i in range(seconds * FPS):
        scene = pool[(i // (PER_SCENE * FPS)) % SCENES]
        t = (i % (PER_SCENE * FPS)) / (PER_SCENE * FPS)
        picture = cv2.add(scene, noise[i % len(noise)])
        cv2.ellipse(picture, (int(WIDTH * (0.15 + 0.7 * t)), HEIGHT // 2), (WIDTH // 12, HEIGHT // 5), 0, 0, 360, (235, 200, 40), -1)
        writer.write(cv2.cvtColor(picture, cv2.COLOR_RGB2BGR))
    writer.release()


def child(clip: str, container: str, out: str, raw: str) -> int:
    """What api/moderation's decode child does (decode_worker.main), then reads its own peaks from /proc."""
    sys.path.insert(0, str(ROOT / "gate"))
    import decode_worker
    import numpy as np

    limits = json.loads(raw)
    started = time.monotonic()
    try:
        decode_worker.confine(limits)
        frames, facts = decode_worker.scan(clip, container, limits)
        np.savez(out, frames=frames)
    except decode_worker.Refused as exc:
        print(json.dumps({"ok": False, "error": exc.error, "message": exc.message}))
        return 0
    status = dict(line.split(":", 1) for line in Path("/proc/self/status").read_text().splitlines() if ":" in line)

    def kib(name: str) -> int:
        return int(status[name].split()[0]) * 1024

    print(json.dumps({"ok": True, **facts, "sampled": len(frames), "seconds_to_decode": round(time.monotonic() - started, 2), "vm_peak": kib("VmPeak"), "rss_peak": kib("VmHWM")}))
    return 0


def main() -> int:
    if len(sys.argv) > 1 and sys.argv[1] == "--child":
        return child(*sys.argv[2:6])
    parser = argparse.ArgumentParser()
    parser.add_argument("--percent", type=float, default=85.0, help="fail when the peak address space is over this share of the cap")
    parser.add_argument("--clip", help="measure this MP4 instead of the one this script writes")
    args = parser.parse_args()

    sys.path.insert(0, str(ROOT))
    from app.config import Settings, policy_of
    from gate import media

    policy = policy_of(Settings())
    cap = policy.video_decode_memory_bytes
    with tempfile.TemporaryDirectory(prefix="decode-memory-") as work:
        clip = args.clip or str(Path(work) / "longest.mp4")
        if not args.clip:
            started = time.monotonic()
            write_clip(clip, int(policy.clip_seconds))
            print(f"clip: {policy.clip_seconds:g} s, {FPS} fps, {WIDTH} x {HEIGHT}, {Path(clip).stat().st_size / 2**20:.1f} MiB, written in {time.monotonic() - started:.0f} s")
        done = subprocess.run(
            [sys.executable, "-I", str(Path(__file__).resolve()), "--child", clip, media.MP4, str(Path(work) / "frames.npz"), json.dumps(media.decode_limits(policy))],
            capture_output=True,
            env=media.CHILD_ENV,
            cwd=work,
            check=False,
        )
    lines = done.stdout.decode().strip().splitlines()
    if not lines:
        print(done.stderr.decode(), file=sys.stderr)
        print("decode child printed nothing", file=sys.stderr)
        return 1
    answer = json.loads(lines[-1])
    if not answer["ok"]:
        print(f"REFUSED {answer['error']}: {answer['message']}")
        return 3
    mib = 2**20
    share = 100.0 * answer["vm_peak"] / cap
    print(f"scored {answer['sampled']} frames ({answer['cut_frames']} next to cuts), decoded in {answer['seconds_to_decode']} s")
    peak, resident = answer["vm_peak"] / mib, answer["rss_peak"] / mib
    print(f"peak address space {peak:.0f} MiB of the {cap / mib:.0f} MiB cap = {share:.1f}% (limit {args.percent:g}%), peak resident {resident:.0f} MiB")
    if share > args.percent:
        print(f"FAIL: the longest accepted clip needs {share:.1f}% of the cap, over {args.percent:g}%")
        return 3
    print("OK: 1 clip read, within the limit")
    return 0


if __name__ == "__main__":
    sys.exit(main())
