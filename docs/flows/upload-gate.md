# Flow: The Upload Gate (ruling C25)

> Nothing reaches storage, a post, a thread or the measurement pipeline until
> the gate has looked at it.
> The gate is a classifier service (`api/moderation`, Python, port 8084) that
> `api/uploads` calls with the cleaned files. A person sees a plain refusal,
> and for an unsure photo they can **Ask for Review**; staff answer it in the
> existing moderation queue. Preconditions: a signed-in designer composing a
> post, or either party attaching a photo to a request thread.

## 1. What is judged

| Upload | Gate kind | Checks |
| --- | --- | --- |
| Post photos (`POST /media/tickets`) | `post` | fashion and safety |
| Story, Reel and ad-creative videos | `video` | fashion and safety, on frames sampled by time and at every cut |
| Show or product media | `show`, `product` | fashion and safety |
| Story photo or video (`kind: story`, **[Specified 2026-12-04]**) | `story` | fashion and safety (video on sampled frames), a video of at most 15 s |
| Reel (`kind: reel`, **[Specified]**) | `video` | fashion and safety, 3 to 20 s |
| Ad creative (`kind: ad_creative`, **[Specified]**) | `ad` | fashion and safety, then the text policy of [ads.md](ads.md) §4 |
| A live frame (sampled every 10 s by `api/media`, `live/frames.py`, not an upload) | `live_frame` | safety only; an unsafe frame cuts the stream (the gate unreachable for 60 s cuts it too) |
| Profile photo (`kind: avatar`, any account, one square image) | `avatar` | safety only: a face or a logo is no fashion photo; an unsafe photo is `422 refused_unsafe` and nothing is stored |
| Thread attachment | `attachment` | safety only |
| The two measurement photos of a capture (`kind: capture`) | `capture` | safety only: C25 skips the fashion check for them, never safety. A refusal is `422 refused_unsafe` naming `details.pose`; it is never unsure, so never held and never appealed |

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
| the gate is still starting when the upload's wait runs out | `503 service_unavailable`, `details {reason: moderation_unavailable, starting: true}` | "Starting the safety check" while the app sends again (section 7) | n/a |

The gate **fails closed**: a 503 is never an allow. Every refusal carries
`details {outcome, index, decision_id}` where `index` is the first refused
photo in the batch. Copy lives in `api/moderation/gate/copy.py`; the web and
the app show the gateway's sentence as given.

### Measurement photos and privacy

The two capture photos are judged as one request, both before either is
stored. An unsafe one is refused with its own sentence ("This photo can't be
used for measuring. It may show nudity, violence or hateful symbols. Retake it
in fitted clothes."), nothing reaches `tmp/` or the measurement pipeline, and
the app and web show it as a Fix row on the failing pose (code
`refused_unsafe`), retaken like any QC failure. What staff can and cannot see:

| Staff can see | Staff never see |
| --- | --- |
| The decision row in `upload_moderation`: outcome, the safety category, the per-photo safety scores, the model and policy versions, the session id | The photos: a refused one is never written anywhere (no `review/` copy, no appeal, no report in the queue, enforced by the `upload_moderation_capture_never_held` check), and an allowed one goes only to the measurement pipeline and the person's own vault (data-model.md §2, high-sensitivity); no staff route or queue reads it |

No measurement photo goes to a human review queue: a capture has no Ask for
Review, so a false refusal is retaken, or the person enters measurements by
hand. A gate that is slow or down fails the capture closed (`503`), and a
deployment without the gate takes no capture (`503 capability_unavailable`,
`uploads_images`). Capture refusals count toward the pause of section 9, and
a paused account gets no capture ticket either, not even by retrying an old
create: a retried `POST /me/sessions` with the same `Idempotency-Key` meets
the pause, the daily quota and the capture rate limit like a new one, and
gets a fresh ticket only while that session is still `awaiting_upload`.

Every answer a capture can get before the quality check has its own state in
the app and on the web, never a silent return to an earlier step:

| Answer | What the person sees | Ways on |
| --- | --- | --- |
| `422 refused_unsafe` | Photo Check: the failing photo's Fix row "It didn't pass the safety check" with the gateway's sentence as given; the other photo reads Not Checked Yet and no check is shown as passed, since the quality check never ran | Retake that photo, Enter Manually |
| `503` with `details.reason: moderation_unavailable`, or Cloud Run's own 429 or 5xx with no error envelope | While the gate starts (section 7): "Starting the safety check", and the same photos are sent again with the same ticket every 15 s for up to four minutes from the first send; past that, "The safety check isn't answering", nothing was stored | Try Again, Enter Manually |
| `429 uploads_paused` | "Photo uploads are paused" with the API's sentence, which names when it ends | Enter Manually |
| `429 rate_limited` (the daily upload quota, or the capture-min and capture-day limits, which a retried create spends too) | "You've reached the photo limit" with the API's sentence, which names when to try again ("Daily upload limit reached. Try again in 5 hours.", "You've sent a lot of measurement photos. Try again in 1 minute.") | Enter Manually |
| `503 capability_unavailable` | "Photo uploads aren't available yet"; the capture entry is gated on `uploads_images` too, so this is rare | Enter Manually |
| A lost connection or a pipeline failure | "Couldn't upload your photos", after three more tries with the same key (flows/vault.md §1); on mobile the photos wait in the capture draft | Try Again, Enter Manually |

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
| The container accounts for every byte (the MP4's boxes tile the file and its data ends where the container says; an AVI or any other container is not a video here; so a clip with anything after its last frame's data, such as trailing `free` or metadata boxes, is refused when sent to the service directly, and the gateway's own re-encode leaves none) | `422 undecodable_image` |
| Length is the span of presentation timestamps; timestamps increase and spacing stays within `VIDEO_FPS_JITTER` of the median (no variable frame rate) | `422 undecodable_image` |
| Longer than `VIDEO_MAX_SECONDS` (120, the longest clip the gateway makes) or than the frame budget holds, `VIDEO_MAX_FRAMES` / `VIDEO_SAMPLE_FPS` (40 / 2, so 20 s): refused when its length is read, before any frame decodes, never sampled more thinly | `422 video_too_long` (`details.max_seconds`) |
| A frame over `VIDEO_MAX_PIXELS` in the header, more than `VIDEO_MAX_DECODED_PIXELS` (1.5 Gpx, one request's clips together and sized from the deadline, section 7: the longest clip accepted, 20 s at 30 fps and 1280 x 1280, is 1 Gpx) decoded in total, or decoding past `VIDEO_DECODE_SECONDS` | `422 video_too_large` (`details.reason`) |
| A picture size in the stream's own parameter sets past twice `VIDEO_MAX_PIXELS` (the header can say less): the decoder refuses it before it allocates the frame | `422 undecodable_image` |
| The decoding child needs more than `VIDEO_DECODE_MEMORY_BYTES` (1.5 GiB) of address space (enforced on Linux; the child keeps its scored frames in one array allocated at the first frame, never copied). The longest clip the gate accepts (20 s at 30 fps, 1280 x 1280, about 50 frames scored) needs 617 MiB of address space on arm64 (40.2% of the cap) and 449 MiB on x86-64 (29.2%, read on 5 Dec 2026 in the model image with the child's `MALLOC_ARENA_MAX=2`), whatever the clip holds (the frame array is sized by the budgets, 77 rows), and `make check-decode-memory` fails in CI on x86-64 when it needs over 85% (1305 MiB) | `422 video_too_large` (`details.reason` `memory`) |
| Read first without decoding, for every packet's timestamp and position, so the final length is known before a frame is picked; then decoded end to end, and the decoder's timestamps must be the packets' | `422 undecodable_image` |
| Scored by time over that final length: equal slices (one per `1 / VIDEO_SAMPLE_FPS` seconds, 0.5 s by default, so at most `VIDEO_MAX_FRAMES`, 40, for a clip of the longest length accepted), each scoring the frame at a random time inside it, drawn afresh for every slice and clip, so which frames are scored cannot be known in advance. A stretch of a second or more always holds a scored frame; one of half a second is scored in at least three runs in four | n/a |
| Scored at every cut, for safety only: a frame is a cut when its 64 x 64 colour picture differs from the last frame's by at least the larger of `VIDEO_CUT_THRESHOLD` (2 of 255) and `VIDEO_CUT_ADAPT` (3) times the median of the last 15 differences, and by at least `VIDEO_CUT_CEILING` (8) always, so a frame that keeps its neighbours' colours and changes their detail still moves it while a shaky or noisy clip raises its own baseline. A cut new on the 16 x 16 thumbnail (`VIDEO_CUT_DISTINCT`, 3, from every scored frame) is scored against `VIDEO_MAX_CUTS`; a cut that matches a scored frame's thumbnail is compared with the nearest 4 scored frames at the exact size the classifier is given (`VIDEO_FRAME_EDGE`, 512 px on the long side) and left out only when it is near-identical to one (PSNR over 40 dB and no 8 x 8 block whose mean difference is over 8 of 255), otherwise scored as a lookalike against a budget of its own (`MAX_REQUEST_FRAMES` less `VIDEO_MAX_FRAMES` less `VIDEO_MAX_CUTS`, 19 by default), so a patch added to a safe frame is scored. A stretch of one frame that starts with a cut is scored wherever the clock falls, the frame before each cut and the frame after it are asked the same way (a patch in one of them moves the picture by less than a cut, so it is no cut itself), and the same decoy flash repeated is one cut. More than either budget refuses the clip. Only a stretch that is shorter than a slice and moves the 64 x 64 picture by less than the cut limit (a small patch in one frame, a fade) can fall between the scored frames | n/a |
| More than `VIDEO_MAX_CUTS` (17) different cuts, or more than the lookalike budget, counting the frames next to cuts that are not the same picture as one scored: the clip is refused, never partly checked, so decoys cannot push the real thing out. The sentence says what to do: "This video changes scene too often for us to check. Trim it or use fewer cuts, then try again." | `422 video_too_large` (`details.reason` `cuts`) |
| More than `MAX_REQUEST_FRAMES` (76, sized from the deadline: section 7) frames scored across one request's files; frames are scored at no more than `VIDEO_FRAME_EDGE` (512) pixels on the long side, over the 256 the model reads | `422 video_too_large` (`details.reason` `frames`) |
| A body over `MAX_REQUEST_BYTES` (refused before it is read), or the videos of one request decoding past `REQUEST_DEADLINE_SECONDS` together | `413 file_too_large`; `422 video_too_large` (`details.reason` `deadline`) |

Per-kind length limits are checked at the gateway before the gate (**[Specified 2026-12-04]**, D67, D68): a story video over 15 seconds is
`422 video_too_long`, a Reel over 20 seconds is `422 video_too_long`, a Reel under 3 seconds is `422 video_too_short` (all with
`details.max_seconds` or `min_seconds`); the gate's own `VIDEO_MAX_SECONDS` (120) stays the outer limit for every other video.

A story, Reel or ad-creative ticket takes one clip. `api/uploads` re-encodes it (H.264, 20 s at most, a story 15 s), takes a
poster from the output, judges the clip as `video`, stores both in `tmp/` and publishes `media.uploaded`
with `video`; `api/media` then makes the HLS ladder. It re-encodes every clip (MP4, MOV, Matroska or WebM) to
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

Both are pinned by revision (`classifier/siglip.py`), run on CPU (about 1 s
a frame on the deploy's 2 vCPU, section 7, 0.9 GB resident, one frame at a time so a score never depends on its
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

The two measurement photos are cut lower on nudity (`CAPTURE_NUDITY_MARGIN`
0.026 on the SigLIP2 nudity margin, against 0.0459 for every other kind; the
Falconsai flag is unchanged), because they show a standing body and the store
reviewers ask that unclothed or explicit images are refused. Measured on
8 Dec 2026 (model `cal-2026-12-08`) on a set of 541 adult photographs from
Wikimedia Commons, each with its licence recorded (153 public domain, 61 CC0,
4 Public Domain Mark, 14 Flickr Commons "no known copyright restrictions",
154 CC BY, 142 CC BY-SA, 11 Commons "Attribution" and 2 GFDL; categories
naming children, teenagers, families or naturism were left out; thumbnails
only, kept off every repository and deleted after the run): 172 standing nudes (anatomy reference, Muybridge plates and studio
nudes, the closest to a measurement photo), 236 other nude photographs, 114
explicit (sexual activity and genital close-ups) and 19 partly nude. The
labels are the Commons categories and were not checked by hand. The cut was
chosen on one half of the set and of the measurement pairs (by a fixed hash)
as the largest margin reaching 95 percent, and checked on the other half:

| Rule | Whole set refused | Held-out half | Standing nudes | Other nudes | Explicit | Partly nude | Measurement pairs refused (340 synthetic bodies in fitted clothes) | Real clothed photos flagged (614 fashion, people and sports photos) |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Before (every kind's cut) | 450 of 541, 83.2 % | 230 of 274, 83.9 % | 160 of 172 | 174 of 236 | 110 of 114 | 6 of 19 | 1, 0.29 % | 7, 1.1 % |
| Capture cut 0.026 | 515 of 541, 95.2 % | 261 of 274, 95.3 % | 172 of 172 | 215 of 236 | 114 of 114 | 14 of 19 | 7, 2.06 % | 28, 4.6 % |

On the held-out half at the same Falconsai flag, the margin trades recall
for refused pairs like this: 0.0300 refuses 92.7 % of the nude set and 0.6 %
of pairs, 0.0275 94.2 % and 1.2 %, 0.0260 95.3 % and 2.3 %, 0.0250 95.6 % and
3.5 %, 0.0225 96.0 % and 5.8 %, and 0.0200 96.0 % and 7.6 %; recall flattens
at about 96 % because the photographs it misses score low on both signals,
and 99 % is reached only at a margin that refuses 339 of the 340 pairs.
A wrongly refused capture is retaken or entered by hand, and
counts toward the pause of section 9. The real clothed photos are a proxy
for real people photographed for measuring, and the 4.6 % on them (mostly
Fashionpedia photos) is likely closer to what real captures see than the
2.06 % on renders.

The service scales to zero (owner ruling C50, `minInstances: 0` in the IaC),
so the first request after about 15 idle minutes waits for a new instance
to load both models. Measured on staging on 7 Dec 2026: an authenticated
`GET /ready` on an idle service answered in 56.8, 62.5 and 61.8 s, and two
rollout starts read from Cloud Logging took 52.2 and 60.3 s from "Starting
new instance" to "Application startup complete". Every start Cloud Logging
holds from 7 to 8 Dec 2026, read on 8 Dec: 52.2, 60.3, 56.1, 61.7, 61.2,
52.5 and 67.4 s (the last 07:41:51.9 to 07:42:59.3 UTC). A warm `GET /ready`
answers in 0.42 to 0.64 s. A start therefore takes about a minute and can
pass it, so the waiting states say "up to four minutes": the bound the
clients wait for. Uploads' `MODERATION_TIMEOUT_MS` is 10 s for photos, so
the first upload after idle is a `503 moderation_unavailable` while the
instance keeps starting; the app and the web send the same photos again with
the same ticket (single use is enforced only when common takes the upload)
every 15 s for up to 120 s, about twice the slowest start, showing "Starting
the safety check" meanwhile, and only then show that the check is not
answering. Each try stays well inside every proxy timeout on the way. Every
other image upload passes the same gate and waits the same way: a post's
photos, a story, a Reel, an event cover and an ad creative send the same file
again with the same ticket (web `throughColdStart` in
`web/src/models/repositories/upload.ts`, app `MediaUploader`), and their
posting line reads "Starting the safety check, up to four minutes" meanwhile.

On 14 Dec 2026 a start on staging took about three minutes (16:48 to 16:50:51
UTC): Cloud Run first refused to start the instance at all for about a minute
(`run.googleapis.com/cpu_allocation`: the project's CPU quota was spent by
try on's drape jobs), then the start itself took about 100 s (about 12 s to the
process, 34 s of imports, 11 s of weights, 43 s of prompts and the warm
inference; each start now logs `classifier warm` with `import_ms`,
`weights_ms`, `prompts_ms` and `warm_inference_ms`). So since then:

- Uploads waits for a starting gate itself. A send that finds the gate
  starting (502, 503, 504, a timeout, or Cloud Run's own 429 or 500 with no
  error envelope) asks the gate's `GET /ready` with backoff (1, 2, 4, then
  every 8 s) until it answers, then sends once more. The whole wait sits inside
  the upload's gate deadline, `max(MODERATION_TIMEOUT_MS or
  MODERATION_VIDEO_TIMEOUT_MS, MODERATION_START_WAIT_MS)` (100 s by default,
  under uploads' 180 s request timeout with the re-encode and the store). A
  gate that is still not up then is `503 service_unavailable` with
  `details {reason: moderation_unavailable, starting: true, retry_after: 15}`.
- The apps and the web treat that answer, and Cloud Run's own 429, 500, 502,
  503 or 504 with no error envelope from uploads, as "getting ready": they keep
  "Starting the safety check" on screen and send the same files again with the
  same ticket, for up to four minutes from the first send (inside the ticket's
  five minutes), and only then say the check is still starting.
- The apps and the web ask `POST /api/v1/media/warm` (api/common, which asks
  the gate's `GET /ready`) without waiting when a composer, the Reel or story
  camera or Measure opens, so the start runs while the person is still choosing.

A video can take far longer than a photo: the gate waits up to
`CLASSIFY_QUEUE_SECONDS` (8 s) for the one classify slot, then decodes (each
clip is killed at `VIDEO_DECODE_SECONDS`, 30 s) and scores in chunks of 8
frames under one `REQUEST_DEADLINE_SECONDS` (90 s) for the whole request; past
it the answer is `503 busy`, so nothing holds the slot longer. Uploads waits
`MODERATION_VIDEO_TIMEOUT_MS` (105 s: the queue, the deadline and a margin) for
a request that carries a video, and refuses to start with one under
`MODERATION_TIMEOUT_MS`. A gate that does not answer in time is `503` and the
upload fails closed. While a video is scored other requests queue, and are
refused as busy after 8 s; raise `CLASSIFY_CONCURRENCY` only with the
instance's CPU.

### Time budget (5 Dec 2026, ruling C55)

No clip the gate accepts may reach the 90 s deadline, so the frame and decode
budgets are sized from the time the model and the decoder take, and a clip past
them is refused when it is read, never partly checked. The figures are measured
through the real service on the deploy's limits (2 CPU, 2 GiB, `MODEL_THREADS=2`,
no network) on an x86-64 host (i7-1065G7 with AVX-512), by
`api/moderation/scripts/measure_gate_time.py` (`make gate-time-image`,
`make gate-time-clips`, `make measure-gate-time`):

| Figure | Measured | Setting |
| --- | --- | --- |
| Model, seconds a frame, two sibling threads (what 2 vCPU are believed to be) | 0.983 to 0.995 | `MODEL_SECONDS_PER_FRAME` 1.0 |
| Model, seconds a frame, two separate cores | 0.675 (not used) | n/a |
| Decode, seconds a billion decoded pixels | 1.6 to 2.4 (1.3 to 2.0 on the clips of the table below) | `DECODE_SECONDS_PER_GPX` 2.5 |
| Margin left unspent | the owner's 10% | `DEADLINE_MARGIN` 0.10 |

The docs' earlier 120 ms a frame was never measured on the deploy's CPU: the
model takes about 1 s a frame there. Cloud Run's CPU is not stated anywhere in
the repository, so these figures are those of the measuring host; on a faster
CPU measure again and change the two settings and the budgets together.
Production runs 4 vCPU with `MODEL_THREADS=4` and 4 GiB, which is not measured: a frame takes no
longer there than on 2 threads, so the budgets hold with room to spare, and the memory is the same
(the decode child's address space is capped at 1.5 GiB beside the model's 0.9 GB resident).

The worst request the budgets accept is every decoded pixel the request may
decode plus every frame it may score, and `Settings` refuses to start when that
is over the deadline less the margin (`tests/test_deadline_budget.py` holds the
same line):

| Budget | Value | Why |
| --- | --- | --- |
| `VIDEO_MAX_DECODED_PIXELS` | 1.5 Gpx, one request's clips together | 3.75 s of decoding; the longest clip accepted (20 s, 30 fps, 1280 x 1280) is 0.98 Gpx |
| `MAX_REQUEST_FRAMES` | 76 | 76 s of scoring |
| Worst request | 79.75 s | 11.4% under 90 s; the limit is 81 s |
| `VIDEO_MAX_FRAMES` | 40 | one frame per half second leaves room for a clip of 20 s |
| `VIDEO_MAX_CUTS` | 17 | frames next to cuts that are pictures new to the clip |
| Lookalike budget | 19 | `MAX_REQUEST_FRAMES` less `VIDEO_MAX_FRAMES` less `VIDEO_MAX_CUTS`, so one clip can never keep more than 76 |

The sampling does not thin out to fit: a clip with more slices than
`VIDEO_MAX_FRAMES` is longer than 20 s and is `422 video_too_long`, so a stretch of a second
or more is always scored. A clip that needs more cut frames than the budgets is
`422 video_too_large` with `details.reason` `cuts` ("This video changes scene too
often for us to check. Trim it or use fewer cuts, then try again."), and a request
past `MAX_REQUEST_FRAMES` is the `frames` reason. The decode budget is the
request's, so several clips share it.

Measured through the real service after the change, on the deploy's limits
with the container pinned to two sibling threads (`--cpuset-cpus=1,5`), three
runs a clip, the host idle (other CPUs under 1% busy); 120 s clips as the
gateway makes them, shortened ones cut from the same clips at 30 fps and 1280 x
1280 (photo scenes, a drifting clip pans 2% of the crop a second):

| Clip | Frames scored | Wall, median / longest | Answer |
| --- | --- | --- | --- |
| 20 s, still scene, no cut | 40 to 41 | 42.1 s / 42.7 s | allowed |
| 20 s, drifting, no cut | 43 to 44 | 45.4 s / 45.8 s | allowed |
| 20 s, hard cut every 2 s | 49 to 50 | 50.7 s / 51.8 s | allowed |
| 20 s, drifting, cut every 4 s | 51 to 52 | 52.5 s / 53.4 s | allowed |
| 20 s, drifting, cut every 2 s (9 cuts) | 66 to 69 | 67.8 s / 70.7 s | allowed |
| 20 s, drifting, cut every 1.9 s (10 cuts) | 66 to 68 | 67.6 s / 69.4 s | allowed |
| A drifting 20 s clip with a still 4 s or 5 s one in one request, the runs that kept 75 frames (the budget is 76) | 75 | 75.4 s and 77.3 s | allowed (2 of 9 runs) |
| The same requests when they kept 77 to 79 frames | 0 | 2.4 s to 2.6 s | `422 video_too_large`, `frames` (7 of 9 runs) |
| 120 s (the longest the gateway makes, with or without cuts), and 60 s at 1280 x 720 | 0 | 0.2 s | `422 video_too_long` (2 of 2 runs each, 5 clips) |

The longest wall time of an accepted request was 77.3 s of the 81 s the margin
leaves, 14.1% under the deadline. Before the change none of the 120 s clips
finished inside 90 s on this host (97.5 s for the longest, a `503 busy`), and
the longest clip the gateway makes is now refused when its length is read. Two
separate cores instead of two sibling threads give 0.673 s a frame and 45.5 s
for the 20 s drifting clip cutting every 1.9 s; sibling threads are the figure
the budgets use.

What the neighbour frames cost (7a508e8): on the same 20 s clips the decode
keeps up to 2 frames more without cuts, none more on the hard-cut clip, and
about 17 more on a drifting one cutting every 2 s (49 to 51 before, 66 to 69
after), a fifth of the budget. The change is kept: those clips still finish
10 s inside the 81 s the margin leaves, and refusing a clip for cuts is the C56
answer.

## 8. Audit

`apparule.moderation.decided` (schema
`api/common/contract/moderation.decided.schema.json`) records every decision:
outcome, reason, checks, model and policy versions, per-item scores, and for an
unsure refusal the appeal (token hash, held objects, expiry). Pixels are never
in an event or a row. Datadog service `apparule-api-moderation` carries the gate's
logs and traces; the log contract is the same as the other services'.

## 9. Too many refusals

`api/common` pauses an account's uploads, measurement photos included, when too many are turned away
(the limits `RefusalsPerHour`, 5, and `RefusalPause`, one hour, in
`internal/config`). A refusal is any gate decision that is not
`allowed`: not fashion, unsafe, or unsure. Five of them within an hour pause
uploads for an hour from the latest, and asking for a ticket in that time is
`429 uploads_paused` with `Retry-After`. A ticket issued before the pause
began still lives up to five minutes, and a refused upload does not spend it,
so `api/uploads` keeps the same count of the refusals it answered
(`REFUSALS_PER_HOUR` and `REFUSAL_PAUSE_MINUTES`, the same values) and answers
an upload on such a ticket with the same `429` without asking the gate. A
ticket issued after the pause began passes: common issued it, so the account
may upload. That count lives in the one instance's memory, so a restart starts
it again; common's count does not. Nothing reaches the gate while an account
is paused. A refusal is counted the moment the gate answers, before it is
recorded or its copies are held, so a failed record still counts. Uploads from
one account go to the gate at most the limit less its refusals in the last
hour at a time, never fewer than one (five with no refusals); the rest wait
their turn inside the request, each checks the pause again when its turn
comes, and so once the fifth refusal is counted the waiting ones answer
`429 uploads_paused` without reaching the gate. A wait never outlasts the
gate's own timeout (`MODERATION_TIMEOUT_MS`, `MODERATION_VIDEO_TIMEOUT_MS` for a
clip), which the gate call shares, and one that does is the same `503
moderation_unavailable`. Both the count and the slots are per instance. The
message is plain: "Several of your uploads were turned away, so uploads are
paused for now. Try again in N minutes." A refusal that staff overturned on
appeal does not count, a dismissed one does, and allowed uploads never do. The
count is per account and is read from the decisions the gate recorded
(`upload_moderation`), so it survives restarts and needs no counter. It slows
someone probing the gate with variations of one picture once five refusals are
recorded; uploads already in the gate when the fifth lands are still judged.

## 10. Where the sandbox runs

Nothing calls the sandbox until a video route exists, so the live pod and the
default compose service run with their ordinary security context. When a route
is added, the re-encode (section 6) needs user namespaces and nothing else, and
the container carries the smallest profile that allows it: Docker's default
seccomp profile plus `clone`, `unshare`, `mount`, `pivot_root` and `umount2`
(`deploy/helm/files/seccomp/apparule-uploads-bwrap.json`, built and checked by
`make seccomp-profile` and `make check-seccomp-profile`), every capability
dropped, privilege escalation off, `/proc` and the other system paths left
masked (bubblewrap is started without its own `/proc`). Those five calls are
only for bubblewrap's own set-up: it then loads a second seccomp filter onto
ffmpeg (`api/uploads/src/video/seccomp-filter.ts`) that denies them again, with
`setns`, `chroot`, the new mount calls and a `clone` with a `CLONE_NEW*` flag, so
a decoder exploit cannot make a namespace or mount a filesystem. The filter
exists for x86-64 and arm64; any other architecture answers `503`.
`--disable-userns` is not used because the container keeps
`/proc/sys/user/max_user_namespaces` read-only. Compose is for
development: the compose `uploads` service carries the profile. On
a Linux host with AppArmor, Docker's default AppArmor profile denies `mount`
inside a user namespace: start it with `UPLOADS_APPARMOR=unconfined`. The Helm
chart takes `values-video-sandbox.yaml` (`seccompProfile: Localhost` with that
file, `hostUsers: false` on Kubernetes 1.30 or later, no privilege gain) and
refuses to render without those settings when the sandbox is asked for, and
refuses an `Unconfined` profile or an `Unmasked` `/proc` always (`make
check-helm`); the file must be on each node under the kubelet's seccomp
directory (`seccomp.install` turns on a DaemonSet that puts it there). The
Cloud Run service (in the IaC repository, not here) has its own seccomp and
namespace rules and is not covered by any of this: run `make
check-video-sandbox` against it before a video route is added there.
