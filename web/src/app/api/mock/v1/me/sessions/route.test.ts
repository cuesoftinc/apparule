// @vitest-environment node
// The capture fixtures answer as api/common does: a failed measuring is the
// answer to every replay of its key, and a new key is measured.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { resetStore } from "@/mocks/store";
import { POST } from "./route";

beforeEach(() => {
  vi.stubEnv("NEXT_PUBLIC_TEST_MODE", "true");
  resetStore();
});

afterEach(() => {
  vi.unstubAllEnvs();
});

function capture(key: string) {
  const form = new FormData();
  const jpeg = (name: string) => new File(["x"], name, { type: "image/jpeg" });
  form.set("image_front", jpeg("pipeline_busy-front.jpg"));
  form.set("image_side", jpeg("pipeline_busy-side.jpg"));
  form.set("input_height_cm", "168");
  return POST(
    new Request("http://test/api/mock/v1/me/sessions", {
      method: "POST",
      body: form,
      headers: { "Idempotency-Key": key },
    }),
  );
}

describe("POST /api/mock/v1/me/sessions, photos whose measuring failed", () => {
  it("fails for its key on every replay and measures under a new key", async () => {
    const first = await capture("key-a");
    expect(first.status).toBe(503);
    expect((await first.json()).error.code).toBe("pipeline_busy");
    expect((await capture("key-a")).status).toBe(503);
    expect((await capture("key-b")).status).toBe(201);
  });
});
