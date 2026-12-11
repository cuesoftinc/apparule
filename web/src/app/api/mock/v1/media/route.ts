// Mock: POST /api/v1/media — composer, story and Reel upload (multipart).
// Stands in for object storage: the store keeps bytes in memory and serves
// them back from GET /media/{id} so published posts render real uploads.
// `kind` is post (default), story, reel, sketch, event_cover or avatar; a story or
// Reel may be a video, and an avatar is one square image.
import {
  actorUsername,
  handle,
  jsonResponse,
  MockApiError,
} from "@/mocks/http";
import { imageSize, isSquare } from "@/mocks/image-size";
import { getStore } from "@/mocks/store";
import { enforceGate } from "@/mocks/upload-gate";

const MAX_BYTES = 10 * 1024 * 1024; // ≤10 MB per image (pages.md B5)
const MAX_VIDEO_BYTES = 100 * 1024 * 1024; // D68: 100 MiB
const IMAGES = ["image/jpeg", "image/png", "image/webp"];
const VIDEOS = ["video/mp4", "video/webm", "video/quicktime"];

/** Length limits per kind (D67, D68), in seconds. */
const MAX_SECONDS = { story: 15, reel: 90 } as const;
const MIN_REEL_SECONDS = 3;

export async function POST(request: Request) {
  return handle(async () => {
    const form = await request.formData().catch(() => {
      throw new MockApiError(
        "validation_failed",
        "Body must be multipart form data",
        422,
      );
    });
    const file = form.get("image");
    if (!(file instanceof File)) {
      throw new MockApiError(
        "validation_failed",
        "image file is required",
        422,
      );
    }
    const kind = String(form.get("kind") ?? "post");
    if (
      !["post", "story", "reel", "sketch", "event_cover", "avatar"].includes(
        kind,
      )
    ) {
      throw new MockApiError("validation_failed", "Unknown media kind", 422);
    }
    // The browser reports "video/webm;codecs=vp9" for a recording.
    const type = file.type.split(";")[0]!;
    const isVideo = VIDEOS.includes(type);
    const imageOnly =
      kind === "post" ||
      kind === "sketch" ||
      kind === "event_cover" ||
      kind === "avatar";
    if (!IMAGES.includes(type) && !(isVideo && !imageOnly)) {
      throw new MockApiError(
        "validation_failed",
        imageOnly
          ? "Images must be JPEG, PNG, or WebP"
          : "Use a JPEG, PNG, WebP, MP4 or MOV file",
        422,
      );
    }
    if (file.size > (isVideo ? MAX_VIDEO_BYTES : MAX_BYTES)) {
      throw new MockApiError(
        "file_too_large",
        isVideo ? "Videos must be ≤100 MB" : "Images must be ≤10 MB",
        413,
      );
    }
    const seconds = Number(form.get("duration_ms") ?? 0) / 1000;
    if (isVideo && kind !== "post" && seconds > 0) {
      const max = MAX_SECONDS[kind as "story" | "reel"];
      if (seconds > max) {
        throw new MockApiError(
          "video_too_long",
          `Videos can be up to ${max} seconds`,
          422,
          { max_seconds: max },
        );
      }
      if (kind === "reel" && seconds < MIN_REEL_SECONDS) {
        throw new MockApiError(
          "video_too_short",
          `Reels are at least ${MIN_REEL_SECONDS} seconds`,
          422,
          { min_seconds: MIN_REEL_SECONDS },
        );
      }
    }
    enforceGate(file.name);
    const buffer = Buffer.from(await file.arrayBuffer());
    if (kind === "avatar") {
      const size = imageSize(buffer);
      if (!size) {
        throw new MockApiError(
          "validation_failed",
          "That image couldn't be read",
          422,
        );
      }
      if (!isSquare(size)) {
        throw new MockApiError(
          "validation_failed",
          "A profile photo must be square",
          422,
        );
      }
    }
    return jsonResponse(
      getStore().uploadMedia(
        buffer.toString("base64"),
        type,
        kind === "avatar" ? { kind, owner: actorUsername(request) } : { kind },
      ),
      201,
    );
  });
}
