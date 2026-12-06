import type { TargetKind } from "../ticket/ticket.service";
import type { GateKind } from "./verdict";

type Media = "image" | "video";

const IMAGE_ROUTES: Record<TargetKind, GateKind | null> = {
  post_media: "post",
  attachment: "attachment",
  story: "post",
  reel: "post",
  ad_creative: "post",
  event_cover: "post",
  live_cover: "post",
  capture: null,
};

/** The kinds whose upload may be a clip; the gate's `video` kind judges it. */
export const VIDEO_TARGETS: ReadonlySet<TargetKind> = new Set<TargetKind>([
  "story",
  "reel",
  "ad_creative",
]);

/**
 * Routing by upload kind (ruling C25). The ticket says what an upload is
 * for: post media, stories, Reels, ad creatives and event and live covers get
 * the fashion and safety checks (a clip is judged as `video`), a thread
 * attachment gets safety only, and the two measurement photos skip the gate
 * (null): they are private and only the measurement pipeline reads them.
 */
export const gateKindFor = (
  kind: TargetKind,
  media: Media = "image",
): GateKind | null => {
  if (media === "video" && VIDEO_TARGETS.has(kind)) return "video";
  return IMAGE_ROUTES[kind];
};
