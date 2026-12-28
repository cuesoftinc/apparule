// @vitest-environment node

import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { GET, POST } from "./route";

const params = (path: string[]) => ({ params: Promise.resolve({ path }) });

describe("/api/v1 proxy (system-design.md §7.1)", () => {
  const calls: Array<{ url: string; init: RequestInit }> = [];

  beforeEach(() => {
    process.env.API_URL = "http://common:8080";
    process.env.UPLOADS_URL = "http://uploads:8082";
    vi.stubGlobal(
      "fetch",
      vi.fn(async (url: string, init: RequestInit) => {
        calls.push({ url, init });
        return new Response(JSON.stringify({ ok: true }), {
          status: 201,
          headers: {
            "content-type": "application/json",
            "retry-after": "7",
            "set-cookie": "x=1",
          },
        });
      }),
    );
  });

  afterEach(() => {
    vi.unstubAllGlobals();
    calls.length = 0;
  });

  it("sends API calls to common with the auth and idempotency headers", async () => {
    const response = await POST(
      new Request("http://web.local/api/v1/me/sessions?x=1", {
        method: "POST",
        headers: {
          Authorization: "Bearer t",
          "Idempotency-Key": "k",
          "Content-Type": "application/json",
          Cookie: "session=secret",
        },
        body: JSON.stringify({ input_height_cm: 168 }),
      }),
      params(["me", "sessions"]),
    );
    expect(calls[0].url).toBe("http://common:8080/api/v1/me/sessions?x=1");
    const sent = calls[0].init.headers as Headers;
    expect(sent.get("authorization")).toBe("Bearer t");
    expect(sent.get("idempotency-key")).toBe("k");
    expect(sent.get("cookie")).toBe("session=secret");
    expect(response.status).toBe(201);
    expect(response.headers.get("retry-after")).toBe("7");
    expect(response.headers.get("set-cookie")).toBe("x=1");
  });

  it("passes a store build's store name to common for the capability report", async () => {
    await GET(
      new Request("http://web.local/api/v1/capabilities", {
        headers: { "X-Apparule-Store": "app_store" },
      }),
      params(["capabilities"]),
    );
    await GET(
      new Request("http://web.local/api/v1/capabilities"),
      params(["capabilities"]),
    );
    expect(calls).toHaveLength(2);
    expect((calls[0].init.headers as Headers).get("x-apparule-store")).toBe(
      "app_store",
    );
    expect((calls[1].init.headers as Headers).has("x-apparule-store")).toBe(
      false,
    );
  });

  it("passes the answers the web can act on to common, so a portrait may ask which body", async () => {
    await POST(
      new Request("http://web.local/api/v1/me/measure/portrait", {
        method: "POST",
        headers: { "X-Apparule-Handles": "body_choice_required" },
      }),
      params(["me", "measure", "portrait"]),
    );
    expect((calls[0].init.headers as Headers).get("x-apparule-handles")).toBe(
      "body_choice_required",
    );
  });

  it("passes the page's language to common, so the sign-in email and the account's language follow it", async () => {
    await POST(
      new Request("http://web.local/api/v1/auth/email/code", {
        method: "POST",
        headers: {
          "Accept-Language": "fr",
          "Content-Type": "application/json",
        },
        body: "{}",
      }),
      params(["auth", "email", "code"]),
    );
    await GET(new Request("http://web.local/api/v1/me"), params(["me"]));
    expect((calls[0].init.headers as Headers).get("accept-language")).toBe(
      "fr",
    );
    expect((calls[1].init.headers as Headers).has("accept-language")).toBe(
      false,
    );
  });

  const stubAddressEnv = () => {
    vi.stubEnv("TRUSTED_PROXY_HOPS", "4");
    vi.stubEnv("CLIENT_ADDRESS_SECRET", "0123456789abcdef0123456789abcdef");
    vi.stubEnv("ORIGIN_PROOF_SECRET", "edge-secret-0123456789");
  };
  const codeRequest = (headers: Record<string, string>) =>
    new Request("http://web.local/api/v1/auth/email/code", {
      method: "POST",
      headers,
      body: "{}",
    });
  const sentAddress = () =>
    (calls[0].init.headers as Headers).get("x-apparule-client");

  it("tells common the Cloudflare visitor's address, signed, when the edge proof is present", async () => {
    stubAddressEnv();
    try {
      await POST(
        codeRequest({
          "X-Origin-Proof": "edge-secret-0123456789",
          "CF-Connecting-IP": "203.0.113.7",
          "X-Forwarded-For":
            "198.51.100.1, 203.0.113.7, 172.71.1.1, 35.219.1.1, 192.178.13.1",
          "X-Fah-Client-Ip": "172.71.1.1",
          "X-Apparule-Client": "198.51.100.200;1;forged",
        }),
        params(["auth", "email", "code"]),
      );
      expect(sentAddress()).toMatch(/^203\.0\.113\.7;\d+;[0-9a-f]{64}$/);
      expect(
        (calls[0].init.headers as Headers).get("x-origin-proof"),
      ).toBeNull();
    } finally {
      vi.unstubAllEnvs();
    }
  });

  it("believes the previous edge proof only while ORIGIN_PROOF_SECRET_PREVIOUS is set", async () => {
    stubAddressEnv();
    const send = async () => {
      calls.length = 0;
      await POST(
        codeRequest({
          "X-Origin-Proof": "edge-secret-before",
          "CF-Connecting-IP": "203.0.113.7",
          "X-Fah-Client-Ip": "203.0.113.50",
        }),
        params(["auth", "email", "code"]),
      );
      return sentAddress();
    };
    try {
      expect(await send()).toMatch(/^203\.0\.113\.50;/);
      vi.stubEnv("ORIGIN_PROOF_SECRET_PREVIOUS", " edge-secret-before\n");
      expect(await send()).toMatch(/^203\.0\.113\.7;/);
    } finally {
      vi.unstubAllEnvs();
    }
  });

  it("counts a caller by the address the platform saw when it forges forwarded addresses without the edge proof", async () => {
    stubAddressEnv();
    const forged = {
      "CF-Connecting-IP": "198.51.100.200",
      "X-Forwarded-For":
        "198.51.100.200, 198.51.100.201, 198.51.100.202, 198.51.100.203",
      "X-Fah-Client-Ip": "203.0.113.50",
    };
    try {
      const attempts: Record<string, string>[] = [
        {},
        { "X-Origin-Proof": "wrong-secret" },
        { "X-Origin-Proof": "" },
      ];
      for (const proof of attempts) {
        calls.length = 0;
        await POST(
          codeRequest({ ...forged, ...proof }),
          params(["auth", "email", "code"]),
        );
        expect(sentAddress(), JSON.stringify(proof)).toMatch(
          /^203\.0\.113\.50;\d+;[0-9a-f]{64}$/,
        );
      }
    } finally {
      vi.unstubAllEnvs();
    }
  });

  it("sends no address without the platform's, or with no origin proof secret set", async () => {
    stubAddressEnv();
    try {
      await POST(
        codeRequest({
          "X-Origin-Proof": "wrong-secret",
          "X-Forwarded-For":
            "198.51.100.200, 198.51.100.201, 198.51.100.202, 198.51.100.203",
        }),
        params(["auth", "email", "code"]),
      );
      expect(sentAddress()).toBeNull();
      calls.length = 0;
      vi.stubEnv("ORIGIN_PROOF_SECRET", "");
      await POST(
        codeRequest({
          "X-Origin-Proof": "",
          "CF-Connecting-IP": "198.51.100.200",
          "X-Fah-Client-Ip": "203.0.113.50",
        }),
        params(["auth", "email", "code"]),
      );
      expect(sentAddress()).toMatch(/^203\.0\.113\.50;/);
    } finally {
      vi.unstubAllEnvs();
    }
  });

  it("sends no address, and warns, for a request from a Cloudflare edge it cannot prove", async () => {
    stubAddressEnv();
    const warn = vi.spyOn(console, "warn").mockImplementation(() => {});
    try {
      await POST(
        codeRequest({
          "X-Forwarded-For": "198.51.100.200, 203.0.113.7, 172.71.1.1",
          "CF-Connecting-IP": "198.51.100.200",
          "X-Fah-Client-Ip": "172.71.1.1",
        }),
        params(["auth", "email", "code"]),
      );
      expect(sentAddress()).toBeNull();
      expect(warn).toHaveBeenCalledTimes(1);
      expect(String(warn.mock.calls[0][0])).toMatch(
        /^web caller not attributed: .*\(no X-Origin-Proof on a request from a Cloudflare address\); 1 such request since the last line$/,
      );
    } finally {
      warn.mockRestore();
      vi.unstubAllEnvs();
    }
  });

  it("sends no address, and warns, when a stamped request's hop count does not reach the edge's entry", async () => {
    vi.stubEnv("TRUSTED_PROXY_HOPS", "1");
    vi.stubEnv("CLIENT_ADDRESS_SECRET", "0123456789abcdef0123456789abcdef");
    vi.stubEnv("ORIGIN_PROOF_SECRET", "edge-secret-0123456789");
    const warn = vi.spyOn(console, "warn").mockImplementation(() => {});
    try {
      await POST(
        new Request("http://web.local/api/v1/auth/email/code", {
          method: "POST",
          headers: {
            "X-Origin-Proof": "edge-secret-0123456789",
            "X-Forwarded-For": "198.51.100.9, 203.0.113.50",
            "X-Fah-Client-Ip": "198.51.100.9",
          },
          body: "{}",
        }),
        params(["auth", "email", "code"]),
      );
      expect(sentAddress()).toBeNull();
      expect(warn).toHaveBeenCalledTimes(1);
      expect(String(warn.mock.calls[0][0])).toContain(
        "TRUSTED_PROXY_HOPS=1 is not the one the edge appended",
      );
    } finally {
      warn.mockRestore();
      vi.unstubAllEnvs();
    }
  });

  it("forwards no address when none is configured, and none to uploads", async () => {
    await POST(
      new Request("http://web.local/api/v1/auth/email/code", {
        method: "POST",
        headers: {
          "X-Forwarded-For": "203.0.113.7",
          "X-Apparule-Client": "198.51.100.200;1;forged",
        },
        body: "{}",
      }),
      params(["auth", "email", "code"]),
    );
    expect((calls[0].init.headers as Headers).has("x-apparule-client")).toBe(
      false,
    );
    vi.stubEnv("TRUSTED_PROXY_HOPS", "1");
    vi.stubEnv("CLIENT_ADDRESS_SECRET", "0123456789abcdef0123456789abcdef");
    try {
      await POST(
        new Request("http://web.local/api/v1/uploads", {
          method: "POST",
          headers: { "X-Forwarded-For": "203.0.113.7" },
          body: "f",
        }),
        params(["uploads"]),
      );
      expect((calls[1].init.headers as Headers).has("x-apparule-client")).toBe(
        false,
      );
    } finally {
      vi.unstubAllEnvs();
    }
  });

  it("answers 502 without calling out when production has no API URL", async () => {
    delete process.env.API_URL;
    vi.stubEnv("NODE_ENV", "production");
    try {
      const response = await GET(
        new Request("http://web.local/api/v1/health"),
        params(["health"]),
      );
      expect(response.status).toBe(502);
      expect(calls).toHaveLength(0);
    } finally {
      vi.unstubAllEnvs();
    }
  });

  it("keeps the session cookie away from the uploads gateway", async () => {
    await POST(
      new Request("http://web.local/api/v1/uploads", {
        method: "POST",
        headers: { "Upload-Ticket": "v1.a.b", Cookie: "session=secret" },
        body: "file",
      }),
      params(["uploads"]),
    );
    expect((calls[0].init.headers as Headers).get("cookie")).toBeNull();
  });

  it("passes the Google redirect and its state cookie through untouched", async () => {
    vi.stubGlobal(
      "fetch",
      vi.fn(async () => {
        const headers = new Headers({ location: "https://accounts.example/o" });
        headers.append("set-cookie", "state=a; HttpOnly");
        headers.append("set-cookie", "other=b");
        return new Response(null, { status: 302, headers });
      }),
    );
    const response = await GET(
      new Request("http://web.local/api/v1/auth/sso/google?cv=abc"),
      params(["auth", "sso", "google"]),
    );
    expect(response.status).toBe(302);
    expect(response.headers.get("location")).toBe("https://accounts.example/o");
    expect(response.headers.getSetCookie()).toEqual([
      "state=a; HttpOnly",
      "other=b",
    ]);
  });

  it("sends uploads to the gateway with the ticket", async () => {
    await POST(
      new Request("http://web.local/api/v1/uploads", {
        method: "POST",
        headers: { "Upload-Ticket": "v1.a.b" },
        body: "file",
      }),
      params(["uploads"]),
    );
    expect(calls[0].url).toBe("http://uploads:8082/api/v1/uploads");
    expect((calls[0].init.headers as Headers).get("upload-ticket")).toBe(
      "v1.a.b",
    );
  });

  it("answers 502 in the error envelope when the backend is down", async () => {
    vi.stubGlobal(
      "fetch",
      vi.fn(async () => Promise.reject(new Error("ECONNREFUSED"))),
    );
    const response = await GET(
      new Request("http://web.local/api/v1/feed"),
      params(["feed"]),
    );
    expect(response.status).toBe(502);
    expect((await response.json()).error.code).toBe("backend_unavailable");
  });
  it("echoes the caller's request id on its own 502, and forwards it to the API", async () => {
    await GET(
      new Request("http://web.local/api/v1/feed", {
        headers: { "X-Request-Id": "rid-1" },
      }),
      params(["feed"]),
    );
    expect((calls[0].init.headers as Headers).get("x-request-id")).toBe(
      "rid-1",
    );
    vi.stubGlobal(
      "fetch",
      vi.fn(async () => Promise.reject(new Error("ECONNREFUSED"))),
    );
    const down = await GET(
      new Request("http://web.local/api/v1/feed", {
        headers: { "X-Request-Id": "rid-2" },
      }),
      params(["feed"]),
    );
    expect(down.status).toBe(502);
    expect(down.headers.get("x-request-id")).toBe("rid-2");
    const noId = await GET(
      new Request("http://web.local/api/v1/feed"),
      params(["feed"]),
    );
    expect(noId.headers.get("x-request-id")).toBeNull();
  });
});
