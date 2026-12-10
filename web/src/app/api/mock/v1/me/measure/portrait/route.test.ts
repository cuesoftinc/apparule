// @vitest-environment node
// The mock portrait route keeps the contract's statuses.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { resetStore } from "@/mocks/store";
import { resetTryOnMock } from "@/mocks/try-on-store";
import { PUT as putConsent } from "@/app/api/mock/v1/me/try-on-consent/route";
import { DELETE, GET, POST } from "./route";

const req = (method: string) => new Request("http://test/p", { method });

beforeEach(() => {
  vi.stubEnv("NEXT_PUBLIC_TEST_MODE", "true");
  resetStore();
  resetTryOnMock();
});
afterEach(() => vi.unstubAllEnvs());

describe("mock measure portrait route", () => {
  it("GET null, 409 consent_required, then 202, 200, GET the picture, DELETE 204", async () => {
    expect(await (await GET(req("GET"))).json()).toBeNull();
    const refused = await POST(req("POST"));
    expect(refused.status).toBe(409);
    expect((await refused.json()).error.code).toBe("consent_required");
    await putConsent(
      new Request("http://test/c", {
        method: "PUT",
        body: JSON.stringify({ try_on_photo_consent: true }),
      }),
    );
    expect((await POST(req("POST"))).status).toBe(202);
    const done = await POST(req("POST"));
    expect(done.status).toBe(200);
    expect(await done.json()).toMatchObject({
      status: "ready",
      person_kind: "photo",
    });
    expect(await (await GET(req("GET"))).json()).toMatchObject({
      status: "ready",
    });
    expect((await DELETE(req("DELETE"))).status).toBe(204);
    expect(await (await GET(req("GET"))).json()).toBeNull();
  });

  it("is closed outside TEST_MODE", async () => {
    vi.stubEnv("NEXT_PUBLIC_TEST_MODE", "false");
    expect((await POST(req("POST"))).status).toBe(404);
  });
});
