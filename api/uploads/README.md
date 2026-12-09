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
   post media goes to `api/moderation` (fashion and safety), and a thread
   attachment and the two measurement photos get the safety check only (C25
   lets the measurement photos skip the fashion check, never safety). The
   answer comes before anything is stored. An unsafe measurement photo is
   `422 refused_unsafe` with `details.pose` naming it; it is never held for
   review, so staff never see it. A refusal is `422` with
   `refused_not_fashion`, `refused_unsure` (with an `appeal_token`; the cleaned
   copies wait in `review/` for staff) or `refused_unsafe`, and nothing reaches
   `tmp/`. If the gate is slow or away the answer is `503`: it never fails open.
   With no `MODERATION_URL` the service still starts but takes no upload:
   every one, the measurement photos included, answers `503 capability_unavailable`
   before the body is read (`VIDEO_UPLOADS_ENABLED=false` does the same for clips alone).
   Every decision is published as `apparule.moderation.decided`.
   A story, Reel or ad creative ticket also takes one video (MP4, MOV or WebM,
   at most 20 s, a story 15 s): it is stored in `tmp/` with its poster and handed
   to `api/media` through common for the HLS ladder.
   A clip may carry the text parts `trim_start`, `trim_end` (seconds in the
   source: only that stretch is kept, and the 20 s cap applies to it) and
   `cover_at` (seconds into the kept part: the poster is that frame; `api/media`
   keeps it as the Reel's cover).
   A clip goes through `normalise-video.ts`
   first and only its output may be sent to the gate: re-encoded by ffmpeg to
   one video stream at 30 fps and at most 1280 px, with the original audio
   kept as one AAC stream (ruling D68) and subtitles, chapters and metadata
   dropped, its length counted by decoding the output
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
   the answer is `503`, never a bare ffmpeg. bubblewrap needs user namespaces and
   five calls Docker's default seccomp profile blocks (`clone`, `unshare`,
   `mount`, `pivot_root`, `umount2`). The compose service and
   `deploy/helm/values-video-sandbox.yaml` add them, as a
   Localhost seccomp profile that is Docker's default plus those five calls
   (`make seccomp-profile`), `hostUsers: false` (Kubernetes 1.30 or later), every
   capability dropped, no privilege gain and `/proc` still masked; the chart
   refuses anything looser (`make check-helm`). Once bubblewrap has built the
   sandbox it loads a seccomp filter of its own onto ffmpeg
   (`src/video/seccomp-filter.ts`, passed on descriptor 3) that denies those five
   calls, `setns`, `chroot`, the new mount calls and a `clone` with any
   `CLONE_NEW*` flag, so an exploited decoder cannot make a namespace or mount
   a filesystem with what the container had to allow. bubblewrap's
   `--disable-userns` is not used: it writes `/proc/sys/user/max_user_namespaces`,
   which the container keeps read-only. `make check-video-sandbox` (run
   in CI when `api/uploads` changes) builds the image, runs a real
   normalisation and the confinement checks under that profile
   (`scripts/video-sandbox-check.mjs`, including a probe that makes a user and
   mount namespace and mounts a filesystem without the filter and is refused
   with it), and shows that Docker's default profile fails closed with `503`. Cloud Run is not proven: run the check there
   before a video route is added.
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
