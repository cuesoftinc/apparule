// @vitest-environment node
// The mock media upload takes the event_cover kind a portfolio picture uses, as images only.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { resetStore } from "@/mocks/store";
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
