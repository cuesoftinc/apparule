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
self-host) makes a master playlist, rungs at a 720 short edge (never enlarged)
then 480 and 360, 2 s segments, and `poster.jpg` (the still the person chose, when the job carries one),
under
`<prefix>/media/video/<post id>/`. The cloud edition answers the same events
with the Google Transcoder API. A source outside this environment's prefix, or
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
