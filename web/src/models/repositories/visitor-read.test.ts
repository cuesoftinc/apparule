// missingFor reads as the caller (their cookie) only for a page the person
// opened themselves; a page another site opened is decided by the anonymous
// read alone, so its 404 or 200 cannot leak what the visitor may see.
import { beforeEach, describe, expect, it, vi } from "vitest";

vi.mock("@/config/env", () => ({
  env: { testMode: true },
  serverEnv: () => ({}),
}));

import { missingFor } from "./visitor-read";

const fetchMock = vi.fn();
const caller = (headers: Record<string, string>) => ({
  get: (name: string) => headers[name] ?? null,
});
const sent = () =>
  fetchMock.mock.calls.map(
    ([, init]) => (init as { headers: Record<string, string> }).headers,
  );

beforeEach(() => {
  fetchMock.mockReset();
  vi.stubGlobal("fetch", fetchMock);
  // A 404 to the visitor; the caller's own read finds it.
  fetchMock.mockImplementation((_url: string, init: { headers: object }) =>
    Promise.resolve(
      "cookie" in init.headers
        ? new Response("{}", { status: 200 })
        : new Response(null, { status: 404 }),
    ),
  );
});

describe("missingFor", () => {
  it("opened from another site: no read as the caller, the visitor's 404 stands", async () => {
    for (const site of ["cross-site", "same-site"]) {
      fetchMock.mockClear();
      const from = caller({
        host: "app.test",
        cookie: "session=s",
        "sec-fetch-site": site,
      });
      expect(await missingFor(`/posts/p-${site}`, from)).toBe(true);
      expect(sent()).toHaveLength(1);
      expect(sent()[0]).not.toHaveProperty("cookie");
    }
  });

  it("opened on this site or typed: reads as the caller, with the site it came from", async () => {
    for (const site of ["same-origin", "none"]) {
      fetchMock.mockClear();
      const from = caller({
        host: "app.test",
        cookie: "session=s",
        "sec-fetch-site": site,
      });
      expect(await missingFor(`/posts/q-${site}`, from)).toBe(false);
      expect(sent()[1]).toMatchObject({
        cookie: "session=s",
        "sec-fetch-site": "same-origin",
      });
    }
  });

  it("with no Fetch Metadata forwards none, leaving the API's cookie check to decide", async () => {
    const from = caller({ host: "app.test", cookie: "session=s" });
    await missingFor("/posts/r", from);
    expect(sent()[1]).toMatchObject({ cookie: "session=s" });
    expect(sent()[1]).not.toHaveProperty("sec-fetch-site");
  });
});
