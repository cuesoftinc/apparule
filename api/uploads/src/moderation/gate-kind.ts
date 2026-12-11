import type { TargetKind } from "../ticket/ticket.service";
import type { GateKind } from "./verdict";

type Media = "image" | "video";

const IMAGE_ROUTES: Record<TargetKind, GateKind> = {
  post_media: "post",
  attachment: "attachment",
  story: "post",
  reel: "post",
  ad_creative: "post",
  event_cover: "post",
  live_cover: "post",
  sketch: "attachment",
  avatar: "avatar",
  capture: "capture",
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
 * the fashion and safety checks (a clip is judged as `video`), and a thread
 * attachment, a garment sketch and the two measurement photos get safety
 * only. C25 lets the measurement photos skip the fashion check, never the
 * safety one. Every
 * kind is judged: no upload skips the gate.
 */
export const gateKindFor = (
  kind: TargetKind,
  media: Media = "image",
): GateKind => {
  if (media === "video" && VIDEO_TARGETS.has(kind)) return "video";
  return IMAGE_ROUTES[kind];
};
