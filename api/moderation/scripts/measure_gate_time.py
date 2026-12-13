"""The upload gate's time on one clip, measured through the real service on the deploy's own limits.

Two subcommands, both run inside the moderation image (WITH_MODEL=true) from /app. The figures MODEL_SECONDS_PER_FRAME and
DECODE_SECONDS_PER_GPX in app/config.py, and with them every frame and cut budget, come from this script's `run` (docs/flows/upload-gate.md section 7).

    gen  --out DIR [--photos DIR] [--only NAME,...] [--seconds N] [--noise N] [--soft PX] [--drift F] [--shake F]
         Writes the test clips as the upload gateway makes them (MPEG-4 in an MP4, -q:v 5, yuv420p, 30 fps).
         Scenes are crops of the photos in DIR (any *.jpg), or flat synthetic scenes when no photos are given.
         "hard" clips cut between still scenes; "drift" clips pan inside each scene, as a handheld camera does
         (--drift is the share of the crop's width a pan covers per second, --shake a random step of it every frame, --soft the blur in
         pixels that keeps a panning clip under the gateway's 100 MiB cap, --noise the sensor noise for the same reason).
         --seconds N cuts every named clip to N seconds (the file is NAME_<N>s.mp4). The names are the CLIPS table below.

    run  --clip FILE [--clip FILE ...] [--runs 3] [--label NAME] [--attempt N] [--pinned 1,5] [--out FILE.jsonl]
         Starts the service in this process (uvicorn, the real app, the real model), waits for /ready, sends one small
         untimed clip to warm it, then POSTs FILE to /v1/moderate --runs times. Per run it prints one JSON line:
         wall time of the request, time inside decode_video, time inside the classifier, frames decoded and scored, cuts,
         the verdict or error (status, code, reason), cgroup memory peak, load average, the busy share of the pinned and
         the other CPUs, and the pinned CPUs' clock.

Start the container with the deploy's limits (the Helm values of deploy/helm/values.yaml: 2 CPU, 2 Gi, MODEL_THREADS=2); `make measure-gate-time`
does it for a list of clips, one fresh container per clip, with run_matrix.sh. By hand:

    docker run --rm --cpus=2 --cpuset-cpus=1,5 --memory=2g --memory-swap=2g --network none \\
      -e CLASSIFIER=classifier.siglip:create -e TEST_MODE=false -e MODEL_THREADS=2 \\
      -v $PWD/scripts:/bench:ro -v $PWD/clips:/clips:ro -v $PWD/out:/out IMAGE \\
      python /bench/measure_gate_time.py run --clip /clips/H4.mp4 --out /out/results.jsonl

--cpuset-cpus names the CPUs the container may use: the two hyperthreads of one core (on this host 1,5) are what Cloud Run's 2 vCPU are
believed to be and give the slower, safer figure; two separate cores (2,3) give a faster one.
"""

import argparse
import glob
import http.client
import json
import math
import os
import sys
import threading
import time
import uuid
import zlib

FPS = 30
# name: (seconds, width, height, a cut every this many seconds (None: no cut), style)
CLIPS = {
    "L0": (120, 1280, 1280, None, "drift"),
    "N0": (120, 1280, 1280, None, "hard"),
    "H4": (120, 1280, 1280, 4.0, "hard"),
    "H3": (120, 1280, 1280, 3.0, "hard"),
    "H2": (120, 1280, 1280, 2.0, "hard"),
    "H1.6": (120, 1280, 1280, 1.6, "hard"),
    "D4": (120, 1280, 1280, 4.0, "drift"),
    "D3": (120, 1280, 1280, 3.0, "drift"),
    "D2": (120, 1280, 1280, 2.0, "drift"),
    "D1.6": (120, 1280, 1280, 1.6, "drift"),
    "D1.9": (120, 1280, 1280, 1.9, "drift"),
    "O60h": (60, 1280, 720, 4.0, "hard"),
    "O60d": (60, 1280, 720, 4.0, "drift"),
}
DRIFT_PER_SECOND = 0.02  # the camera pans this share of the crop's width every second
SOFT = 0.0  # a drifting shot's photo is blurred by this many pixels first, so its pans stay under the gateway's 100 MiB cap
SHAKE = 0.0007  # and wobbles by a random step of this share of it every frame
NOISE_FRAMES = 8


def photos_of(directory: str | None) -> list:
    import cv2
    import numpy as np

    pictures = []
    for path in sorted(glob.glob(os.path.join(directory or "", "*.jpg"))):
        picture = cv2.imread(path)
        if picture is not None:
            pictures.append(cv2.cvtColor(picture, cv2.COLOR_BGR2RGB))
    if pictures:
        return pictures
    for seed in range(12):
        scene = np.random.default_rng(seed)
        low = scene.integers(40, 200, (7, 7, 3)).astype(np.float32)
        picture = cv2.resize(low, (1400, 1400), interpolation=cv2.INTER_CUBIC)
        for _ in range(24):
            x, y = int(scene.integers(0, 1300)), int(scene.integers(0, 1300))
            colour = tuple(float(v) for v in scene.integers(30, 220, 3))
            cv2.rectangle(picture, (x, y), (x + int(scene.integers(40, 500)), y + int(scene.integers(30, 400))), colour, -1)
        pictures.append(np.clip(picture, 0, 255).astype(np.uint8))
    return pictures


def fold(value: float, high: float) -> float:
    """value reflected back and forth inside [0, high]."""
    if high <= 0:
        return 0.0
    m = value % (2 * high)
    return m if m <= high else 2 * high - m


class Shot:
    """One continuous take: a crop window on a photo, still or drifting, with its own colour balance."""

    def __init__(self, rng, photos, width: int, height: int, style: str):
        import numpy as np

        photo = photos[int(rng.integers(len(photos)))]
        if rng.random() < 0.5:
            photo = photo[:, ::-1]
        self.photo = np.ascontiguousarray(photo)
        if style == "drift" and SOFT:
            import cv2

            self.photo = cv2.GaussianBlur(self.photo, (0, 0), SOFT)
        ph, pw = self.photo.shape[:2]
        aspect = width / height
        self.cw = float(rng.uniform(0.55, 0.8)) * min(pw, ph * aspect)
        self.ch = self.cw / aspect
        self.room = (pw - self.cw, ph - self.ch)
        self.start = (float(rng.uniform(0, self.room[0])), float(rng.uniform(0, self.room[1])))
        angle = float(rng.uniform(0, 2 * math.pi))
        self.direction = (math.cos(angle), math.sin(angle))
        self.speed = DRIFT_PER_SECOND * self.cw if style == "drift" else 0.0
        self.jitter = SHAKE * self.cw if style == "drift" else 0.0
        self.shake = [0.0, 0.0]
        gain = rng.uniform(0.8, 1.2, 3)
        offset = rng.uniform(-15, 15)
        values = np.arange(256, dtype=np.float32)[:, None] * gain[None, :] + offset
        self.table = np.clip(values, 0, 255).astype(np.uint8).reshape(256, 1, 3)
        self.width, self.height = width, height
        self.still = None
        self.rng = rng

    def frame(self, seconds: float):
        import cv2
        import numpy as np

        if self.speed == 0 and self.still is not None:
            return self.still
        if self.jitter:
            for axis in (0, 1):
                self.shake[axis] = float(np.clip(self.shake[axis] + self.rng.normal(0, self.jitter), -0.01 * self.cw, 0.01 * self.cw))
        travelled = self.speed * seconds
        x = fold(self.start[0] + travelled * self.direction[0], self.room[0]) + self.shake[0]
        y = fold(self.start[1] + travelled * self.direction[1], self.room[1]) + self.shake[1]
        x = min(max(x, 0.0), self.room[0])
        y = min(max(y, 0.0), self.room[1])
        sx, sy = self.width / self.cw, self.height / self.ch
        matrix = np.array([[sx, 0, -x * sx], [0, sy, -y * sy]], dtype=np.float32)
        picture = cv2.warpAffine(self.photo, matrix, (self.width, self.height), flags=cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)
        picture = cv2.LUT(picture, self.table)
        if self.speed == 0:
            self.still = picture
        return picture


def write_clip(path: str, name: str, photos: list, noise_levels: int = 5, length: int | None = None) -> dict:
    import av
    import cv2
    import numpy as np

    seconds, width, height, every, style = CLIPS[name]
    seconds = length or seconds
    rng = np.random.default_rng(zlib.crc32(name.encode()))
    noise = [rng.integers(0, noise_levels, (height, width, 3), dtype=np.uint8) for _ in range(NOISE_FRAMES)]
    total = seconds * FPS
    bounds = {0}
    if every:
        step = every * FPS
        bounds = {round(k * step) for k in range(int(total / step) + 1) if round(k * step) < total}
    container = av.open(path, "w", format="mp4", options={"movflags": "+faststart"})
    stream = container.add_stream("mpeg4", rate=FPS)
    stream.width, stream.height, stream.pix_fmt = width, height, "yuv420p"
    stream.codec_context.options = {"flags": "+qscale", "global_quality": str(5 * 118)}
    shot, shot_start, cuts = None, 0, 0
    for i in range(total):
        if shot is None or i in bounds:
            shot, shot_start = Shot(rng, photos, width, height, style), i
            cuts += 1 if i else 0
        picture = cv2.add(shot.frame((i - shot_start) / FPS), noise[i % NOISE_FRAMES])
        for packet in stream.encode(av.VideoFrame.from_ndarray(picture, format="rgb24")):
            container.mux(packet)
    for packet in stream.encode():
        container.mux(packet)
    container.close()
    return {
        "clip": name,
        "seconds": seconds,
        "width": width,
        "height": height,
        "fps": FPS,
        "cut_every": every,
        "style": style,
        "noise_levels": noise_levels,
        "scene_changes": cuts,
        "bytes": os.path.getsize(path),
    }


def gen(args) -> int:
    global DRIFT_PER_SECOND, SHAKE, SOFT
    DRIFT_PER_SECOND, SHAKE, SOFT = args.drift, args.shake, args.soft
    photos = photos_of(args.photos)
    names = args.only.split(",") if args.only else list(CLIPS)
    unknown = [n for n in names if n not in CLIPS]
    if unknown:
        print("unknown clips", unknown, file=sys.stderr)
        return 1
    os.makedirs(args.out, exist_ok=True)
    for name in names:
        started = time.monotonic()
        label = f"{name}_{args.seconds}s" if args.seconds else name
        info = write_clip(os.path.join(args.out, f"{label}.mp4"), name, photos, args.noise, args.seconds)
        info["clip"] = label
        info["generated_s"] = round(time.monotonic() - started, 1)
        info["photos"] = len(photos)
        print(json.dumps(info), flush=True)
        with open(os.path.join(args.out, f"{label}.json"), "w") as fh:
            json.dump(info, fh)
    return 0


# ---- run -------------------------------------------------------------------------------------------------


def read_cpu_times() -> dict[int, tuple[int, int]]:
    out = {}
    for line in open("/proc/stat"):
        if line.startswith("cpu") and line[3].isdigit():
            parts = line.split()
            values = [int(v) for v in parts[1:9]]
            idle = values[3] + values[4]
            out[int(parts[0][3:])] = (sum(values), idle)
    return out


def busy_share(before: dict, after: dict, cpus: list[int]) -> float | None:
    total = sum(after[c][0] - before[c][0] for c in cpus if c in after)
    idle = sum(after[c][1] - before[c][1] for c in cpus if c in after)
    return round(100 * (total - idle) / total, 1) if total > 0 else None


def clock_mhz(cpus: list[int]) -> float | None:
    values, current = [], None
    for line in open("/proc/cpuinfo"):
        if line.startswith("processor"):
            current = int(line.split(":")[1])
        elif line.startswith("cpu MHz") and current in cpus:
            values.append(float(line.split(":")[1]))
    return round(sum(values) / len(values)) if values else None


def package_temp() -> float | None:
    for zone in sorted(glob.glob("/sys/class/thermal/thermal_zone*")):
        try:
            if open(zone + "/type").read().strip() == "x86_pkg_temp":
                return int(open(zone + "/temp").read()) / 1000
        except OSError:
            pass
    return None


def cgroup(name: str) -> str | None:
    try:
        return open("/sys/fs/cgroup/" + name).read().strip()
    except OSError:
        return None


def mem_stat(key: str) -> int | None:
    for line in (cgroup("memory.stat") or "").splitlines():
        if line.startswith(key + " "):
            return round(int(line.split()[1]) / 2**20)
    return None


def multipart(paths: list[str]) -> tuple[bytes, str]:
    boundary = uuid.uuid4().hex
    body = f'--{boundary}\r\nContent-Disposition: form-data; name="kind"\r\n\r\nvideo\r\n'.encode()
    for path in paths:
        with open(path, "rb") as fh:
            data = fh.read()
        body += f'--{boundary}\r\nContent-Disposition: form-data; name="items"; filename="clip.mp4"\r\nContent-Type: video/mp4\r\n\r\n'.encode() + data + b"\r\n"
    return body + f"--{boundary}--\r\n".encode(), boundary


def post(port: int, body: bytes, boundary: str) -> tuple[int, dict]:
    connection = http.client.HTTPConnection("127.0.0.1", port, timeout=300)
    connection.request("POST", "/v1/moderate", body=body, headers={"Content-Type": f"multipart/form-data; boundary={boundary}", "Content-Length": str(len(body))})
    response = connection.getresponse()
    raw = response.read()
    connection.close()
    try:
        return response.status, json.loads(raw)
    except ValueError:
        return response.status, {"raw": raw[:200].decode("latin1")}


def run(args) -> int:
    sys.path.insert(0, os.getcwd())
    import uvicorn

    from app.config import get_settings
    from app.main import app
    from classifier import siglip
    from gate import media as media_mod

    settings = get_settings()
    stats = {"decode_s": 0.0, "decoded": 0, "cuts": None, "classify_s": 0.0, "classified": 0, "calls": 0}

    decode_video = media_mod.decode_video

    def timed_decode(data, policy, sample_phase=None, seconds_left=None, pixels_left=None):
        started = time.monotonic()
        try:
            item = decode_video(data, policy, sample_phase=sample_phase, seconds_left=seconds_left, pixels_left=pixels_left)
        finally:
            stats["decode_s"] += time.monotonic() - started
        stats["decoded"] += len(item.frames)
        stats["cuts"] = (stats["cuts"] or 0) + item.cuts
        return item

    media_mod.decode_video = timed_decode

    classify = siglip.SiglipClassifier.classify

    def timed_classify(self, frames):
        started = time.monotonic()
        try:
            return classify(self, frames)
        finally:
            stats["classify_s"] += time.monotonic() - started
            stats["classified"] += len(frames)
            stats["calls"] += 1

    siglip.SiglipClassifier.classify = timed_classify

    config = uvicorn.Config(app, host="127.0.0.1", port=settings.port, log_config=None, access_log=False)
    server = uvicorn.Server(config)
    threading.Thread(target=server.run, daemon=True).start()
    deadline = time.monotonic() + 400
    while time.monotonic() < deadline:
        try:
            probe = http.client.HTTPConnection("127.0.0.1", settings.port, timeout=5)
            probe.request("GET", "/ready")
            if probe.getresponse().status == 200:
                break
        except OSError:
            pass
        time.sleep(1)
    else:
        print("service never became ready", file=sys.stderr)
        return 1

    pinned = [int(c) for c in args.pinned.split(",")] if args.pinned else []
    others = [c for c in read_cpu_times() if c not in pinned]

    warm = os.path.join("/tmp", "warm.mp4")
    if not os.path.exists(warm):
        CLIPS["WARM"] = (4, 640, 360, 2.0, "drift")
        write_clip(warm, "WARM", photos_of(None))
    body, boundary = multipart([warm])
    warm_status, warm_body = post(settings.port, body, boundary)
    print("warm-up", warm_status, warm_body.get("outcome") or warm_body.get("error"), flush=True)

    body, boundary = multipart(args.clip)
    results = []
    for index in range(args.runs):
        for key in ("decode_s", "classify_s"):
            stats[key] = 0.0
        stats.update({"decoded": 0, "cuts": None, "classified": 0, "calls": 0})
        cpu_before, load_before = read_cpu_times(), os.getloadavg()
        started = time.monotonic()
        status, answer = post(settings.port, body, boundary)
        wall = time.monotonic() - started
        cpu_after, load_after = read_cpu_times(), os.getloadavg()
        error = answer.get("error") if isinstance(answer, dict) else None
        record = {
            "label": args.label,
            "attempt": args.attempt,
            "clip": "+".join(os.path.basename(c) for c in args.clip),
            "run": index + 1,
            "wall_s": round(wall, 2),
            "decode_s": round(stats["decode_s"], 2),
            "classify_s": round(stats["classify_s"], 2),
            "model_s_per_frame": round(stats["classify_s"] / stats["classified"], 3) if stats["classified"] else None,
            "frames_decoded": stats["decoded"],
            "frames_scored": stats["classified"],
            "cut_frames": stats["cuts"],
            "status": status,
            "outcome": answer.get("outcome") if status == 200 else None,
            "error": (error or {}).get("code"),
            "reason": ((error or {}).get("details") or {}).get("reason"),
            "load1_before": round(load_before[0], 2),
            "load1_after": round(load_after[0], 2),
            "pinned_busy_pct": busy_share(cpu_before, cpu_after, pinned),
            "other_busy_pct": busy_share(cpu_before, cpu_after, others),
            "mhz_pinned": clock_mhz(pinned),
            "temp_c": package_temp(),
            "mem_peak_mib": round(int(cgroup("memory.peak")) / 2**20) if cgroup("memory.peak") else None,
            "mem_limit_mib": round(int(cgroup("memory.max")) / 2**20) if (cgroup("memory.max") or "max").isdigit() else None,
            "mem_anon_mib": mem_stat("anon"),
            "mem_file_mib": mem_stat("file"),
            "oom_kills": (cgroup("memory.events") or "").count("oom_kill 1"),
            "cpus_visible": len(os.sched_getaffinity(0)),
            "threads": settings.model_threads,
            "t": time.strftime("%H:%M:%S"),
        }
        results.append(record)
        line = json.dumps(record)
        print("RESULT " + line, flush=True)
        if args.out:
            with open(args.out, "a") as fh:
                fh.write(line + "\n")
    server.should_exit = True
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)
    g = sub.add_parser("gen")
    g.add_argument("--out", required=True)
    g.add_argument("--photos")
    g.add_argument("--only")
    g.add_argument("--seconds", type=int, help="cut the named clips to this length (the file is NAME_<seconds>s.mp4)")
    g.add_argument("--drift", type=float, default=DRIFT_PER_SECOND)
    g.add_argument("--shake", type=float, default=SHAKE)
    g.add_argument("--soft", type=float, default=SOFT)
    g.add_argument("--noise", type=int, default=5, help="sensor noise: each sample gets 0 to NOISE-1 added (the gateway's 100 MiB cap needs less on the largest clips)")
    r = sub.add_parser("run")
    r.add_argument("--clip", required=True, action="append", help="a clip to send; repeat it to send several in one request")
    r.add_argument("--runs", type=int, default=3)
    r.add_argument("--label", default="")
    r.add_argument("--attempt", type=int, default=1, help="1 for a first take; a take repeated because the host was busy counts up")
    r.add_argument("--pinned", default="", help="CPUs the container is pinned to, to tell their busy share from the others'")
    r.add_argument("--out")
    args = parser.parse_args()
    return gen(args) if args.command == "gen" else run(args)


if __name__ == "__main__":
    sys.exit(main())
