import { gateKindFor } from "./gate-kind";

describe("gateKindFor", () => {
  it("routes post media, attachments and the measurement photos", () => {
    expect(gateKindFor("post_media")).toBe("post");
    expect(gateKindFor("attachment")).toBe("attachment");
    expect(gateKindFor("capture")).toBe("capture");
    expect(gateKindFor("sketch")).toBe("attachment");
    expect(gateKindFor("avatar")).toBe("avatar");
  });

  it("judges story, Reel, ad creative and cover photos as posts", () => {
    for (const kind of [
      "story",
      "reel",
      "ad_creative",
      "event_cover",
      "live_cover",
    ] as const)
      expect(gateKindFor(kind)).toBe("post");
  });

  it("judges a story, Reel or ad creative clip as a video, and never a clip elsewhere", () => {
    for (const kind of ["story", "reel", "ad_creative"] as const)
      expect(gateKindFor(kind, "video")).toBe("video");
    expect(gateKindFor("post_media", "video")).toBe("post");
    expect(gateKindFor("capture", "video")).toBe("capture");
  });
});
