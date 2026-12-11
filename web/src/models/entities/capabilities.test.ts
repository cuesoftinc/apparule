import { describe, expect, it } from "vitest";
import {
  ALL_CAPABILITIES,
  CAPABILITY_COPY,
  readCapabilities,
} from "./capabilities";

describe("readCapabilities", () => {
  it("reads the seven booleans the server reports", () => {
    expect(
      readCapabilities({
        uploads_images: true,
        uploads_video: false,
        reels: false,
        live: false,
        ads_media: true,
        realtime: false,
        press_buyers: true,
      }),
    ).toEqual({
      uploads_images: true,
      uploads_video: false,
      reels: false,
      live: false,
      ads_media: true,
      realtime: false,
      press_buyers: true,
    });
  });

  it("reads everything as on, except press and buyer accounts, when nothing usable came back", () => {
    for (const body of [null, undefined, {}, "x", []]) {
      expect(readCapabilities(body)).toEqual({
        ...ALL_CAPABILITIES,
        press_buyers: false,
      });
    }
  });

  it("reads press and buyer accounts as off when an older server omits the key", () => {
    const older = {
      uploads_images: true,
      uploads_video: true,
      reels: true,
      live: true,
      ads_media: true,
      realtime: true,
    };
    expect(readCapabilities(older).press_buyers).toBe(false);
    expect(
      readCapabilities({ ...older, press_buyers: "yes" }).press_buyers,
    ).toBe(false);
    expect(
      readCapabilities({ ...older, press_buyers: true }).press_buyers,
    ).toBe(true);
  });

  it("turns off only a part the server says is false", () => {
    const got = readCapabilities({ reels: false, live: "no", ads_media: 0 });
    expect(got.reels).toBe(false);
    expect(got.live).toBe(true);
    expect(got.ads_media).toBe(true);
  });
});

describe("CAPABILITY_COPY", () => {
  it("says it plainly and never promises a date", () => {
    for (const { title, body } of Object.values(CAPABILITY_COPY)) {
      expect(title).toMatch(/available on this site yet$/);
      expect(`${title} ${body}`.toLowerCase()).not.toContain("soon");
    }
  });
});
