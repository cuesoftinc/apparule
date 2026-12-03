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
| The container accounts for every byte (MP4 boxes tile the file, the data ends where the container says; AVI RIFF size equals the file) | `422 undecodable_image` |
| Length is the span of presentation timestamps; timestamps increase and spacing stays within `VIDEO_FPS_JITTER` of the median (no variable frame rate) | `422 undecodable_image` |
| Longer than `VIDEO_MAX_SECONDS` | `422 video_too_long` |
| A frame over `VIDEO_MAX_PIXELS`, more than `VIDEO_MAX_DECODED_PIXELS` decoded in total, or decoding past `VIDEO_DECODE_SECONDS` | `422 video_too_large` (`details.reason`) |
| Sampled by time in the same single pass at `VIDEO_SAMPLE_FPS`, at most `VIDEO_MAX_FRAMES` frames | n/a |

Before that, `api/uploads` re-encodes MKV and WebM to MP4 with ffmpeg run
confined: the container is chosen from the magic bytes (MP4/MOV, Matroska/WebM
only) and forced with `-f`, `-protocol_whitelist file`, no network, a
read-only filesystem except the job's temp directory, and a stripped
environment (see `api/uploads/README.md`).

## 7. The model seam

Everything but the model is built: routing, thresholds, frame sampling, copy,
versions, the appeal. `FashionClassifier` (`api/moderation/classifier`) is the
seam: `version`, `warm_up()` and `classify(frames) -> list[FrameScores]`. Set
`CLASSIFIER=package.module:create`; `CLASSIFIER=fake` is for tests and
`TEST_MODE` only, and the service refuses to start with it otherwise or with no
classifier at all, so the gate never opens by accident. The thresholds
(`FASHION_ALLOW_MIN`, `FASHION_REFUSE_MAX`, `UNSAFE_REFUSE_MIN`) are starting
values to calibrate with the model; the policy version stored with every
decision changes with any of them.

## 8. Audit

`apparule.moderation.decided` (schema
`api/common/contract/moderation.decided.schema.json`) records every decision:
outcome, reason, checks, model and policy versions, per-item scores, and for an
unsure refusal the appeal (token hash, held objects, expiry). Pixels are never
in an event or a row. Datadog service `apparule-api-moderation` carries the gate's
logs and traces; the log contract is the same as the other services'.
