// @vitest-environment node

import { describe, expect, it, vi } from "vitest";
import {
  callerAddress,
  checkSigningWithCommon,
  clientAddressHeader,
  signClientAddress,
  originProven,
  suspectCallerAddress,
  visitorAddress,
  warnSuspectCallerAddress,
} from "./client-address";

const SECRET = "0123456789abcdef0123456789abcdef";
const PROOF = "edge-secret-0123456789";

const headers = (values: Record<string, string> = {}) => ({
  get: (name: string) => values[name.toLowerCase()] ?? null,
});
/** A request the edge stamped, with the other headers it carried. */
const stamped = (values: Record<string, string> = {}) =>
  headers({ "x-origin-proof": PROOF, ...values });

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
    const forwarded = stamped({ "x-forwarded-for": "203.0.113.7" });
    expect(clientAddressHeader(forwarded, 1, "", PROOF)).toBeNull();
    expect(clientAddressHeader(stamped(), 1, SECRET, PROOF)).toBeNull();
    expect(clientAddressHeader(forwarded, 0, SECRET, PROOF)).toBeNull();
    expect(clientAddressHeader(forwarded, 1, SECRET, PROOF)).toMatch(
      /^203\.0\.113\.7;\d+;[0-9a-f]{64}$/,
    );
  });
});

describe("who a request is counted as", () => {
  const forged = {
    "cf-connecting-ip": "198.51.100.200",
    "x-forwarded-for":
      "198.51.100.200, 198.51.100.201, 198.51.100.202, 198.51.100.203",
    "x-fah-client-ip": "203.0.113.50",
  };

  it("proves the edge only with the exact secret", () => {
    expect(originProven(stamped(), PROOF)).toBe(true);
    expect(originProven(headers({ "x-origin-proof": "x" }), PROOF)).toBe(false);
    expect(
      originProven(headers({ "x-origin-proof": PROOF + "x" }), PROOF),
    ).toBe(false);
    expect(originProven(headers(), PROOF)).toBe(false);
    expect(originProven(headers({ "x-origin-proof": "" }), "")).toBe(false);
    expect(originProven(stamped(), "")).toBe(false);
  });

  it("takes Cloudflare's visitor address on a stamped request", () => {
    expect(
      visitorAddress(
        stamped({ ...forged, "cf-connecting-ip": "203.0.113.7" }),
        4,
        PROOF,
      ),
    ).toBe("203.0.113.7");
  });

  it("falls back to the hop from the right on a stamped request without Cloudflare's header", () => {
    const request = stamped({
      "x-forwarded-for": "203.0.113.7, 172.71.1.1, 35.219.1.1, 192.178.13.1",
      "x-fah-client-ip": "172.71.1.1",
    });
    expect(visitorAddress(request, 4, PROOF)).toBe("203.0.113.7");
  });

  it("ignores every forwarded address on a request without the proof", () => {
    for (const request of [
      headers(forged),
      headers({ ...forged, "x-origin-proof": "wrong" }),
      headers({ ...forged, "x-origin-proof": PROOF }),
    ]) {
      const secret = request.get("x-origin-proof") === PROOF ? "" : PROOF;
      expect(visitorAddress(request, 4, secret)).toBe("203.0.113.50");
    }
  });

  it("changes nothing when the caller adds forwarded entries without the proof", () => {
    const plain = headers({ "x-fah-client-ip": "203.0.113.50" });
    expect(visitorAddress(plain, 4, PROOF)).toBe("203.0.113.50");
    expect(visitorAddress(headers(forged), 4, PROOF)).toBe(
      visitorAddress(plain, 4, PROOF),
    );
  });

  it("counts an unproven request by the platform's address whatever a caller forges around it", () => {
    // App Hosting sets x-fah-client-ip over a caller's copy (read from the staging logs, 7 Dec 2026), so the only
    // header believed without the proof is the one the platform owns.
    const platform = { "x-fah-client-ip": "203.0.113.50" };
    const counted = visitorAddress(headers(platform), 4, PROOF);
    expect(counted).toBe("203.0.113.50");
    for (const forgedFirst of [
      "198.51.100.1",
      "198.51.100.1, 198.51.100.2",
      "203.0.113.50, 198.51.100.2, 198.51.100.3, 198.51.100.4",
    ])
      expect(
        visitorAddress(
          headers({ ...platform, "x-forwarded-for": forgedFirst }),
          4,
          PROOF,
        ),
      ).toBe(counted);
    expect(
      visitorAddress(
        headers({
          ...platform,
          "x-forwarded-for": "198.51.100.1, 198.51.100.2",
          "cf-connecting-ip": "198.51.100.9",
          "x-origin-proof": "guess",
        }),
        2,
        PROOF,
      ),
    ).toBe(counted);
  });

  it("has no address when the platform gave none and the request is unproven", () => {
    expect(
      visitorAddress(
        headers({ "x-forwarded-for": forged["x-forwarded-for"] }),
        4,
        PROOF,
      ),
    ).toBeNull();
    expect(
      visitorAddress(headers({ "x-fah-client-ip": "not-an-ip" }), 4, PROOF),
    ).toBeNull();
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

  it("accepts the visitor a Cloudflare edge in front of the platform appended", () => {
    expect(
      suspectCallerAddress("203.0.113.7", "172.71.102.64", "172.71.102.64"),
    ).toBeNull();
    expect(
      suspectCallerAddress("203.0.113.7", "172.71.102.64", "198.51.100.9"),
    ).toMatch(/platform says the caller is 172\.71\.102\.64/);
  });

  it("is quiet for the App Hosting chain behind Cloudflare at four hops", () => {
    // visitor, Cloudflare edge, App Hosting load balancer, Cloud Run's own peer
    const chain = "203.0.113.7, 172.71.102.64, 35.219.200.202, 192.178.13.72";
    const error = vi.spyOn(console, "error").mockImplementation(() => {});
    try {
      const request = stamped({
        "x-forwarded-for": chain,
        "x-fah-client-ip": "172.71.102.64",
      });
      expect(clientAddressHeader(request, 4, SECRET, PROOF)).toMatch(
        /^203\.0\.113\.7;\d+;[0-9a-f]{64}$/,
      );
      expect(error).not.toHaveBeenCalled();
    } finally {
      error.mockRestore();
    }
    // the same chain read two from the right is the load balancer
    expect(callerAddress(chain, 2)).toBe("35.219.200.202");
    expect(
      suspectCallerAddress("35.219.200.202", "172.71.102.64", "192.178.13.72"),
    ).toMatch(/platform says the caller is 172\.71\.102\.64/);
  });

  it("logs once a minute and still signs the address it read", () => {
    const error = vi.spyOn(console, "error").mockImplementation(() => {});
    try {
      const sent = clientAddressHeader(
        stamped({
          "x-forwarded-for": "198.51.100.9, 35.191.4.4",
          "x-fah-client-ip": "198.51.100.9",
        }),
        1,
        SECRET,
        PROOF,
      );
      expect(sent).toMatch(/^35\.191\.4\.4;\d+;[0-9a-f]{64}$/);
      expect(error).toHaveBeenCalledTimes(1);
      expect(String(error.mock.calls[0][0])).toContain("TRUSTED_PROXY_HOPS=1");
      clientAddressHeader(
        stamped({ "x-forwarded-for": "198.51.100.9, 35.191.4.4" }),
        1,
        SECRET,
        PROOF,
      );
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
      clientAddressHeader(
        stamped({
          "x-forwarded-for": "203.0.113.7, 35.191.4.4",
          "x-fah-client-ip": "203.0.113.7",
        }),
        2,
        SECRET,
        PROOF,
      );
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
