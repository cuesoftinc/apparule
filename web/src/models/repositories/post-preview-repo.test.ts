// @vitest-environment node

import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { postPreviewRepo } from "./post-preview-repo";

const ID = "0b1c2d3e-0000-4000-8000-000000000001";
const headers = (values: Record<string, string> = {}) => ({
  get: (name: string) => values[name.toLowerCase()] ?? null,
});

describe("postPreviewRepo (the /p/{id} link preview read)", () => {
  const calls: Array<{ url: string; init: RequestInit }> = [];
  let answer: () => Response;

  beforeEach(() => {
    process.env.API_URL = "http://common:8080";
    process.env.TRUSTED_PROXY_HOPS = "1";
    process.env.CLIENT_ADDRESS_SECRET = "0123456789abcdef0123456789abcdef";
    process.env.ORIGIN_PROOF_SECRET = "edge-secret-0123456789";
    answer = () =>
      Response.json({
        designer: { username: "zainab", display_name: "Atelier Zainab" },
        caption: "A dress",
      });
    vi.stubGlobal(
      "fetch",
      vi.fn(async (url: string, init: RequestInit) => {
        calls.push({ url, init });
        return answer();
      }),
    );
  });

  afterEach(() => {
    vi.unstubAllGlobals();
    vi.unstubAllEnvs();
    delete process.env.API_URL;
    delete process.env.TRUSTED_PROXY_HOPS;
    delete process.env.CLIENT_ADDRESS_SECRET;
    delete process.env.ORIGIN_PROOF_SECRET;
    calls.length = 0;
  });

  it("reads the post from common with no session and the visitor's signed address", async () => {
    const post = await postPreviewRepo.get(
      ID,
      headers({
        "x-origin-proof": "edge-secret-0123456789",
        "cf-connecting-ip": "203.0.113.9",
        authorization: "Bearer must-not-travel",
        cookie: "session=must-not-travel",
      }),
    );
    expect(post?.designer.username).toBe("zainab");
    expect(calls[0].url).toBe(`http://common:8080/api/v1/posts/${ID}`);
    const sent = calls[0].init.headers as Record<string, string>;
    expect(sent["x-apparule-client"]).toMatch(
      /^203\.0\.113\.9;\d+;[0-9a-f]{64}$/,
    );
    expect(Object.keys(sent)).toEqual(["x-apparule-client"]);
    expect(calls[0].init.cache).toBe("no-store");
  });

  it("believes the previous edge proof during a rotation", async () => {
    vi.stubEnv("ORIGIN_PROOF_SECRET_PREVIOUS", "edge-secret-before");
    await postPreviewRepo.get(
      ID,
      headers({
        "x-origin-proof": "edge-secret-before",
        "cf-connecting-ip": "203.0.113.9",
      }),
    );
    const sent = calls[0].init.headers as Record<string, string>;
    expect(sent["x-apparule-client"]).toMatch(/^203\.0\.113\.9;/);
  });

  it("counts a forged forwarded address as the platform's, without the edge proof", async () => {
    await postPreviewRepo.get(
      ID,
      headers({
        "cf-connecting-ip": "198.51.100.200",
        "x-forwarded-for": "198.51.100.200, 198.51.100.201",
        "x-fah-client-ip": "203.0.113.9",
      }),
    );
    const sent = calls[0].init.headers as Record<string, string>;
    expect(sent["x-apparule-client"]).toMatch(
      /^203\.0\.113\.9;\d+;[0-9a-f]{64}$/,
    );
  });

  it("sends no address when none can be read, and still reads", async () => {
    await postPreviewRepo.get(ID, headers());
    expect(calls[0].init.headers).toEqual({});
  });

  it("is null for a post that is not publicly readable", async () => {
    answer = () =>
      Response.json({ error: { code: "not_found" } }, { status: 404 });
    expect(await postPreviewRepo.get(ID, headers())).toBeNull();
    answer = () =>
      Response.json({ error: { code: "rate_limited" } }, { status: 429 });
    expect(await postPreviewRepo.get(ID, headers())).toBeNull();
    answer = () => Response.json({ unexpected: true });
    expect(await postPreviewRepo.get(ID, headers())).toBeNull();
  });

  it("is null when common is unreachable or slow, never a throw", async () => {
    vi.stubGlobal(
      "fetch",
      vi.fn(async () => {
        throw new TypeError("fetch failed");
      }),
    );
    expect(await postPreviewRepo.get(ID, headers())).toBeNull();
  });

  it("never calls out for an id that is not a post id", async () => {
    expect(await postPreviewRepo.get("../me", headers())).toBeNull();
    expect(await postPreviewRepo.get("not-a-uuid", headers())).toBeNull();
    expect(calls).toHaveLength(0);
  });

  it("without an API address it is null", async () => {
    delete process.env.API_URL;
    vi.stubEnv("NODE_ENV", "production");
    expect(await postPreviewRepo.get(ID, headers())).toBeNull();
    expect(calls).toHaveLength(0);
  });
});
