// @vitest-environment node
// The mock media upload takes the event_cover kind a portfolio picture uses, as images only.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { getStore, resetStore } from "@/mocks/store";
import { POST } from "./route";

beforeEach(() => {
  vi.stubEnv("NEXT_PUBLIC_TEST_MODE", "true");
  resetStore();
});
afterEach(() => vi.unstubAllEnvs());

function upload(kind: string, type: string) {
  const form = new FormData();
  form.set("image", new File(["x"], "walk.jpg", { type }));
  form.set("kind", kind);
  return POST(
    new Request("http://test/api/mock/v1/media", {
      method: "POST",
      body: form,
    }),
  );
}

describe("POST /api/mock/v1/media kind event_cover", () => {
  it("stores an image", async () => {
    const res = await upload("event_cover", "image/jpeg");
    expect(res.status).toBe(201);
    expect(await res.json()).toMatchObject({ id: expect.any(String) });
  });

  it("refuses a video and an unknown kind", async () => {
    expect((await upload("event_cover", "video/mp4")).status).toBe(422);
    expect((await upload("portfolio", "image/jpeg")).status).toBe(422);
  });
});

// PNG signature + IHDR carrying the size: all the gate's square test reads.
function png(width: number, height: number): Uint8Array<ArrayBuffer> {
  const bytes = new Uint8Array(33);
  bytes.set([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
  bytes.set([0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52], 8);
  new DataView(bytes.buffer).setUint32(16, width);
  new DataView(bytes.buffer).setUint32(20, height);
  return bytes;
}

function avatar(
  bytes: Uint8Array<ArrayBuffer>,
  type = "image/png",
  actor = "kiki.adeyemi",
) {
  const form = new FormData();
  form.set("image", new File([bytes], "me.png", { type }));
  form.set("kind", "avatar");
  return POST(
    new Request("http://test/api/mock/v1/media", {
      method: "POST",
      body: form,
      headers: { "x-mock-actor": actor },
    }),
  );
}

describe("POST /api/mock/v1/media kind avatar", () => {
  it("stores one square image for the caller", async () => {
    const res = await avatar(png(600, 600));
    expect(res.status).toBe(201);
    const { id } = await res.json();
    expect(getStore().media.get(id)).toMatchObject({
      kind: "avatar",
      owner: "kiki.adeyemi",
    });
  });

  it("allows a 1% difference and refuses a wider one", async () => {
    expect((await avatar(png(1000, 991))).status).toBe(201);
    const res = await avatar(png(1000, 900));
    expect(res.status).toBe(422);
    expect((await res.json()).error.message).toBe(
      "A profile photo must be square",
    );
  });

  it("refuses bytes that are no picture, and a video", async () => {
    expect((await avatar(new Uint8Array([1, 2, 3]))).status).toBe(422);
    expect((await avatar(png(5, 5), "video/mp4")).status).toBe(422);
  });
});
