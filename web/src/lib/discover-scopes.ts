// Discover search results come in five scopes (Top, Looks, Designers, Reels,
// Live), as in the phone app; Reels and Live only where the deployment runs
// them. Reels and Live match on the typed words in their own text.
import type { LiveTileItem } from "@/controllers/use-live-board";
import type { Reel } from "@/models";
import { N_ } from "@/i18n/marker";

export const SCOPE_ORDER = [
  "top",
  "looks",
  "designers",
  "reels",
  "live",
] as const;
export type DiscoverScope = (typeof SCOPE_ORDER)[number];

export const SCOPE_LABEL: Record<DiscoverScope, string> = {
  top: N_("Top"),
  looks: N_("Looks"),
  designers: N_("Designers"),
  reels: N_("Reels"),
  live: N_("Live"),
};

/** The scopes this deployment offers. */
export function scopesFor(caps: {
  reels: boolean;
  live: boolean;
}): DiscoverScope[] {
  return SCOPE_ORDER.filter(
    (s) => (s !== "reels" || caps.reels) && (s !== "live" || caps.live),
  );
}

const has = (text: string | null | undefined, needle: string) =>
  (text ?? "").toLowerCase().includes(needle);

export function reelMatches(reel: Reel, query: string): boolean {
  const q = query.trim().toLowerCase();
  if (!q) return true;
  return (
    has(reel.caption, q) ||
    has(reel.designer.username, q) ||
    has(reel.designer.display_name, q)
  );
}

export function tileMatches(tile: LiveTileItem, query: string): boolean {
  const q = query.trim().toLowerCase();
  if (!q) return true;
  if (tile.kind === "replay") {
    return (
      has(tile.reel.caption, q) ||
      has(tile.reel.designer.username, q) ||
      has(tile.reel.designer.display_name, q)
    );
  }
  return (
    has(tile.stream.title, q) ||
    has(tile.stream.host.username, q) ||
    has(tile.stream.host.display_name, q)
  );
}
