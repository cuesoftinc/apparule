"""Re-encode existing Reels onto the r2 ladder (transcode/ffmpeg.py LADDER; cuesoft-iac projects/apparule/media.ts).

Dry run by default: it lists what it would do and changes nothing. With --apply, for each Reel under
<STORAGE_PREFIX>/media/video/<post id>/ whose master playlist is not yet r2, it reads the Reel's own source clip
(<STORAGE_PREFIX>/media/source/<post id>/), encodes the r2 ladder, writes the new files beside the old ones (every r2
name is new, so no file a CDN or a player holds changes), and writes master.m3u8 last, so a viewer switches from the
old ladder to the new one in a single write. Nothing in the database changes: the Reel keeps its folder, poster and
length. --prune then deletes the old ladder's files from Reels already on r2 (run it at least one playback-token
lifetime, 15 minutes, after the switch).

    --encoder transcoder  the Google Transcoder with the r2 job templates (TRANSCODER_TEMPLATE*, applied by
                          cuesoft-iac first); the job carries no job_id label, so the media worker ignores its
                          Pub/Sub notification and this script waits for it
    --encoder ffmpeg      the same ladder encoded on this machine (needs ffmpeg), uploaded

Run from api/media with the environment's settings from Doppler (STORAGE_BUCKET, STORAGE_PREFIX, KAFKA_BROKERS) and,
for the Transcoder, the two work buckets the service's Cloud Run env carries; for example on staging:

    export TRANSCODER_RAW_BUCKET=sandbox-e306a-media-raw TRANSCODER_HLS_BUCKET=sandbox-e306a-media-hls
    doppler run --project apparule --config stg -- .venv/bin/python backfill.py
    doppler run --project apparule --config stg -- .venv/bin/python backfill.py --apply --limit 1
    doppler run --project apparule --config stg -- .venv/bin/python backfill.py --apply
    doppler run --project apparule --config stg -- .venv/bin/python backfill.py --prune --apply

and on production (config prd, buckets apparule-website-media-raw and apparule-website-media-hls) the same, once
staging plays back. Jobs start from the r2 templates (--templates, apparule-hls-r2 by default, with -landscape,
-portrait and -1080). It needs Application Default Credentials that may read and write the main bucket and, for the
Transcoder, the raw and HLS buckets and transcoder.jobs.create.
"""

from __future__ import annotations

import argparse
import asyncio
import logging
import os
import sys
import time
import uuid
from collections.abc import Iterable
from dataclasses import dataclass

from app.config import Settings
from transcode.ffmpeg import CONTENT_TYPES, LADDER_VERSION, TranscodeError, make_ladder, prepare_clip
from transcode.gcp import MASTER, template_for

log = logging.getLogger("backfill")

# The old ladder's names: hls-<rung>.m3u8 and its segments (Transcoder), v<n>.m3u8 and v<n>_<i>.ts (ffmpeg).
KEEP = {"poster.jpg", "upload-poster.jpg"}


@dataclass(frozen=True)
class Reel:
    post: str
    folder: str  # <prefix>/media/video/<post>/
    source: str | None  # the Reel's own clip, or None when it is gone
    files: tuple[str, ...]  # names in the folder
    on_r2: bool


def is_r2(master: str) -> bool:
    """Whether a master playlist names the r2 ladder's variants."""
    return any(line.startswith((f"{LADDER_VERSION}-", f"{LADDER_VERSION}_")) for line in master.splitlines())


def stale(files: Iterable[str]) -> list[str]:
    """The old ladder's files in a folder already on r2: every playlist and segment not named for r2."""
    return sorted(f for f in files if f not in KEEP and f != MASTER and not f.startswith((f"{LADDER_VERSION}-", f"{LADDER_VERSION}_")) and f.endswith((".m3u8", ".ts")))


def master_last(names: Iterable[str]) -> list[str]:
    """The order files are written in: every variant and segment, then the master that points a player at them."""
    names = list(names)
    return sorted(n for n in names if n != MASTER) + ([MASTER] if MASTER in names else [])


class Bucket:
    """The main bucket, by key."""

    def __init__(self, name: str):
        from google.cloud import storage

        self._client = storage.Client()
        self._bucket = self._client.bucket(name)
        self.name = name

    def names(self, prefix: str) -> list[str]:
        return [b.name for b in self._client.list_blobs(self._bucket, prefix=prefix)]

    def folders(self, prefix: str) -> list[str]:
        pages = self._client.list_blobs(self._bucket, prefix=prefix, delimiter="/")
        for _ in pages:
            pass
        return sorted(pages.prefixes)

    def get(self, key: str) -> bytes:
        return self._bucket.blob(key).download_as_bytes()

    def put(self, key: str, data: bytes, content_type: str) -> None:
        self._bucket.blob(key).upload_from_string(data, content_type=content_type)

    def delete(self, key: str) -> None:
        self._bucket.blob(key).delete()


def find(bucket: Bucket, prefix: str, only: list[str]) -> list[Reel]:
    root = f"{prefix}/media/video/"
    folders = [f"{root}{p}/" for p in only] if only else bucket.folders(root)
    reels = []
    for folder in folders:
        post = folder.removeprefix(root).strip("/")
        try:
            uuid.UUID(post)
        except ValueError:
            continue
        files = tuple(k.removeprefix(folder) for k in bucket.names(folder))
        if MASTER not in files:
            continue
        sources = bucket.names(f"{prefix}/media/source/{post}/")
        on_r2 = is_r2(bucket.get(folder + MASTER).decode(errors="replace"))
        reels.append(Reel(post, folder, sources[0] if sources else None, files, on_r2))
    return reels


async def encode_ffmpeg(settings: Settings, clip: bytes) -> dict[str, tuple[bytes, str]]:
    ladder = await make_ladder(settings, clip, "reel")
    return {name: body for name, body in ladder.files.items() if name != "poster.jpg"}


async def encode_transcoder(settings: Settings, reel: Reel, clip: bytes, timeout: float) -> dict[str, tuple[bytes, str]]:
    from transcode.gcp import GcsBlobs, RestTranscoderApi, TemplateMissing

    api = RestTranscoderApi(settings.transcoder_project, settings.transcoder_location)
    blobs = GcsBlobs()
    prepared = await prepare_clip(settings, clip, "reel")
    work = f"{settings.storage_prefix.rstrip('/')}/backfill-{LADDER_VERSION}/{reel.post}/"
    raw, hls = settings.transcoder_raw_bucket, settings.transcoder_hls_bucket
    await blobs.put(raw, work + "source", prepared.clip, prepared.content_type or "video/mp4")
    # No job_id label: the media worker's Pub/Sub push ignores this job (gcp.py on_job), and this script waits for it.
    labels = {"post_id": reel.post, "backfill": LADDER_VERSION}
    # Unlike the worker, no fallback to the old templates: re-encoding onto the old ladder would gain nothing.
    try:
        name = await api.create_job(template_for(settings, prepared), f"gs://{raw}/{work}source", f"gs://{hls}/{work}", labels)
    except TemplateMissing as exc:
        raise SystemExit(f"{exc}: apply the r2 templates (cuesoft-iac fix/apparule/video-ladder) before the backfill") from exc
    log.info("transcoder job %s for %s", name, reel.post)
    started = time.monotonic()
    while True:
        job = await api.get_job(name)
        if job.get("state") == "SUCCEEDED":
            break
        if job.get("state") == "FAILED":
            raise TranscodeError("transcode_failed", str(job.get("error"))[:300])
        if time.monotonic() - started > timeout:
            raise TranscodeError("transcode_failed", f"{name} still {job.get('state')} after {timeout:.0f} s")
        await asyncio.sleep(5)
    files = {}
    for key in await blobs.list(hls, work):
        rel = key.removeprefix(work)
        if rel and not rel.endswith("/"):
            suffix = "." + rel.rsplit(".", 1)[-1]
            files[rel] = (await blobs.get(hls, key), CONTENT_TYPES.get(suffix, "application/octet-stream"))
    if MASTER not in files or not is_r2(files[MASTER][0].decode(errors="replace")):
        raise TranscodeError("transcode_failed", "the job wrote no r2 master playlist: are the r2 templates applied?")
    return files


async def run(args: argparse.Namespace, settings: Settings) -> int:
    if args.encoder == "transcoder":
        if not (settings.transcoder_raw_bucket and settings.transcoder_hls_bucket):
            print("the Transcoder needs TRANSCODER_RAW_BUCKET and TRANSCODER_HLS_BUCKET")
            return 2
        t = args.templates
        settings = settings.model_copy(
            update={
                "transcoder_template": f"{t}-landscape",
                "transcoder_template_portrait": f"{t}-portrait",
                "transcoder_template_hd": f"{t}-landscape-1080",
                "transcoder_template_portrait_hd": f"{t}-portrait-1080",
            }
        )
    bucket = Bucket(settings.storage_bucket)
    prefix = settings.storage_prefix.rstrip("/")
    reels = find(bucket, prefix, args.post)
    print(f"{len(reels)} Reels under gs://{bucket.name}/{prefix}/media/video/ ({sum(r.on_r2 for r in reels)} already on {LADDER_VERSION})")
    if args.prune:
        for reel in reels:
            old = stale(reel.files) if reel.on_r2 else []
            if old:
                print(f"{reel.post}: {'deleting' if args.apply else 'would delete'} {len(old)} old files")
                for name in old if args.apply else []:
                    bucket.delete(reel.folder + name)
        return 0
    todo = [r for r in reels if not r.on_r2][: args.limit or None]
    failed = 0
    for reel in todo:
        if reel.source is None:
            print(f"{reel.post}: skipped, no source clip under {prefix}/media/source/{reel.post}/")
            failed += 1
            continue
        if not args.apply:
            print(f"{reel.post}: would re-encode {reel.source} with {args.encoder}")
            continue
        try:
            clip = bucket.get(reel.source)
            if args.encoder == "ffmpeg":
                files = await encode_ffmpeg(settings, clip)
            else:
                files = await encode_transcoder(settings, reel, clip, args.timeout)
        except TranscodeError as exc:
            print(f"{reel.post}: failed, {exc}")
            failed += 1
            continue
        for name in master_last(files):
            body, content_type = files[name]
            bucket.put(reel.folder + name, body, content_type)
        size = sum(len(b) for n, (b, _) in files.items() if n.endswith(".ts"))
        print(f"{reel.post}: on {LADDER_VERSION}, {len(files)} files, {size / 1e6:.2f} MB of segments")
    if not args.apply and todo:
        print("dry run: nothing changed; add --apply to re-encode")
    return 1 if failed else 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--apply", action="store_true", help="change the bucket; without it, only report")
    parser.add_argument("--encoder", choices=("transcoder", "ffmpeg"), default="transcoder")
    parser.add_argument("--post", action="append", default=[], help="only this post id (repeatable)")
    parser.add_argument("--limit", type=int, default=0, help="re-encode at most this many Reels")
    parser.add_argument("--prune", action="store_true", help="delete the old ladder's files from Reels already on r2")
    parser.add_argument("--templates", default=f"apparule-hls-{LADDER_VERSION}", help="the Transcoder job templates' common prefix")
    parser.add_argument("--timeout", type=float, default=900, help="seconds to wait for one Transcoder job")
    args = parser.parse_args(argv)
    logging.basicConfig(level=logging.INFO, format="%(message)s")
    # The script sends nothing over Kafka; the setting is only required by the service.
    os.environ.setdefault("KAFKA_BROKERS", "unused:9092")
    settings = Settings()  # type: ignore[call-arg]  # values come from the environment (Doppler)
    return asyncio.run(run(args, settings))


if __name__ == "__main__":
    sys.exit(main())
