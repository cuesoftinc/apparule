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
  `1 / VIDEO_SAMPLE_FPS` seconds, 0.5 s by default; a clip with more slices than
  `VIDEO_MAX_FRAMES` (40, so over 20 s) is refused as `422 video_too_long`, never
  sampled more thinly), each slice scores the frame at a random time inside it, drawn afresh for every
  slice and every clip, so every part of the clip is covered and which frames
  are scored cannot be known in advance. A stretch of a second or more always
  holds a scored frame; one of half a second is scored in at least three runs
  in four;
- it is also scored at every cut, for safety only: a frame is a cut when its
  64 x 64 colour picture differs from the last frame's by at least the larger of
  `VIDEO_CUT_THRESHOLD` (2 of 255) and `VIDEO_CUT_ADAPT` (3) times the median of
  the last 15 differences, and by at least `VIDEO_CUT_CEILING` (8) always, so a
  frame that keeps its neighbours' colours and changes their detail still moves
  it while a shaky or noisy clip raises its own baseline. A cut new on the
  16 x 16 thumbnail (it differs from every scored frame's by
  `VIDEO_CUT_DISTINCT`) is scored and counts against `VIDEO_MAX_CUTS`. A cut
  that matches a scored frame on the thumbnail is compared with the nearest 4
  scored frames at the exact size the classifier is given (`VIDEO_FRAME_EDGE`):
  it is left out only when it is near-identical to one (PSNR over 40 dB and no
  8 x 8 block whose mean difference is over 8 of 255), so grain or a re-encode
  does not make a repeat look new; otherwise it is a lookalike (a model who has
  moved, a patch added to a safe frame, a frame built to match a safe one at
  16 x 16) and is scored too, against a budget of its own, `MAX_REQUEST_FRAMES`
  less `VIDEO_MAX_FRAMES` less `VIDEO_MAX_CUTS` (19 by default). A stretch of
  one frame that starts with a cut is found wherever the clock falls, the frame
  before each cut and the frame after it are asked the same way (a patch in one
  of them is no cut itself), and a decoy flash repeated is one cut. More than either budget refuses the clip
  (`422 video_too_large`, `details.reason` `cuts`, whose sentence tells the
  uploader to trim the clip or use fewer cuts) rather than checking part of it. Only a stretch shorter than a slice that moves the 64 x 64 picture by
  less than the cut limit (a small patch in one frame, a fade) can fall between
  the scored frames;
- frames are scored at no more than `VIDEO_FRAME_EDGE` pixels on the long side,
  and one request may score no more than `MAX_REQUEST_FRAMES` (76) in all
  (`422 video_too_large`, `details.reason` `frames`); that budget and the decode
  budget are sized from the deadline, so the worst request they accept finishes
  inside `REQUEST_DEADLINE_SECONDS` less `DEADLINE_MARGIN` (the service refuses to
  start otherwise; figures and arithmetic in
  [the flow](../../docs/flows/upload-gate.md) section 7); frames are classified in
  chunks of 8 and a request past `REQUEST_DEADLINE_SECONDS` is `503 busy`;
- a frame over `VIDEO_MAX_PIXELS` (width x height) is refused before any
  decoding; the decoder itself refuses a picture size in the stream past twice
  that before it allocates the frame; the frames decoded so far are capped at
  `VIDEO_MAX_DECODED_PIXELS` (1.5 Gpx for a whole request's clips together; the
  longest clip the gate accepts, 20 s at 30 fps and 1280 x 1280, is 1 Gpx); the decoding child may use no more than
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
longer than `VIDEO_MAX_SECONDS` or than the frame budget holds (20 s) is `422 video_too_long`, and one that breaks a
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
`MODEL_OFFLINE=true` forbids fetching at start and turns the hub's own offline switch on (the image sets it with `HF_HUB_OFFLINE=1`), and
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
scripts/           measure_gate_time.py (the time per frame the budgets come from: make measure-gate-time),
                   measure_decode_memory.py (make check-decode-memory)
```

## Run

From the repo root (recommended): `make up` (the fake classifier) or
`make up-moderation-model` (the real model). Natively, `make run-moderation`
copies `.env.example` to `.env` when it is missing, installs the requirements
and starts the service on :8084; `make run-moderation-model` runs the real one.

## Test

From the repo root: `make verify-moderation` (pytest and ruff).
