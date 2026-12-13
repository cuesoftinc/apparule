// @vitest-environment node
// POST /api/mock/v1/posts/tag-suggestions: a deterministic suggestion that
// is never an error, and the vocabulary in every answer (R120).
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { TAG_VOCABULARY } from "@/lib/post-tags";
import { getStore, resetStore } from "@/mocks/store";
import { POST } from "./route";

beforeEach(() => {
  vi.stubEnv("NEXT_PUBLIC_TEST_MODE", "true");
  resetStore();
});
afterEach(() => vi.unstubAllEnvs());

const upload = (bytes: string) =>
  getStore().uploadMedia(Buffer.from(bytes).toString("base64"), "image/jpeg");

function suggest(body: unknown) {
  return POST(
    new Request("http://test/api/mock/v1/posts/tag-suggestions", {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify(body),
    }),
  );
}

describe("POST /api/mock/v1/posts/tag-suggestions", () => {
  it("reads the audience and tags a caption names", async () => {
    const { id } = upload("one");
    const res = await suggest({
      media: [{ media_id: id }],
      caption: "Embroidered agbada with a cotton cap for the groom",
    });
    expect(res.status).toBe(200);
    const body = await res.json();
    expect(body.audience).toBe("men");
    expect(body.tags).toEqual(expect.arrayContaining(["agbada", "cotton"]));
    expect(body.vocabulary).toEqual(TAG_VOCABULARY);
  });

  it("answers the same suggestion for the same picture, and always a valid one", async () => {
    const { id } = upload("a picture of a gown");
    const first = await (await suggest({ media: [{ media_id: id }] })).json();
    const again = await (await suggest({ media: [{ media_id: id }] })).json();
    expect(again).toEqual(first);
    expect(["women", "men", "unisex"]).toContain(first.audience);
    expect(first.tags.length).toBeLessThanOrEqual(6);
    const words = [
      ...TAG_VOCABULARY.garment,
      ...TAG_VOCABULARY.occasion,
      ...TAG_VOCABULARY.fabric,
    ];
    for (const tag of first.tags) expect(words).toContain(tag);
  });

  it("refuses no picture, five pictures and a picture that was not uploaded", async () => {
    const { id } = upload("x");
    expect((await suggest({ media: [] })).status).toBe(422);
    expect(
      (await suggest({ media: Array(5).fill({ media_id: id }) })).status,
    ).toBe(422);
    expect((await suggest({ media: [{ media_id: "nope" }] })).status).toBe(422);
  });
});
