# Apparule media (`api/media`)

Video transcoding (Python, port 8085; docs/system-design.md §4, ruling C66).
No public ingress: HTTP serves only `/health` and `/ready`, and the work
arrives over Kafka on the shared bus's `cuelabs.requests` lane (consumer group
`apparule-media`). It keeps no store: a job carries a pointer to the uploaded
clip, and the answer goes back to `common` as `apparule.media.transcode_result`
with a pointer to the ladder.

| Event in | Answer out |
| --- | --- |
| `media.transcode_requested` | `ready` with the HLS prefix, poster and duration, or `failed` with `transcode_failed`, `unsupported_codec` or `provider_unavailable` |

The clip arrives already re-encoded by `api/uploads` (H.264, original audio as AAC, at most
20 s: ruling C64). The ffmpeg adapter (`TRANSCODER=ffmpeg`, compose and
self-host) makes the r2 ladder (`transcode/ffmpeg.py` LADDER, mirrored by the cuesoft-iac job templates): H.264 High
at CRF 21 capped per rung, rungs at a 1080, 720, 540 and 360 short edge (never enlarged), a keyframe every 2 s and 2 s
segments, the master playlist leading with the 540 rung (players start on the first variant), every name prefixed `r2`,
and `poster.jpg` (the still the person chose, when the job carries one),
under
`<prefix>/media/video/<post id>/`. The cloud edition (`TRANSCODER=gcp`) answers the same events
with the Google Transcoder API: the clip is copied to `TRANSCODER_RAW_BUCKET`, a job from the template `TRANSCODER_TEMPLATE`
writes to `TRANSCODER_HLS_BUCKET` and reports to Pub/Sub, whose push `POST /internal/transcoder/events` (a Google OIDC token
of `TRANSCODER_PUSH_ACCOUNT` for `INTERNAL_AUDIENCE`) makes the worker copy the ladder to `media/video/` and answer. The poster (the chosen cover, else one ffmpeg still) and the duration come from one read of the clip when the job is submitted; that read also adds a silent AAC track to a clip without sound (the template ladder carries audio, and a job on a silent clip fails as AudioMissing) and starts a portrait clip from `TRANSCODER_TEMPLATE_PORTRAIT` (rungs sized by width) when it is set, else from `TRANSCODER_TEMPLATE` (rungs sized by height); a clip 1080 or more on its
short edge takes `TRANSCODER_TEMPLATE_HD` or `TRANSCODER_TEMPLATE_PORTRAIT_HD` (the same ladder with a 1080 rung) when set. A template the Transcoder does not have (NOT_FOUND: the code deployed before cuesoft-iac applied the r2 templates) is logged as a warning and the job starts from the next: the same shape without the 1080 rung, then the pre-r2 production template (`TRANSCODER_TEMPLATE_FALLBACK`, `TRANSCODER_TEMPLATE_PORTRAIT_FALLBACK`; `apparule-hls-landscape` and `apparule-hls-portrait` by default), so either deploy order works. A source outside this environment's prefix, or
an output outside `media/video/`, is refused unread. Stories are not
transcoded: the re-encoded clip is the story.

## Layout

```
app/main.py        FastAPI + lifespan: consumer, producer
app/config.py      env config (top rung, Reel cap, timeouts)
transcode/         ffmpeg adapter (ladder, poster) and the job worker
kafka/ storage/ contract/ health/ telemetry/   shared service plumbing
tests/             pytest suite (real ffmpeg for the ladder tests)
```

## Run

`make verify-media` tests and lints it; `make check-video-pipeline` posts a real
clip through the running stack and plays the ladder.

## Live frames

`live/frames.py` is the sampler one live channel runs while it airs (`LIVE_FRAME_SECONDS`, 10): a still from the output (`live/grab.py`, ffmpeg) goes to
`api/moderation` as a `live_frame` (`live/gate.py`, `MODERATION_URL`, an ID token on Cloud Run). A frame the gate refuses stops the channel, then publishes
`live.state: cut` (`unsafe_frame`, with the decision id); `LIVE_GATE_SILENCE_SECONDS` (60) with no judged frame cuts it: as
`moderation_unreachable` when the gate failed to answer on any frame of that stretch (ours: no strike for the host), as `frame_unreadable` when every
frame was a failed grab (the host's picture cannot be read: a normal cut). The sample answer carries `judged`, `grab_failures` and `gate_failures`. The last three scored frames stay under `live/<stream>/frames/` for the staff queue. The live channel worker that starts a sampler
per stream is not built yet.

## Re-encoding existing Reels

`backfill.py` moves Reels made before the r2 ladder onto it, from each Reel's own source clip, writing the new files
beside the old ones and `master.m3u8` last, so playback switches in one write and nothing in the database changes. It
is a dry run unless given `--apply`; `--prune --apply` later deletes the old ladder's files. The module docstring has
the staging and production commands.

## Scale to zero (R75)

On Cloud Run (`K_SERVICE` set) the service keeps no instance. api/common settles it (`POST /internal/settle`, an ID token for `INTERNAL_AUDIENCE` from `INTERNAL_INVOKERS`, `WAKE_MEDIA_URL` on common) after it publishes a transcode request, and the consumer drains inside that call and at cold start. After every result the service settles common (`WAKE_COMMON_URL`). The Transcoder's push wakes it through Pub/Sub.

`BUS_DRIVER=pubsub` (GCP; default `kafka`) swaps the bus: no `KAFKA_*`, no consumer, no drain at start or in `/internal/settle` (it stays as a route and answers `{"caught_up": true}`), no settle of common. A push subscription (filter `attributes.type = "apparule.media.transcode_requested"`) posts each request to `POST /internal/pubsub` (Google ID token for `INTERNAL_AUDIENCE` from `PUBSUB_PUSH_INVOKERS`; the Transcoder's own push account, `TRANSCODER_PUSH_ACCOUNT`, stays separate on `/internal/transcoder/events`). Results publish to `<PUBSUB_TOPIC_PREFIX>-results` (default `apparule`; project `PUBSUB_PROJECT`, else `GOOGLE_CLOUD_PROJECT`) with the envelope unchanged and attributes `type`, `request_id`, `schema_version`, `product`.
