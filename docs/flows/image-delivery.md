# Flow: Image Delivery

> Every picture is stored once as a clean JPEG master and beside it as a WebP
> ladder of display widths. Each surface asks for the narrowest rung that
> covers its slot and decodes at that size. Measurement photos are never
> resized, re-encoded or laddered. Video is out of scope here (the HLS ladder
> lives with the video pipeline).

## 1. Upload

| Client | What leaves the device |
| --- | --- |
| Flutter (`media_picker_service_live.dart`) | every `image_picker` call caps the long edge at 2048 px with quality 95 (`maxWidth`, `maxHeight`, `imageQuality`) |
| Web (`src/lib/shrink-photo.ts`, used by `uploadWithTicket`) | a photo larger than 2048 px, or not a JPEG, is redrawn with its EXIF orientation applied and sent as a JPEG at quality 0.95; a JPEG already within bounds goes unchanged |
| Both, measurement photos (`image_front`, `image_side`, the camera capture) | sent byte for byte as taken; no client shrinks them |

`api/uploads` then cleans every image the same way it always has: rotate by
EXIF, strip all metadata, fit inside 2048 px and encode a mozjpeg JPEG at
quality 90. That master is what every older client already reads.

The clients encode at 95, above the gateway's 90, because the gateway encodes
again. On three staging pictures, a client encode at 90 cost the master about
2 SSIMULACRA2 points against the original (83.7 to 81.2 at worst), and at 95
about 1 (to 82.5); the 1080 rung moved from 80.2 to 79.9 at worst.

## 2. The ladder

`api/uploads/src/upload/image-variants.ts` writes, beside each master
`<stem>.jpg`, one WebP per width in `VARIANT_WIDTHS` that is narrower than the
master:

| Rung | Key | Serves |
| --- | --- | --- |
| 320 | `<stem>.w320.webp` | avatars, thumbnails, small tiles |
| 640 | `<stem>.w640.webp` | grid tiles, cards on phones |
| 1080 | `<stem>.w1080.webp` | full-width cards and the post detail |
| master | `<stem>.jpg` | the lightbox, zoom, and the fallback |

Rungs are written before the master, and the master records the widths
written beside it in its object metadata (`variants: "320,640,1080"`). The API
offers exactly the recorded widths, never a key guessed from the naming
convention, so a picture stored before the ladder (or not yet backfilled)
offers its master alone and never shows a broken image. Kinds with a ladder: post media, story, ad creative, event
and live covers, avatar, sketch and thread attachment. `capture` has none.
Video posters, try-on renders and 3D previews are written by other services
and have none either.

`api/common` carries the rungs wherever the master goes: the storage layer
(`internal/storage/ladder.go`) copies the rungs before the master from `tmp/`
to `media/` (a copy keeps the master's metadata, so the record travels with
it), deletes them with the master, and the orphan sweep keeps a rung while its
master is held. The API reads the record (`storage.Variants`, cached for ten
minutes) and adds `variants: [{width, height, url}]` to each post media item
(`internal/service/picture.go`), only for recorded rungs narrower than the
master. A master it cannot read offers no rungs. If a rung still fails to
load, the Flutter app (`FallbackImage`) and the web (`Picture`) load the
master instead.

### Quality target

Each rung is WebP at quality 90, effort 5, with smart subsampling. It was
chosen against the master resized to the same width (a lossless reference)
with SSIMULACRA2 and butteraugli, on real masters: 7 production post photos
(1350x1688, 221 to 398 KB, 311 KB on average) and 3 staging post photos
(1350x1688, 854 to 974 KB), plus a production avatar, try-on render and video
poster at 640.

| Rung | Set | Average bytes | Minimum SSIMULACRA2 | Worst butteraugli max |
| --- | --- | --- | --- | --- |
| 1080 WebP q90 | production, 7 | 170 KB | 80.4 | 1.89 |
| 1080 WebP q90 | staging, 3 | 399 KB | 84.2 | 1.81 |
| 640 WebP q90 | production, 7 | 70 KB | 81.3 | 1.95 |
| 640 WebP q90 | staging, 3 | 165 KB | 84.3 | 1.67 |
| 320 WebP q90 | staging, 3 | 45 KB | 84.3 | 1.94 |
| 320 WebP q88 / q92 | production, 7 | 20 / 27 KB | 81.1 / 85.6 | not run |
| 1080 JPEG q90 (rejected) | production, 7 | 199 KB | 83.6 | 2.40 |
| 640 JPEG q90 (rejected) | production, 7 | 77 KB | 82.5 | 3.60 |

SSIMULACRA2 above 80 and butteraugli under 2 read as no visible loss at
viewing distance. mozjpeg at q90 is 10 to 17% larger and still reaches a
butteraugli max of 2.4 to 3.6 (local ringing around edges), where WebP stays
under 2, so the ladder is WebP. AVIF is not used because Flutter
cannot decode it on every platform the app ships to. Every client that reads
`variants` decodes WebP (Flutter, Safari 14+, Chrome, Firefox). The staging
seed pictures are noisier, so their rungs stay large; they are still under
half their master.

## 3. Delivery

| Header | On |
| --- | --- |
| `Cache-Control: public, max-age=31536000, immutable` | masters and rungs of public kinds |
| `Cache-Control: private, max-age=31536000, immutable` | sketches and thread attachments |
| none | measurement photos |

A key never changes content (a new upload gets a new key), so a year is safe.

The bucket is private and served by signed URLs. A V4 signature changes every
time it is minted (api/common caches one for 30 minutes). The Flutter app keys
its disk cache on the URL without its query (`seedMediaImage`), so the header
pays off there at once. A browser keys its HTTP cache on the full URL, so on
the web the immutable header only helps while the signed URL stays the same:
within the sign cache, or for a day once `CDN_IMAGES` is on.

`CDN_IMAGES=true` on `api/common` serves pictures under `media/` through the
media Cloud CDN (`CDN_HOST`) with one signed URL prefix per picture, expiring at
the end of the next UTC day so the URL stays stable for a day and the CDN and
the device cache can hit. It needs the CDN's fill permission widened from
`media/video/` to `media/` (cuesoft-iac `projects/apparule/media.ts`); set the
flag only after that change is applied. The CDN serves only signed URLs, but
the wider grant also lets it fill `media/tryon-render/` and `media/garment3d/`
if api/common ever signs those; measurement photos live under `captures/` and
stay out of its reach.

## 4. Clients

| Client | Rule |
| --- | --- |
| Flutter | every remote picture goes through `seedMediaImage(url, width:, rungs:)` in `lib/src/core/utils/seed_media.dart`. `width` is the slot in logical pixels (`ImageWidth.avatar`, `thumb`, `tile`, `card`, `screen`); it picks the narrowest rung at least as wide as the slot times the device pixel ratio and decodes at that size (`ResizeImage`). A rung that fails falls back to the master |
| Web | remote post pictures render through `components/ui/Picture.tsx` (next/image with a per-picture loader that returns the rung for each srcset width, falling back to the master on error). A raw `<img>` carries `width`, `height`, `loading="lazy"` and `decoding="async"`, or `data-image-size="full"` (lightbox, 3D viewer), `"local"` (a blob preview) or `"static"` (a bundled asset) |

### Guards that fail the build

| Guard | Fails when |
| --- | --- |
| `mobile/flutter/test/tool/image_delivery_guard_test.dart` | a feature uses `NetworkImage`, `CachedNetworkImage` or `Image.network` directly; a `seedMediaImage` call has no `width:`; a post-media call has no `rungs:`; an `image_picker` call has no `maxWidth`, `maxHeight` and `imageQuality` |
| `web/src/lib/image-delivery.guard.test.ts` | a `next/image` or `Picture` has no `sizes` (or `width` and `height`); an `<img>` with a computed `src` has no size and no `data-image-size` reason; a post picture is drawn without its `variants`; a file other than `models/repositories/upload.ts` sends an upload ticket, or that file stops shrinking every field but the measurement photos |
| `api/uploads` `upload.e2e.spec.ts` | a post upload does not write its rungs, its immutable header and the master's `variants` record, or a capture gets anything but its two untouched masters |
| `api/common` `service/picture_test.go` | the API offers a rung its master does not record (an old or unbackfilled picture) |
| `seed_media_test.dart`, `components/ui/Picture.test.tsx` | a rung that fails to load does not fall back to the master |

## 5. Backfill

Pictures stored before the ladder have no rungs and no record, so the API
offers their master alone: the release is safe to deploy before the backfill
and before the CDN change, it just saves nothing on old pictures until the
backfill runs. Run it from `api/uploads`, with credentials that may write the
bucket:

```sh
cd api/uploads
# dry run: lists every rung and header it would write
node scripts/backfill-image-variants.mts --bucket <bucket> --prefix apparule/stg
# write
node scripts/backfill-image-variants.mts --bucket <bucket> --prefix apparule/stg --apply
# production: dry run first, then
node scripts/backfill-image-variants.mts --bucket <bucket> --prefix apparule/prd --apply --confirm-production
```

It uses Application Default Credentials, or `GOOGLE_OAUTH_ACCESS_TOKEN` with
`GOOGLE_CLOUD_PROJECT`. `--limit n` stops after n pictures. It never rewrites a
master's bytes; it adds missing rungs, then records their widths on the master
(only after every one is written), and sets the header on masters that have
none. A master whose record and header are complete is skipped without a
download. It skips measurement photos, video, try-on renders and 3D previews. It is
safe to run again.
