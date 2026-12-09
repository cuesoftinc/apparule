import { describe, expect, it } from "vitest";
import type { Reel } from "@/models";
import type { LiveTileItem } from "@/controllers/use-live-board";
import {
  reelMatches,
  scopesFor,
  SCOPE_ORDER,
  tileMatches,
} from "./discover-scopes";

const who = {
  id: "a",
  username: "amara.designs",
  display_name: "Amara Designs",
};
const reel = { caption: "Ankara midi gown", designer: who } as unknown as Reel;

describe("discover scopes", () => {
  it("offers every scope when the deployment runs reels and live", () => {
    expect(scopesFor({ reels: true, live: true })).toEqual([...SCOPE_ORDER]);
  });

  it("leaves out the parts the deployment does not run", () => {
    expect(scopesFor({ reels: false, live: true })).toEqual([
      "top",
      "looks",
      "designers",
      "live",
    ]);
    expect(scopesFor({ reels: false, live: false })).toEqual([
      "top",
      "looks",
      "designers",
    ]);
  });

  it("matches a reel on caption, handle and name", () => {
    expect(reelMatches(reel, "ankara")).toBe(true);
    expect(reelMatches(reel, "AMARA")).toBe(true);
    expect(reelMatches(reel, "kaftan")).toBe(false);
  });

  it("matches a live tile on title and host", () => {
    const live = {
      kind: "live",
      stream: { title: "Lagos Runway", host: who },
    } as unknown as LiveTileItem;
    expect(tileMatches(live, "runway")).toBe(true);
    expect(tileMatches(live, "amara")).toBe(true);
    expect(tileMatches(live, "paris")).toBe(false);
  });
});
