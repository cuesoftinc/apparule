// @vitest-environment node
// PATCH /api/mock/v1/me/language saves the interface language on the account, as the API does.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { resetStore } from "@/mocks/store";
import { GET } from "../route";
import { PATCH } from "./route";

beforeEach(() => {
  vi.stubEnv("NEXT_PUBLIC_TEST_MODE", "true");
  resetStore();
});
afterEach(() => vi.unstubAllEnvs());

const patch = (body: unknown) =>
  PATCH(
    new Request("http://test/api/mock/v1/me/language", {
      method: "PATCH",
      body: JSON.stringify(body),
    }),
  );

describe("PATCH /api/mock/v1/me/language", () => {
  it("starts with none, saves each of the five and shows it on GET /me", async () => {
    const before = await (
      await GET(new Request("http://test/api/mock/v1/me"))
    ).json();
    expect(before.language ?? null).toBeNull();
    for (const language of ["fr", "pt", "sw", "ar", "en"]) {
      const res = await patch({ language });
      expect(res.status).toBe(200);
      expect((await res.json()).language).toBe(language);
    }
    const after = await (
      await GET(new Request("http://test/api/mock/v1/me"))
    ).json();
    expect(after.language).toBe("en");
  });

  it.each([["de"], [""], ["FR"], [3], [null]])(
    "refuses %j with validation_failed",
    async (language) => {
      const res = await patch({ language });
      expect(res.status).toBe(422);
      expect((await res.json()).error.code).toBe("validation_failed");
    },
  );
});
