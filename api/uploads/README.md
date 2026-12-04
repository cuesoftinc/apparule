# Apparule uploads (`api/uploads`)

The thin, stateless upload gateway (NestJS, port 8082; docs/system-design.md
§4, §6.1). Its one public route is `POST /api/v1/uploads`, and it accepts
nothing without an upload ticket from `api/common`:

1. Verify the `Upload-Ticket` (Ed25519, `common`'s public key, no call back;
   format in [api/common/contract/upload-ticket.md](../common/contract/upload-ticket.md)).
2. Check the declared size, then read exactly the parts the ticket allows:
   `image_front` / `image_side` for a capture (both, or the one pose a retake
   ticket names), up to ten `images` for post media, one for a thread
   attachment.
3. Check each image's magic bytes (JPEG, PNG, WebP, HEIC) and that it decodes,
   then strip EXIF and GPS and re-encode to JPEG at ≤ 2048 px.
4. **The upload gate** (ruling C25, [docs/flows/upload-gate.md](../../docs/flows/upload-gate.md)):
   post media goes to `api/moderation` (fashion and safety), a thread
   attachment gets the safety check only, and the two measurement photos skip
   it. The answer comes before anything is stored. A refusal is `422` with
   `refused_not_fashion`, `refused_unsure` (with an `appeal_token`; the cleaned
   copies wait in `review/` for staff) or `refused_unsafe`, and nothing reaches
   `tmp/`. If the gate is slow or away the answer is `503`: it never fails open.
   Every decision is published as `apparule.moderation.decided`.
   Video is not accepted here yet (`415`: no video upload path or storage
   exists). When it lands, a clip goes through `src/video/normalise-video.ts`
   first and only its output may be sent to the gate: re-encoded by ffmpeg to
   one video stream at 30 fps and at most 1280 px, with audio, subtitles,
   chapters and metadata dropped, its length counted by decoding the output
   (never the header), and anything that does not decode cleanly or runs past
   120 s refused (`422 undecodable_video` or `video_too_long`); the output is
   capped at the gate's byte limit (`-fs`, 100 MiB) and a clip that reaches it is
   `413 file_too_large`, never read whole. ffmpeg is
   confined: the container is found from the magic bytes (MP4/MOV or
   Matroska/WebM, else `415 unsupported_type`) and forced with `-f`, so it
   never probes and a playlist inside the file is never read; only
   `-protocol_whitelist file` is allowed; an MP4 or MOV may not point at data
   outside itself (`-enable_drefs 0`); the decoder stops at a picture over 8K
   UHD (`-max_pixels`) whatever the header says; and it runs in bubblewrap with
   no network, a read-only `/usr` and its libraries, none of the service's
   environment, write access to its own temporary directory alone, and `prlimit`
   caps of 4 GiB of address space and 300 s of CPU time. The image carries
   `ffmpeg` and `bubblewrap` (user namespaces); where the sandbox cannot start
   the answer is `503`, never a bare ffmpeg. bubblewrap needs an unconfined
   seccomp profile and an unmasked `/proc`: `docker-compose.yml` sets
   `seccomp=unconfined` and `systempaths=unconfined` on the service, the Helm
   chart sets `seccompProfile: Unconfined`, `procMount: Unmasked` and
   `hostUsers: false` (Kubernetes 1.30 or later), and CI runs
   `make check-video-sandbox` when `api/uploads` changes. Cloud Run is not
   proven: run the check there before a video route is added. The check
   (`make check-video-sandbox`) builds the image and runs a real normalisation
   and the confinement checks in it (`scripts/video-sandbox-check.mjs`).
5. Write each to `apparule/<env>/tmp/<kind>/<target>/<ticket>/<pose|n>.jpg`
   and publish `apparule.capture.uploaded` or `apparule.media.uploaded` on the
   shared bus's `cuelabs.uploads` lane, by pointer.
6. Answer `202`. Errors use the ecosystem envelope and name the failing
   `pose`; while Kafka or storage is away the answer is `503` with
   `Retry-After`.

No database, no Redis, no user tokens. Limits and quotas are enforced in
`common` before the ticket exists.

## Layout

```
src/main.ts            bootstrap: CORS (POST + Upload-Ticket only), $PORT
src/config/            typed env config (fails fast)
src/ticket/            ticket verification
src/upload/            the route, multipart parsing, checks and cleaning
src/moderation/        the upload gate: the call to api/moderation, routing by kind, refusals, appeals
src/video/             normaliseVideo: the re-encode and decode check a clip needs before the gate
src/filetype/          magic-byte detection
src/storage/           Cloud Storage (ADC) or MinIO
src/kafka/             producer (claim-check), event names, settle call to common
src/contract/          JSON Schema validation (api/common/contract)
src/auth/              the service account's ID token for calls to other services
src/health/            /health and /ready
```

## Run

From the repo root (recommended): `make up`. Natively, `make run-uploads` copies `.env.example` to `.env` when it is missing, installs the dependencies and starts the service on :8082. Set `UPLOAD_TICKET_PUBLIC_KEYS` in `.env` first (`make ticketkey` generates a pair).

## Test

From the repo root: `make verify-uploads` (ticket, file type, and the route end to end with fakes, then lint and typecheck).
