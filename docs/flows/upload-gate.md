# Flow: The Upload Gate (ruling C25)

> Nothing reaches storage, a post or a thread until the gate has looked at it.
> The gate is a classifier service (`api/moderation`, Python, port 8084) that
> `api/uploads` calls with the cleaned files. A person sees a plain refusal,
> and for an unsure photo they can **Ask for Review**; staff answer it in the
> existing moderation queue. Preconditions: a signed-in designer composing a
> post, or either party attaching a photo to a request thread.

## 1. What is judged

| Upload | Gate kind | Checks |
| --- | --- | --- |
| Post photos (`POST /media/tickets`) | `post` | fashion and safety |
| Post videos | `video` | fashion and safety, on frames sampled by time |
| Show or product media | `show`, `product` | fashion and safety |
| Avatar | `avatar` | safety only |
| Thread attachment | `attachment` | safety only |
| The two measurement photos of a capture | none | skipped, never sent to the gate |

A batch is judged by its worst file (unsafe, then not fashion, then unsure).
An image's size is read from its header and one over `IMAGE_MAX_PIXELS` (50 Mpx,
what the gateway re-encodes under) is refused before any pixel is decoded:
`413 file_too_large` with `details.max_pixels`.

## 2. Outcomes

| Outcome | HTTP from `api/uploads` | The person sees | Appeal |
| --- | --- | --- | --- |
| `allowed` | continues to `tmp/` | nothing | n/a |
| `refused_not_fashion` | `422 refused_not_fashion` | "Not accepted", a plain reason, try another photo | no |
| `refused_unsure` | `422 refused_unsure` + `details.appeal_token` | "Not accepted", a plain reason, **Ask for Review** | once, 7 days |
| `refused_unsafe` | `422 refused_unsafe` | "Not accepted", a plain reason that never names the category | no |
| the gate is slow, down or answers badly | `503 service_unavailable`, `details.reason: moderation_unavailable` | "Uploads are temporarily unavailable" | n/a |

The gate **fails closed**: a 503 is never an allow. Every refusal carries
`details {outcome, index, decision_id}` where `index` is the first refused
photo in the batch. Copy lives in `api/moderation/gate/copy.py`; the web and
the app show the gateway's sentence as given.

## 3. The path of one upload

```mermaid
sequenceDiagram
    participant A as Web / app
    participant G as api/uploads
    participant M as api/moderation
    participant K as Kafka
    participant C as api/common
    A->>G: POST /v1/upload (ticket, images)
    G->>G: verify ticket, check, strip EXIF, re-encode
    G->>M: POST /v1/moderate {kind, files}
    M-->>G: verdict
    alt allowed
        G->>K: moderation.decided (allowed)
        G->>K: media.uploaded
        G-->>A: 202
    else refused
        opt refused_unsure
            G->>G: hold copies in review/, mint appeal token
        end
        G->>K: moderation.decided (refused)
        G-->>A: 422 refused_* (+ appeal_token)
    end
    K->>C: moderation.decided
    C->>C: upload_moderation row (scores and versions, never pixels)
```

`api/moderation` keeps no state and never writes the bytes anywhere. Only an
unsure refusal stores anything: the cleaned copies go to
`apparule/<env>/review/…` and wait for the appeal for `REVIEW_RETENTION_HOURS`
(default 168 h). The person's token is random; only its SHA-256 is stored.

## 4. Ask for Review

`POST /media/appeals {appeal_token}` (a signed-in account, 10 per hour).

| Case | Answer |
| --- | --- |
| First ask by the account that was refused | `200 {batch_id, status: "in_review", message}`; the ticket is spent, the batch waits, and a report (subject `upload`, reason `appeal`) joins the staff queue with a thumbnail of the held photo |
| Asked again while in review | the same `200`; asking twice is not an error |
| Unknown token, someone else's token, or a refusal with no appeal | `404 appeal_not_found` |
| Staff already answered | `409 appeal_closed` |
| The batch was replaced or its ticket used | `409 appeal_unavailable` |
| Past the retention window | `410 appeal_expired` |

Staff answer it with `POST /moderation/reports/{id}/action`:

| Action | Effect |
| --- | --- |
| `approve_upload` | the held photos move into the batch (`tmp/`), the batch is ready and the person can post |
| `dismiss` | the photos are refused and deleted |
| `suspend_account` | refused, deleted, and the account is suspended |

The sweep deletes the held copies of an appeal that can no longer be answered,
and any `review/` object older than 15 days whatever its row says.

`GET /media/batches/{id}` says where a refusal stands: `moderation {outcome,
message, appeal, can_appeal}` (`appeal` is `available`, `in_review`,
`approved`, `dismissed` or `expired`; `null` when the refusal can't be
appealed).

## 5. What the client does

1. Reserve and upload as before. A `422` with a gate code means **nothing was
   stored and nothing was posted**; the draft stays.
2. Mark the photo `details.index` as "Not accepted" and show the gateway's
   sentence under the grid. Post stays disarmed until that photo is removed.
3. For `refused_unsure` only, offer **Ask for Review**. A failed ask says so in
   place and can be tried again; once sent, the card says so and the photo
   still has to be removed (or approved by staff) before posting.
4. Removing the photo re-arms Post.

The web composer (`use-composer.ts`) and the app composer
(`composer_screen.dart`) behave the same. Their TEST_MODE stand-ins are the
web mock server (`web/src/mocks/upload-gate.ts`) and
`PostRepositoryFake.gateRefusals`.

## 6. Video

A video is decoded end to end in a child process the service can kill
(`gate/decode_worker.py`) before anything is judged, and nothing the header
says is believed:

| Rule | Refusal |
| --- | --- |
| The frame count must be known and equal to the frames that decode; one video stream and nothing else | `422 undecodable_image` |
| The container accounts for every byte (the MP4's boxes tile the file and its data ends where the container says; an AVI or any other container is not a video here) | `422 undecodable_image` |
| Length is the span of presentation timestamps; timestamps increase and spacing stays within `VIDEO_FPS_JITTER` of the median (no variable frame rate) | `422 undecodable_image` |
| Longer than `VIDEO_MAX_SECONDS` | `422 video_too_long` |
| A frame over `VIDEO_MAX_PIXELS` in the header, more than `VIDEO_MAX_DECODED_PIXELS` (6 Gpx: the longest clip the gateway makes, 120 s at 30 fps and 1280 x 1280) decoded in total, or decoding past `VIDEO_DECODE_SECONDS` | `422 video_too_large` (`details.reason`) |
| A picture size in the stream's own parameter sets past twice `VIDEO_MAX_PIXELS` (the header can say less): the decoder refuses it before it allocates the frame; the child may use no more than `VIDEO_DECODE_MEMORY_BYTES` of address space (Linux) | `422 undecodable_image` |
| Read first without decoding, for every packet's timestamp and position, so the final length is known before a frame is picked; then decoded end to end, and the decoder's timestamps must be the packets' | `422 undecodable_image` |
| Sampled by time over that final length: equal slices (one per `1 / VIDEO_SAMPLE_FPS` seconds, at most `VIDEO_MAX_FRAMES`), each scoring the frame at a random time inside it, drawn afresh for every slice and clip, so which frames are scored cannot be known in advance. One frame a slice: a stretch shorter than a slice (10 s in a 120 s clip) can fall between them, a stretch of two slices or more cannot. Plus up to a third as many frames again at the biggest cut in each equal share of the clip (decoy flashes in one place cannot crowd out a cut in another), scored for safety only | n/a |
| A body over `MAX_REQUEST_BYTES` (refused before it is read), or the videos of one request decoding past `REQUEST_DEADLINE_SECONDS` together | `413 file_too_large`; `422 video_too_large` (`details.reason` `deadline`) |

Before that, `api/uploads` re-encodes every clip (MP4, MOV, Matroska or WebM) to
MP4 with ffmpeg run confined, its output capped at the gate's byte limit
(`MAX_VIDEO_BYTES`; a clip that cannot be re-encoded under it is
`413 file_too_large`): the container is chosen from the magic bytes (MP4/MOV, Matroska/WebM
only) and forced with `-f`, `-protocol_whitelist file`, no data references out
of an MP4, a decoder pixel limit (8K UHD), no network, a read-only filesystem
except the job's temp directory, a stripped environment, and caps on memory and
CPU time (see `api/uploads/README.md`; `make check-video-sandbox` runs it for
real in the built image).

## 7. The model

Everything but the model is the gate's: routing, thresholds, frame sampling,
copy, versions, the appeal. The model is one seam, `FashionClassifier`
(`api/moderation/classifier`): `version`, `warm_up()` and `classify(frames) ->
list[FrameScores]`. `CLASSIFIER=classifier.siglip:create` runs the real one;
`CLASSIFIER=fake` is for tests and `TEST_MODE` only, and the service refuses to
start with it otherwise, with no classifier, or when the weights cannot be
loaded, so the gate never opens by accident.

| Part | What | Licence |
| --- | --- | --- |
| Fashion | `google/siglip2-base-patch16-256` zero-shot: 14 fashion against 14 non-fashion prompts (Nigerian and African attire, sketches, fabrics, hair and makeup, tailoring, runway, street, accessories included), log-sum-exp score | Apache-2.0 |
| Safety | `Falconsai/nsfw_image_detection` plus zero-shot SigLIP2 nudity, gore and hate prompts on the same image embedding | Apache-2.0 |

Both are pinned by revision (`classifier/siglip.py`), run on CPU (about 120 ms
a photo, 0.9 GB resident, one frame at a time so a score never depends on its
batch), and are fetched once at image build into `MODEL_CACHE_DIR` with
`MODEL_OFFLINE=true`, so nothing is downloaded at start. Weights are never
committed (`api/moderation/THIRD_PARTY.md`). `MODEL_THREADS` (default 4) sets
the CPU threads of one forward pass; give it the instance's CPU count.

The model's raw scores are bent monotonically into the 0 to 1 scores the gate
expects so the calibrated thresholds land exactly on its `FASHION_ALLOW_MIN`
0.70, `FASHION_REFUSE_MAX` 0.30 and `UNSAFE_REFUSE_MIN` 0.35. The service
refuses to start on any other values: they are the calibration, so changing
them means re-calibrating. A frame with any safety signal over its threshold
(each at 0.3 % false positives on the tuning images) is `refused_unsafe`.

Calibration was measured on a held-out test split of licence-recorded images
(218 fashion, 172 not fashion, 31 lawful unsafe proxies): AUC 0.990. On the
fashion score alone 202 of 218 fashion photos (92.7 %) pass and 3 of 172
non-fashion (1.7 %). Through the whole gate, safety checks included, 198 of 218
fashion photos (90.8 %) are allowed: 4 (1.8 %) carry a safety flag and are
`refused_unsafe`, with no appeal (section 2); the other 16 are refused as unsure
(**Ask for Review**) or as not fashion. Holding a flagged fashion photo for
staff instead is not built: it needs its own outcome, an appeal path and queue
handling, and is the owner's decision. The evidence, the open gaps (a test set too small
to prove "under 1 % of fashion refused", thin Nigerian coverage, no lawful
photographic nudity set) and the per-category table are in the model review.
Re-tune the thresholds on the first labelled Apparule uploads.

The first request after a cold start waits for the model (about 5 s), and
uploads' `MODERATION_TIMEOUT_MS` is 10 s, so the service keeps one instance
warm (`min instances 1`) and its startup probe allows 60 s.

## 8. Audit

`apparule.moderation.decided` (schema
`api/common/contract/moderation.decided.schema.json`) records every decision:
outcome, reason, checks, model and policy versions, per-item scores, and for an
unsure refusal the appeal (token hash, held objects, expiry). Pixels are never
in an event or a row. Datadog service `apparule-api-moderation` carries the gate's
logs and traces; the log contract is the same as the other services'.
