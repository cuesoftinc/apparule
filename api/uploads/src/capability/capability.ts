import type { Config } from "../config/config";
import { ApiError } from "../errors/api-error";
import { gateKindFor } from "../moderation/gate-kind";
import type { TargetKind } from "../ticket/ticket.service";

/** The names api/common reports at GET /api/v1/capabilities that uploads can refuse for. */
export type CapabilityName =
  "uploads_images" | "uploads_video" | "reels" | "ads_media";

const MESSAGES: Record<CapabilityName, string> = {
  uploads_images: "Photo uploads aren't available on this site yet",
  uploads_video: "Video uploads aren't available on this site yet",
  reels: "Reels aren't available on this site yet",
  ads_media: "Ad creatives aren't available on this site yet",
};

/** The typed refusal for a part this deployment does not run: 503 capability_unavailable. */
export const capabilityUnavailable = (name: CapabilityName): ApiError =>
  new ApiError(503, "capability_unavailable", MESSAGES[name], {
    capability: name,
  });

type Caps = Pick<Config, "capabilities">;

/**
 * Refuses a ticketed upload, before its body is read, when this deployment
 * cannot take that kind: every kind passes the gate (measurement photos for
 * safety only), and without api/moderation nothing is stored (never an
 * allow). A Reel is a clip, so it also needs the video switch.
 */
export const assertKindAvailable = (
  { capabilities }: Caps,
  kind: TargetKind,
): void => {
  if (gateKindFor(kind) === null) return;
  if (kind === "reel") {
    if (!capabilities.uploadsVideo) throw capabilityUnavailable("reels");
    return;
  }
  if (capabilities.uploadsImages) return;
  throw capabilityUnavailable(
    kind === "ad_creative" ? "ads_media" : "uploads_images",
  );
};

/** Refuses a clip (a story, Reel or ad creative) where videos are switched off. */
export const assertVideoAvailable = (
  { capabilities }: Caps,
  kind: TargetKind,
): void => {
  if (capabilities.uploadsVideo) return;
  throw capabilityUnavailable(kind === "reel" ? "reels" : "uploads_video");
};

/** Every kind a ticket can carry. */
export const TARGET_KINDS = [
  "capture",
  "post_media",
  "attachment",
  "story",
  "reel",
  "ad_creative",
  "event_cover",
  "live_cover",
  "sketch",
  "avatar",
] as const satisfies readonly TargetKind[];

/**
 * The start-up warning for a part this deployment does not run; it says what
 * [assertKindAvailable] refuses. Null when everything is on.
 */
export const capabilityWarning = ({ capabilities }: Caps): string | null => {
  if (!capabilities.uploadsImages) {
    return "MODERATION_URL is not set: no upload is accepted; every kind, the measurement photos included, answers 503 capability_unavailable";
  }
  if (!capabilities.uploadsVideo) {
    return "VIDEO_UPLOADS_ENABLED is false: clips answer 503 capability_unavailable";
  }
  return null;
};
