import type { AdPlacement } from "@/models/entities/ads";

/** The placements an estimate asks for: the campaign's own, never empty. */
export function placementsFor(placements: AdPlacement[]): AdPlacement[] {
  return placements.length > 0 ? placements : ["feed"];
}
