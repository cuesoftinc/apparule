// @vitest-environment node
// The mock render and consent routes keep the contract's statuses.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { resetStore } from "@/mocks/store";
import { resetTryOnMock } from "@/mocks/try-on-store";
import { PUT as putConsent } from "@/app/api/mock/v1/me/try-on-consent/route";
import { DELETE, POST } from "./route";

const ctx = { params: Promise.resolve({ id: "post-ankara-gown" }) };
const post = (body: unknown = {}) =>
  POST(
    new Request("http://test/render", {
      method: "POST",
      body: JSON.stringify(body),
    }),
    ctx,
  );

beforeEach(() => {
  vi.stubEnv("NEXT_PUBLIC_TEST_MODE", "true");
  resetStore();
  resetTryOnMock();
});
afterEach(() => vi.unstubAllEnvs());

describe("mock try-on render routes", () => {
  it("409 consent_required, then 202, then 200 with the picture", async () => {
    const first = await post();
    expect(first.status).toBe(409);
    expect((await first.json()).error.code).toBe("consent_required");
    const consent = await putConsent(
      new Request("http://test/c", {
        method: "PUT",
        body: JSON.stringify({ try_on_photo_consent: true }),
      }),
    );
    expect(await consent.json()).toEqual({ try_on_photo_consent: true });
    expect((await post({ fabric_id: "satin" })).status).toBe(202);
    const done = await post({ fabric_id: "satin" });
    expect(done.status).toBe(200);
    expect(await done.json()).toMatchObject({
      status: "ready",
      person_kind: "photo",
    });
  });

  it("DELETE answers 204; the routes are closed outside TEST_MODE", async () => {
    const del = await DELETE(
      new Request("http://test/render", { method: "DELETE" }),
      ctx,
    );
    expect(del.status).toBe(204);
    vi.stubEnv("NEXT_PUBLIC_TEST_MODE", "false");
    expect((await post()).status).toBe(404);
  });
});
