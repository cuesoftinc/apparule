// @vitest-environment node

import { describe, expect, it, vi } from "vitest";
import {
  callerAddress,
  checkSigningWithCommon,
  clientAddressHeader,
  signClientAddress,
  suspectCallerAddress,
  warnSuspectCallerAddress,
} from "./client-address";

const SECRET = "0123456789abcdef0123456789abcdef";

describe("client address for api/common", () => {
  it("signs the way api/common checks (shared test vector)", () => {
    expect(
      signClientAddress(SECRET, "203.0.113.50", new Date(1_700_000_000_000)),
    ).toBe(
      "203.0.113.50;1700000000;330417f696de4b6d140c5e79b4a77c7b26aeb4a1a65a0d6679125c764e0c0b09",
    );
  });

  it("reads the address the trusted hops from the right", () => {
    expect(callerAddress("198.51.100.9, 203.0.113.7", 1)).toBe("203.0.113.7");
    expect(callerAddress("198.51.100.9, 203.0.113.7", 2)).toBe("198.51.100.9");
    expect(callerAddress("2001:db8::1", 1)).toBe("2001:db8::1");
  });

  it("has no address when it cannot be read", () => {
    expect(callerAddress(null, 1)).toBeNull();
    expect(callerAddress("203.0.113.7", 0)).toBeNull();
    expect(callerAddress("203.0.113.7", 2)).toBeNull();
    expect(callerAddress("not-an-ip", 1)).toBeNull();
  });

  it("sends nothing without a secret or a readable address", () => {
    expect(clientAddressHeader("203.0.113.7", 1, "")).toBeNull();
    expect(clientAddressHeader(null, 1, SECRET)).toBeNull();
    expect(clientAddressHeader("203.0.113.7", 0, SECRET)).toBeNull();
    expect(clientAddressHeader("203.0.113.7", 1, SECRET)).toMatch(
      /^203\.0\.113\.7;\d+;[0-9a-f]{64}$/,
    );
  });
});

describe("a hop count that reads a proxy and not a person", () => {
  it("is suspected for internal and Google front-end addresses", () => {
    for (const ip of [
      "10.1.2.3",
      "172.31.0.9",
      "192.168.1.1",
      "127.0.0.1",
      "100.64.0.1",
      "::1",
      "fd12:3456::1",
      "fe80::1",
      "::ffff:10.0.0.1",
    ])
      expect(suspectCallerAddress(ip), ip).toMatch(/internal address/);
    for (const ip of ["130.211.1.5", "35.191.200.1"])
      expect(suspectCallerAddress(ip), ip).toMatch(/Google front end/);
  });

  it("is not suspected for a public address", () => {
    for (const ip of ["203.0.113.7", "172.32.0.1", "35.192.0.1", "2001:db8::1"])
      expect(suspectCallerAddress(ip), ip).toBeNull();
  });

  it("is suspected when the platform names another caller", () => {
    expect(suspectCallerAddress("203.0.113.7", "198.51.100.9")).toMatch(
      /platform says the caller is 198\.51\.100\.9/,
    );
    expect(suspectCallerAddress("203.0.113.7", "203.0.113.7")).toBeNull();
    expect(suspectCallerAddress("203.0.113.7", "not-an-ip")).toBeNull();
    expect(suspectCallerAddress("203.0.113.7", null)).toBeNull();
  });

  it("logs once a minute and still signs the address it read", () => {
    const error = vi.spyOn(console, "error").mockImplementation(() => {});
    try {
      const sent = clientAddressHeader(
        "198.51.100.9, 35.191.4.4",
        1,
        SECRET,
        "198.51.100.9",
      );
      expect(sent).toMatch(/^35\.191\.4\.4;\d+;[0-9a-f]{64}$/);
      expect(error).toHaveBeenCalledTimes(1);
      expect(String(error.mock.calls[0][0])).toContain("TRUSTED_PROXY_HOPS=1");
      clientAddressHeader("198.51.100.9, 35.191.4.4", 1, SECRET);
      expect(error).toHaveBeenCalledTimes(1);
      const later = Date.now() + 61_000;
      expect(warnSuspectCallerAddress("x", 1, later)).toBe(true);
      expect(warnSuspectCallerAddress("x", 1, later + 1000)).toBe(false);
    } finally {
      error.mockRestore();
    }
  });

  it("stays quiet when the address is a person's", () => {
    const error = vi.spyOn(console, "error").mockImplementation(() => {});
    try {
      clientAddressHeader("203.0.113.7, 35.191.4.4", 2, SECRET, "203.0.113.7");
      expect(error).not.toHaveBeenCalled();
    } finally {
      error.mockRestore();
    }
  });
});

describe("start-up check with common", () => {
  const reply = (status: number, body: unknown) =>
    new Response(typeof body === "string" ? body : JSON.stringify(body), {
      status,
    });
  const check = (
    fetchImpl: typeof fetch,
    apiUrl: string | undefined = "http://c",
  ) => checkSigningWithCommon(apiUrl, SECRET, { fetchImpl, gapMs: 0 });

  it("reads common's answer", async () => {
    expect(await check(async () => reply(200, { verified: true }))).toBe(
      "verified",
    );
    expect(await check(async () => reply(200, { verified: false }))).toBe(
      "rejected",
    );
  });

  it("is unknown when common cannot say", async () => {
    expect(await check(async () => reply(404, {}))).toBe("unknown");
    expect(await check(async () => reply(500, {}))).toBe("unknown");
    expect(await check(async () => reply(200, "not json"))).toBe("unknown");
    expect(await check(async () => reply(200, { verified: "yes" }))).toBe(
      "unknown",
    );
    expect(
      await check(async () => {
        throw new Error("connect ECONNREFUSED");
      }),
    ).toBe("unknown");
    expect(await check(async () => reply(200, {}), undefined)).toBe("unknown");
  });

  it("asks again before giving up, and takes a later answer", async () => {
    const fetchImpl = vi
      .fn()
      .mockRejectedValueOnce(new Error("starting"))
      .mockResolvedValueOnce(reply(200, { verified: false }));
    expect(await check(fetchImpl)).toBe("rejected");
    expect(fetchImpl).toHaveBeenCalledTimes(2);
  });

  it("signs the probe with the secret and a documentation address", async () => {
    const fetchImpl = vi.fn(async () => reply(200, { verified: true }));
    await check(fetchImpl as unknown as typeof fetch);
    const init = fetchImpl.mock.calls[0] as unknown as [string, RequestInit];
    const value = (init[1].headers as Record<string, string>)[
      "x-apparule-client"
    ];
    const [ip, seconds] = value.split(";");
    expect(ip).toBe("192.0.2.1");
    expect(value).toBe(
      signClientAddress(SECRET, ip, new Date(Number(seconds) * 1000)),
    );
  });
});
