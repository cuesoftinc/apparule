// @vitest-environment node
// PATCH /api/mock/v1/me sets and removes the profile photo through an avatar upload.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { resetStore } from "@/mocks/store";
import { POST as upload } from "../media/route";
import { GET, PATCH } from "./route";

beforeEach(() => {
  vi.stubEnv("NEXT_PUBLIC_TEST_MODE", "true");
  resetStore();
});
afterEach(() => vi.unstubAllEnvs());

function png(width: number, height: number): Uint8Array<ArrayBuffer> {
  const bytes = new Uint8Array(33);
  bytes.set([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
  new DataView(bytes.buffer).setUint32(16, width);
  new DataView(bytes.buffer).setUint32(20, height);
  return bytes;
}

async function avatarUpload(kind = "avatar"): Promise<string> {
  const form = new FormData();
  form.set("image", new File([png(400, 400)], "me.png", { type: "image/png" }));
  form.set("kind", kind);
  const res = await upload(
    new Request("http://test/api/mock/v1/media", {
      method: "POST",
      body: form,
    }),
  );
  return (await res.json()).id;
}

const patch = (body: unknown) =>
  PATCH(
    new Request("http://test/api/mock/v1/me", {
      method: "PATCH",
      body: JSON.stringify(body),
    }),
  );

describe("PATCH /api/mock/v1/me avatar_media_id", () => {
  it("sets the photo, shows it on GET, and removes it with null", async () => {
    const id = await avatarUpload();
    const saved = await patch({ avatar_media_id: id });
    expect(saved.status).toBe(200);
    expect((await saved.json()).avatar_url).toBe(`/api/mock/v1/media/${id}`);
    const me = await GET(new Request("http://test/api/mock/v1/me"));
    expect((await me.json()).avatar_url).toBe(`/api/mock/v1/media/${id}`);

    const removed = await patch({ avatar_media_id: null });
    expect((await removed.json()).avatar_url).toBeNull();
  });

  it("answers a readable 422 for an upload of another kind", async () => {
    const res = await patch({ avatar_media_id: await avatarUpload("post") });
    expect(res.status).toBe(422);
    expect((await res.json()).error).toMatchObject({
      code: "validation_failed",
      message: "That upload is not a profile photo",
    });
  });
});
