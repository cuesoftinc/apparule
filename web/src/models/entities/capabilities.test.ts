import { describe, expect, it } from "vitest";
import {
  ALL_CAPABILITIES,
  CAPABILITY_COPY,
  readCapabilities,
} from "./capabilities";

describe("readCapabilities", () => {
  it("reads the six booleans the server reports", () => {
    expect(
      readCapabilities({
        uploads_images: true,
        uploads_video: false,
        reels: false,
        live: false,
        ads_media: true,
        realtime: false,
      }),
    ).toEqual({
      uploads_images: true,
      uploads_video: false,
      reels: false,
      live: false,
      ads_media: true,
      realtime: false,
    });
  });

  it("reads everything as on when nothing usable came back", () => {
    for (const body of [null, undefined, {}, "x", []]) {
      expect(readCapabilities(body)).toEqual(ALL_CAPABILITIES);
    }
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
