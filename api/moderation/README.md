# Apparule moderation (`api/moderation`)

The upload gate's classifier service (Python, port 8084; ruling C25,
docs/flows/upload-gate.md). `api/uploads` calls `POST /v1/moderate` with the
cleaned files **before it stores anything**; the answer is a typed verdict:

| Outcome | Meaning | The person sees |
| --- | --- | --- |
| `allowed` | Passed every check for this kind of upload | Nothing; the upload continues |
| `refused_not_fashion` | Clearly not fashion | A plain reason and "try another photo" |
| `refused_unsure` | The model cannot tell | A plain reason and **Ask for Review** |
| `refused_unsafe` | Nudity or sexual content, gore, hate symbols | A plain reason, no appeal |

It keeps no state (no database, no Redis, no storage) and never writes the
bytes anywhere. The verdict's schema is
[`api/common/contract/moderation.verdict.schema.json`](../common/contract/moderation.verdict.schema.json).

## Routing by upload kind

| `kind` | Checks | Media |
| --- | --- | --- |
| `post`, `product` | fashion + safety | images |
| `video`, `show` | fashion + safety | images, videos (sampled frames) |
| `avatar`, `attachment` | safety only | images |

The two measurement photos never reach this service. A batch is judged by its
worst file (unsafe, then not fashion, then unsure). A video is decoded end to
end first: its length and frame count come from the frames, never from the
header. It is then sampled across its whole length at `VIDEO_SAMPLE_FPS` (at
most `VIDEO_MAX_FRAMES` frames); any unsafe frame refuses it, and it is refused
as not fashion when most frames are clearly not fashion. The gate never judges
part of a clip: one longer than `VIDEO_MAX_SECONDS` is `422 video_too_long`, and
one that stops decoding early or has a sampled frame that will not decode is
`422 undecodable_image`.

## The model seam

`classifier/__init__.py` defines `FashionClassifier`: `version`, `warm_up()`
and `classify(frames) -> list[FrameScores]` (a `fashion` probability and an
`unsafe` probability per category). Everything else (thresholds, frames,
routing, copy, versions) is the gate's. To plug a model in, add a module with
`create(settings)` and set `CLASSIFIER=package.module:create`. `CLASSIFIER=fake`
is a deterministic stand-in for tests and local `TEST_MODE`; the service
refuses to start with it unless `TEST_MODE=true`, and refuses to start with no
classifier at all.

The thresholds (`FASHION_ALLOW_MIN`, `FASHION_REFUSE_MAX`, `UNSAFE_REFUSE_MIN`)
are starting values to calibrate with the model; the policy version stored with
every decision changes with any of them.

## Layout

```
app/main.py        FastAPI: POST /v1/moderate, concurrency slots, error envelope
app/config.py      env config, the thresholds (Policy) and their version
app/auth.py        Cloud Run ID-token check (api/uploads only)
classifier/        FashionClassifier, the loader, the deterministic fake
gate/              routing (policy.py), frames (media.py), verdicts (service.py), copy (copy.py)
contract/ health/ telemetry/   shared service plumbing
tests/             pytest suite (flat-coloured images and clips; no model needed)
```

## Run

From the repo root (recommended): `make up`. Natively, `make run-moderation`
copies `.env.example` to `.env` when it is missing, installs the requirements
and starts the service on :8084.

## Test

From the repo root: `make verify-moderation` (pytest and ruff).
