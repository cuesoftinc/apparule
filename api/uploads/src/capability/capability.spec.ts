import { ApiError } from "../errors/api-error";
import type { TargetKind } from "../ticket/ticket.service";
import {
  assertKindAvailable,
  assertVideoAvailable,
  capabilityUnavailable,
  capabilityWarning,
  TARGET_KINDS,
} from "./capability";

const off = { capabilities: { uploadsImages: false, uploadsVideo: false } };
const imagesOnly = {
  capabilities: { uploadsImages: true, uploadsVideo: false },
};
const on = { capabilities: { uploadsImages: true, uploadsVideo: true } };

const refusal = (run: () => void): ApiError | undefined => {
  try {
    run();
  } catch (error) {
    return error as ApiError;
  }
  return undefined;
};

describe("capabilityUnavailable", () => {
  it("is a 503 with a stable code, the capability and a plain sentence", () => {
    const error = capabilityUnavailable("reels");
    expect(error.getStatus()).toBe(503);
    expect(error.getResponse()).toEqual({
      error: {
        code: "capability_unavailable",
        message: "Reels aren't available on this site yet",
        details: { capability: "reels" },
      },
    });
  });
});

describe("assertKindAvailable", () => {
  const gated: TargetKind[] = [
    "post_media",
    "attachment",
    "story",
    "event_cover",
    "live_cover",
    "sketch",
    "avatar",
    "capture",
  ];

  it.each(gated)("refuses %s without the gate", (kind) => {
    const error = refusal(() => assertKindAvailable(off, kind));
    expect(error?.getStatus()).toBe(503);
    expect(error?.getResponse()).toMatchObject({
      error: { details: { capability: "uploads_images" } },
    });
  });

  it("names ad creatives and Reels for themselves", () => {
    expect(
      refusal(() => assertKindAvailable(off, "ad_creative"))?.getResponse(),
    ).toMatchObject({
      error: { details: { capability: "ads_media" } },
    });
    expect(
      refusal(() => assertKindAvailable(imagesOnly, "reel"))?.getResponse(),
    ).toMatchObject({
      error: { details: { capability: "reels" } },
    });
  });

  it("refuses nothing when everything is on, and photos when only video is off", () => {
    for (const kind of [...gated, "ad_creative", "reel"] as TargetKind[]) {
      expect(refusal(() => assertKindAvailable(on, kind))).toBeUndefined();
    }
    expect(
      refusal(() => assertKindAvailable(imagesOnly, "story")),
    ).toBeUndefined();
  });
});

describe("assertVideoAvailable", () => {
  it("refuses a clip where videos are off", () => {
    expect(
      refusal(() => assertVideoAvailable(imagesOnly, "story"))?.getResponse(),
    ).toMatchObject({
      error: { details: { capability: "uploads_video" } },
    });
    expect(
      refusal(() => assertVideoAvailable(imagesOnly, "reel"))?.getResponse(),
    ).toMatchObject({
      error: { details: { capability: "reels" } },
    });
  });

  it("lets a clip through where videos are on", () => {
    expect(refusal(() => assertVideoAvailable(on, "story"))).toBeUndefined();
  });
});

describe("capabilityWarning", () => {
  it("says no upload is accepted without the gate, and that is what is refused", () => {
    expect(capabilityWarning(off)).toMatch(/no upload is accepted/);
    for (const kind of TARGET_KINDS) {
      expect(refusal(() => assertKindAvailable(off, kind))?.getStatus()).toBe(
        503,
      );
    }
  });

  it("names clips alone when only video is off, and nothing when all is on", () => {
    expect(capabilityWarning(imagesOnly)).toMatch(/^VIDEO_UPLOADS_ENABLED/);
    expect(
      refusal(() => assertKindAvailable(imagesOnly, "capture")),
    ).toBeUndefined();
    expect(capabilityWarning(on)).toBeNull();
  });
});
