import { N_ } from "@/i18n/marker";
// Which optional parts this deployment runs — GET /api/v1/capabilities
// (api.md §2, deploy-runbook.md "Capabilities"). Derived by the server from
// its own settings; the web only reads it and hides what is off.

export const CAPABILITY_NAMES = [
  "uploads_images",
  "uploads_video",
  "reels",
  "live",
  "ads_media",
  "realtime",
  "press_buyers",
] as const;

export type CapabilityName = (typeof CAPABILITY_NAMES)[number];

export type Capabilities = Record<CapabilityName, boolean>;

/** Every part on: TEST_MODE, an unreachable API (the typed error still guards) and tests. */
export const ALL_CAPABILITIES: Capabilities = {
  uploads_images: true,
  uploads_video: true,
  reels: true,
  live: true,
  ads_media: true,
  realtime: true,
  press_buyers: true,
};

/** Parts a server without the key does not run: an older API reads as off. */
const OFF_UNLESS_REPORTED: readonly CapabilityName[] = ["press_buyers"];

/** Only a part the server says is off (`false`) is off; an absent key reads as on, except press_buyers, which reads as off until reported. */
export function readCapabilities(body: unknown): Capabilities {
  const raw = (body ?? {}) as Partial<Record<CapabilityName, unknown>>;
  const out = { ...ALL_CAPABILITIES };
  for (const name of CAPABILITY_NAMES) {
    if (OFF_UNLESS_REPORTED.includes(name)) out[name] = raw[name] === true;
    else if (raw[name] === false) out[name] = false;
  }
  return out;
}

/** The quiet line a screen shows where a part is off: honest, no promise of a date. */
export const CAPABILITY_COPY: Record<
  Exclude<CapabilityName, "realtime">,
  { title: string; body: string }
> = {
  uploads_images: {
    title: N_("Photo uploads aren’t available on this site yet"),
    body: N_("You can still browse, message and keep your measurements."),
  },
  uploads_video: {
    title: N_("Video uploads aren’t available on this site yet"),
    body: N_("Photos work as usual."),
  },
  reels: {
    title: N_("Reels aren’t available on this site yet"),
    body: N_("Looks, stories and messages work as usual."),
  },
  live: {
    title: N_("Live isn’t available on this site yet"),
    body: N_("Events and fashion weeks work as usual."),
  },
  ads_media: {
    title: N_("Ads aren’t available on this site yet"),
    body: N_("Your existing campaigns and receipts stay as they are."),
  },
  press_buyers: {
    title: N_("Press and buyer accounts aren’t available on this site yet"),
    body: N_("Everything else works as usual."),
  },
};
