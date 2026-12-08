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
| `capture` (the two measurement photos) | safety only | images |

A measurement photo is never judged for fashion (ruling C25), only for safety:
an unsafe one is `refused_unsafe` with its own retake sentence, and since a
safety-only kind is never unsure, it is never held for review. A batch is judged by its
worst file (unsafe, then not fashion, then unsure). An image is read for its
size from its header, and one over `IMAGE_MAX_PIXELS` (50 Mpx, as `api/uploads`
re-encodes under) is `413 file_too_large` before any pixel is decoded. A video is decoded end to
end in a child process (`gate/decode_worker.py`) before anything is judged, and
nothing the header says is believed:

- it must say how many frames it holds (zero or unknown is refused) and exactly
  that many must decode, with no corrupt frame and no more than one stream;
- its container must account for every byte of the file and its data must run
  to where the container says it ends (a truncated or padded clip is refused);
- its length is the span of the frames' presentation timestamps, which must
  increase, and its frame spacing must stay within `VIDEO_FPS_JITTER` of the
  median (a variable frame rate is refused);
- it is read twice: first without decoding, for the timestamp of every packet,
  so its final length is known before any frame is picked; then decoded end to
  end, and the timestamps the decoder produces must be the packets' own;
- it is scored by time over that final length: cut into equal slices (one per
  `1 / VIDEO_SAMPLE_FPS` seconds, 0.5 s by default, at most `VIDEO_MAX_FRAMES`),
  each slice scores the frame at a random time inside it, drawn afresh for every
  slice and every clip, so every part of the clip is covered and which frames
  are scored cannot be known in advance. A stretch of a second or more always
  holds a scored frame; one of half a second is scored in at least three runs
  in four;
- it is also scored at every cut, for safety only: each frame whose 16 x 16
  colour thumbnail differs from the last frame's by `VIDEO_CUT_THRESHOLD`. A cut
  new on the thumbnail (it differs from every scored frame's by
  `VIDEO_CUT_DISTINCT`) is scored and counts against `VIDEO_MAX_CUTS`. A cut that
  matches a scored frame on the thumbnail is compared with the nearest few at the
  size the classifier sees (shrunk to about 256 px, mean difference under 6 of
  255 and no patch of over 0.5% of the pixels moved by over 32): if it is the
  same picture it is left out, so grain or a re-encode does not make a repeat look
  new; if it is not, it is a lookalike (a model who has moved, or a frame built
  to match a safe one at 16 x 16) and is scored too, against a budget of its own,
  `MAX_REQUEST_FRAMES` less `VIDEO_MAX_FRAMES` less `VIDEO_MAX_CUTS` (120 by
  default). A stretch of one frame that starts with a cut is found wherever the
  clock falls, and a decoy flash repeated is one cut. More than either budget
  refuses the clip (`422 video_too_large`, `details.reason` `cuts`) rather than
  checking part of it. Only a stretch that fades in, is shorter than a slice and
  changes no thumbnail by the threshold can fall between the scored frames;
- frames are scored at no more than `VIDEO_FRAME_EDGE` pixels on the long side,
  and one request may score no more than `MAX_REQUEST_FRAMES` in all
  (`422 video_too_large`, `details.reason` `frames`); frames are classified in
  chunks of 8 and a request past `REQUEST_DEADLINE_SECONDS` is `503 busy`;
- a frame over `VIDEO_MAX_PIXELS` (width x height) is refused before any
  decoding; the decoder itself refuses a picture size in the stream past twice
  that before it allocates the frame; the frames decoded so far are capped at
  `VIDEO_MAX_DECODED_PIXELS` (6 Gpx, the longest clip `api/uploads` makes:
  120 s at 30 fps and 1280 x 1280); the decoding child may use no more than
  `VIDEO_DECODE_MEMORY_BYTES` of address space (`RLIMIT_AS`, enforced on Linux,
  not on macOS); and decoding is killed at `VIDEO_DECODE_SECONDS`
  (`422 video_too_large`);
- the demuxer is chosen from the magic bytes (MP4 only; `api/uploads`
  re-encodes every clip, whatever its container, to MP4 first) and may open
  only the file;
- a whole request is refused (`413 file_too_large`) when its body is over
  `MAX_REQUEST_BYTES`, before it is read, and the decodes of all its videos
  together are killed at `REQUEST_DEADLINE_SECONDS` (`422 video_too_large`,
  `details.reason` `deadline`), so one request cannot hold the classifier slot
  or the instance's memory for long.

Any unsafe frame refuses a video, and it is refused as not fashion when most
frames are clearly not fashion. The gate never judges part of a clip: one
longer than `VIDEO_MAX_SECONDS` is `422 video_too_long`, and one that breaks a
rule above is `422 undecodable_image`.

## The model

`classifier/__init__.py` defines `FashionClassifier`: `version`, `warm_up()`
and `classify(frames) -> list[FrameScores]` (a `fashion` probability and an
`unsafe` probability per category). Everything else (thresholds, frames,
routing, copy, versions) is the gate's. To plug a model in, add a module with
`create(settings)` and set `CLASSIFIER=package.module:create`.
`CLASSIFIER=classifier.siglip:create` is the real one (SigLIP2 zero-shot
fashion score, Falconsai and SigLIP2 safety checks; pinned revisions, CPU,
Apache-2.0; see [THIRD_PARTY.md](THIRD_PARTY.md)). `CLASSIFIER=fake` is a
deterministic stand-in for tests and local `TEST_MODE`; the service refuses to
start with it unless `TEST_MODE=true`, and refuses to start with no classifier
at all or with weights it cannot load.

The real model needs `requirements-model.txt` (torch, transformers) and its
weights: `MODEL_CACHE_DIR` (default: the Hugging Face cache) holds them,
`python -m classifier.weights DIR` downloads the pinned revisions,
`MODEL_OFFLINE=true` forbids fetching at start (the image sets it), and
`MODEL_THREADS` sets the CPU threads. The image build (`WITH_MODEL=true`, the
default) installs both; `make up-moderation-model` runs it in compose.

The thresholds (`FASHION_ALLOW_MIN`, `FASHION_REFUSE_MAX`, `UNSAFE_REFUSE_MIN`)
are the model's calibration (0.70, 0.30 and 0.35); `classifier.siglip` refuses
to start on other values. The policy version stored with every decision
changes with any of them. The two measurement photos (`capture`) are judged on
a lower nudity cut, `CAPTURE_NUDITY_MARGIN` in `classifier/siglip.py`, with
its evidence in docs/flows/upload-gate.md section 7.

## Layout

```
app/main.py        FastAPI: POST /v1/moderate, concurrency slots, error envelope
app/config.py      env config, the thresholds (Policy) and their version
app/auth.py        Cloud Run ID-token check (api/uploads only)
classifier/        FashionClassifier, the loader, the real model (siglip.py), the deterministic fake
gate/              routing (policy.py), frames (media.py), verdicts (service.py), copy (copy.py)
contract/ health/ telemetry/   shared service plumbing
tests/             pytest suite (flat-coloured images and clips; no model weights needed)
```

## Run

From the repo root (recommended): `make up` (the fake classifier) or
`make up-moderation-model` (the real model). Natively, `make run-moderation`
copies `.env.example` to `.env` when it is missing, installs the requirements
and starts the service on :8084; `make run-moderation-model` runs the real one.

## Test

From the repo root: `make verify-moderation` (pytest and ruff).
