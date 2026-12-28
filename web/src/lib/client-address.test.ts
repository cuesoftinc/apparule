// @vitest-environment node

import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import {
  CLOUDFLARE_RANGES,
  GOOGLE_FRONT_END_RANGES,
  INTERNAL_RANGES,
  SHARED_HOP_MESSAGE,
  UNATTRIBUTED_MESSAGE,
  checkSigningWithCommon,
  clientAddressHeader,
  edgeAppendedAddress,
  isCloudflareAddress,
  originProven,
  platformHopKind,
  sharedHopKind,
  signClientAddress,
  visitorAddress,
  warnSharedHop,
  warnUnattributed,
} from "./client-address";

const SECRET = "0123456789abcdef0123456789abcdef";
const PROOF = "edge-secret-0123456789";
/** A Cloudflare edge address as App Hosting saw it (seen in the staging logs, 7 Dec 2026). */
const EDGE = "172.71.102.64";
/** Visitor, Cloudflare edge, App Hosting load balancer, Cloud Run's own peer. */
const CHAIN = `203.0.113.7, ${EDGE}, 35.219.200.202, 192.178.13.72`;

const headers = (values: Record<string, string> = {}) => ({
  get: (name: string) => values[name.toLowerCase()] ?? null,
});
/** A request the edge stamped, with the other headers it carried. */
const stamped = (values: Record<string, string> = {}) =>
  headers({ "x-origin-proof": PROOF, ...values });

// warnUnattributed keeps one clock per reason, so every test starts a minute after the last.
let clock = Date.now();
beforeEach(() => {
  clock += 3_600_000;
  vi.spyOn(Date, "now").mockImplementation(() => clock);
});
afterEach(() => vi.restoreAllMocks());

const warnings = () => {
  const warn = vi.spyOn(console, "warn").mockImplementation(() => {});
  return () => warn.mock.calls.map((call) => String(call[0]));
};

describe("client address for api/common", () => {
  it("signs the way api/common checks (shared test vector)", () => {
    expect(
      signClientAddress(SECRET, "203.0.113.50", new Date(1_700_000_000_000)),
    ).toBe(
      "203.0.113.50;1700000000;330417f696de4b6d140c5e79b4a77c7b26aeb4a1a65a0d6679125c764e0c0b09",
    );
  });

  it("sends nothing without a secret or a readable address", () => {
    const visitor = stamped({ "cf-connecting-ip": "203.0.113.7" });
    expect(clientAddressHeader(visitor, 4, "", PROOF)).toBeNull();
    expect(clientAddressHeader(headers(), 4, SECRET, PROOF)).toBeNull();
    expect(clientAddressHeader(visitor, 4, SECRET, PROOF)).toMatch(
      /^203\.0\.113\.7;\d+;[0-9a-f]{64}$/,
    );
  });
});

describe("Cloudflare's edge ranges", () => {
  it("are every published range, each one readable", () => {
    expect(CLOUDFLARE_RANGES).toHaveLength(22);
    for (const range of CLOUDFLARE_RANGES) {
      const [base] = range.split("/");
      expect(isCloudflareAddress(base), range).toBe(true);
    }
  });

  it("hold the edges App Hosting saw, and no visitor or Google address", () => {
    for (const ip of [
      EDGE,
      "104.23.1.1",
      "162.159.1.1",
      "141.101.90.1",
      "104.22.1.1",
      "172.70.1.1",
      "188.114.96.0",
      "2606:4700:10::1",
      "::ffff:172.71.1.1",
    ])
      expect(isCloudflareAddress(ip), ip).toBe(true);
    for (const ip of [
      "203.0.113.7",
      "102.88.1.1",
      "35.219.200.202",
      "192.178.13.72",
      "172.63.255.255",
      "141.101.63.255",
      "172.72.0.0",
      "2001:db8::1",
      "not-an-ip",
    ])
      expect(isCloudflareAddress(ip), ip).toBe(false);
  });
});

describe("addresses that name a shared hop", () => {
  it("are internal and Google front-end addresses, and no person's", () => {
    for (const range of INTERNAL_RANGES)
      expect(sharedHopKind(range.split("/")[0]), range).toBe(
        "an internal address",
      );
    for (const range of GOOGLE_FRONT_END_RANGES)
      expect(sharedHopKind(range.split("/")[0]), range).toBe(
        "a Google front end",
      );
    for (const ip of [
      "10.8.0.1",
      "172.31.255.255",
      "192.168.1.1",
      "127.0.0.1",
      "100.127.0.1",
      "::1",
      "fd12::1",
      "fe80::1",
      "::ffff:10.0.0.1",
    ])
      expect(sharedHopKind(ip), ip).toBe("an internal address");
    for (const ip of ["130.211.3.255", "35.191.200.1", "::ffff:35.191.0.1"])
      expect(sharedHopKind(ip), ip).toBe("a Google front end");
    for (const ip of [
      "203.0.113.7",
      "102.88.1.1",
      EDGE,
      "35.219.200.202",
      "192.178.13.72",
      "130.211.4.0",
      "35.192.0.1",
      "172.32.0.1",
      "2001:db8::1",
      "2600:1900:0:350c::1d00",
      "not-an-ip",
    ])
      expect(sharedHopKind(ip), ip).toBeNull();
  });

  it("are logged at warn on every path, once a minute with a count, and still sent", () => {
    const seen = warnings();
    const fromGoogle = headers({ "x-fah-client-ip": "35.191.10.20" });
    expect(visitorAddress(fromGoogle, 4, PROOF)).toBe("35.191.10.20");
    expect(visitorAddress(fromGoogle, 4, PROOF)).toBe("35.191.10.20");
    expect(clientAddressHeader(fromGoogle, 4, SECRET, PROOF)).toMatch(
      /^35\.191\.10\.20;\d+;[0-9a-f]{64}$/,
    );
    expect(
      visitorAddress(stamped({ "cf-connecting-ip": "10.1.2.3" }), 4, PROOF),
    ).toBe("10.1.2.3");
    expect(
      visitorAddress(
        stamped({
          "x-forwarded-for": `130.211.0.9, ${EDGE}, 35.219.200.202, 192.178.13.72`,
          "x-fah-client-ip": EDGE,
        }),
        4,
        PROOF,
      ),
    ).toBe("130.211.0.9");
    expect(seen()).toEqual([
      `${SHARED_HOP_MESSAGE} (35.191.10.20 is a Google front end, read from x-fah-client-ip on an unstamped request); 1 such request since the last line`,
      `${SHARED_HOP_MESSAGE} (10.1.2.3 is an internal address, read from CF-Connecting-IP on a stamped request); 1 such request since the last line`,
      `${SHARED_HOP_MESSAGE} (130.211.0.9 is a Google front end, read from X-Forwarded-For at TRUSTED_PROXY_HOPS=4 on a stamped request); 1 such request since the last line`,
    ]);
    clock += 60_000;
    expect(visitorAddress(fromGoogle, 4, PROOF)).toBe("35.191.10.20");
    expect(seen()[3]).toBe(
      `${SHARED_HOP_MESSAGE} (35.191.10.20 is a Google front end, read from x-fah-client-ip on an unstamped request); 3 such requests since the last line`,
    );
  });

  it("include the platform's own entries, which no caller can write", () => {
    const tail = "35.219.200.202, 192.178.13.72";
    expect(platformHopKind("35.219.200.202", `102.88.1.1, ${tail}`)).toBe(
      "the platform's own hop, X-Forwarded-For entry 2 from the right",
    );
    expect(platformHopKind("192.178.13.72", `102.88.1.1, ${tail}`)).toBe(
      "the platform's own hop, X-Forwarded-For entry 1 from the right",
    );
    expect(
      platformHopKind("35.219.200.202", `35.219.200.202, 102.88.1.1, ${tail}`),
    ).toBe("the platform's own hop, X-Forwarded-For entry 2 from the right");
    expect(platformHopKind("102.88.1.1", `102.88.1.1, ${tail}`)).toBeNull();
    expect(platformHopKind(EDGE, CHAIN)).toBeNull();
    expect(platformHopKind("203.0.113.7", CHAIN)).toBeNull();
    expect(platformHopKind("198.51.100.1", CHAIN)).toBeNull();
    expect(platformHopKind("35.219.200.202", null)).toBeNull();

    const seen = warnings();
    expect(
      visitorAddress(
        headers({
          "x-fah-client-ip": "35.219.200.202",
          "x-forwarded-for": `102.88.1.1, ${tail}`,
        }),
        4,
        PROOF,
      ),
    ).toBe("35.219.200.202");
    expect(seen()).toEqual([
      `${SHARED_HOP_MESSAGE} (35.219.200.202 is the platform's own hop, X-Forwarded-For entry 2 from the right, read from x-fah-client-ip on an unstamped request); 1 such request since the last line`,
    ]);
  });

  it("count apart from unattributed requests", () => {
    const seen = warnings();
    expect(warnSharedHop("10.0.0.1", "k", "s", 5_000_000)).toBe(true);
    expect(warnUnattributed("k", 5_000_001)).toBe(true);
    expect(warnSharedHop("10.0.0.1", "k", "s", 5_000_002)).toBe(false);
    expect(seen()).toHaveLength(2);
  });
});

describe("the entry the edge appended", () => {
  it("is the hop count's entry when the platform's own entry follows it", () => {
    expect(edgeAppendedAddress(CHAIN, 4, EDGE)).toBe("203.0.113.7");
    expect(edgeAppendedAddress(`198.51.100.1, ${CHAIN}`, 4, EDGE)).toBe(
      "203.0.113.7",
    );
  });

  it("is nothing for a wrong hop count or a missing piece", () => {
    for (const hops of [0, 1, 2, 3, 5, 6])
      expect(edgeAppendedAddress(CHAIN, hops, EDGE), String(hops)).toBeNull();
    expect(edgeAppendedAddress(CHAIN, 4, null)).toBeNull();
    expect(edgeAppendedAddress(null, 4, EDGE)).toBeNull();
    expect(edgeAppendedAddress(`not-an-ip, ${EDGE}, a, b`, 4, EDGE)).toBeNull();
  });
});

describe("who a request is counted as", () => {
  it("stamped: Cloudflare's visitor address, whatever else the request carries", () => {
    const seen = warnings();
    for (const hops of [4, 1, 9])
      expect(
        visitorAddress(
          stamped({
            "cf-connecting-ip": "203.0.113.7",
            "x-forwarded-for": `198.51.100.200, ${CHAIN}`,
            "x-fah-client-ip": EDGE,
          }),
          hops,
          PROOF,
        ),
      ).toBe("203.0.113.7");
    expect(seen()).toEqual([]);
  });

  it("stamped without CF-Connecting-IP: the entry the edge appended", () => {
    const seen = warnings();
    expect(
      visitorAddress(
        stamped({ "x-forwarded-for": CHAIN, "x-fah-client-ip": EDGE }),
        4,
        PROOF,
      ),
    ).toBe("203.0.113.7");
    expect(seen()).toEqual([]);
  });

  it("unstamped, straight to the hosted.app address: the peer the platform saw, quietly", () => {
    const seen = warnings();
    expect(
      visitorAddress(headers({ "x-fah-client-ip": "102.88.1.1" }), 4, PROOF),
    ).toBe("102.88.1.1");
    expect(
      visitorAddress(
        headers({ "x-fah-client-ip": "102.88.1.1", "x-origin-proof": "guess" }),
        4,
        PROOF,
      ),
    ).toBe("102.88.1.1");
    expect(seen()).toEqual([]);
  });

  it("unstamped from a Cloudflare edge: vouched for by no one, and logged at warn", () => {
    const seen = warnings();
    const fromEdge = { "x-fah-client-ip": EDGE, "x-forwarded-for": CHAIN };
    expect(visitorAddress(headers(fromEdge), 4, PROOF)).toBeNull();
    expect(
      visitorAddress(
        headers({ ...fromEdge, "x-origin-proof": "stale-secret" }),
        4,
        PROOF,
      ),
    ).toBeNull();
    expect(visitorAddress(stamped(fromEdge), 4, "")).toBeNull();
    expect(
      visitorAddress(
        headers({ "x-fah-client-ip": "2606:4700:10::1" }),
        4,
        PROOF,
      ),
    ).toBeNull();
    expect(clientAddressHeader(headers(fromEdge), 4, SECRET, PROOF)).toBeNull();
    const lines = seen();
    expect(lines).toHaveLength(3);
    for (const line of lines)
      expect(line.startsWith(UNATTRIBUTED_MESSAGE)).toBe(true);
    expect(lines[0]).toContain(
      "(no X-Origin-Proof on a request from a Cloudflare address); 1 such request since the last line",
    );
    expect(lines[1]).toContain(
      "(its X-Origin-Proof does not match ORIGIN_PROOF_SECRET); 1 such request since the last line",
    );
    expect(lines[2]).toContain(
      "(ORIGIN_PROOF_SECRET is unset); 1 such request",
    );
  });

  it("counts every unattributed request on the next line for its reason", () => {
    const seen = warnings();
    expect(warnUnattributed("r", 1_000_000)).toBe(true);
    expect(warnUnattributed("r", 1_000_001)).toBe(false);
    expect(warnUnattributed("r", 1_030_000)).toBe(false);
    expect(warnUnattributed("other", 1_030_000)).toBe(true);
    expect(warnUnattributed("r", 1_060_000)).toBe(true);
    expect(seen()).toEqual([
      `${UNATTRIBUTED_MESSAGE} (r); 1 such request since the last line`,
      `${UNATTRIBUTED_MESSAGE} (other); 1 such request since the last line`,
      `${UNATTRIBUTED_MESSAGE} (r); 3 such requests since the last line`,
    ]);
  });

  describe("forged: a caller's own X-Forwarded-For never names it, on any path", () => {
    const forged = [
      "198.51.100.1",
      "198.51.100.1, 198.51.100.2, 198.51.100.3, 198.51.100.4",
      `198.51.100.1, ${EDGE}`,
      `198.51.100.1, ${EDGE}, 198.51.100.2, ${EDGE}`,
    ];
    const named = (sent: string | null) =>
      sent !== null && sent.startsWith("198.51.100.");

    it("straight to the hosted.app address", () => {
      for (const prefix of forged)
        for (const extra of [
          {},
          { "cf-connecting-ip": "198.51.100.9", "x-origin-proof": "guess" },
        ] as Record<string, string>[])
          expect(
            visitorAddress(
              headers({
                "x-fah-client-ip": "102.88.1.1",
                "x-forwarded-for": `${prefix}, 102.88.1.1, 35.219.200.202, 192.178.13.72`,
                ...extra,
              }),
              4,
              PROOF,
            ),
            prefix,
          ).toBe("102.88.1.1");
    });

    it("through Cloudflare, stamped, at every hop count", () => {
      vi.spyOn(console, "warn").mockImplementation(() => {});
      for (const prefix of forged)
        for (const hops of [1, 2, 3, 4, 5, 6, 7, 8]) {
          const chain = `${prefix}, ${CHAIN}`;
          const withVisitor = visitorAddress(
            stamped({
              "cf-connecting-ip": "203.0.113.7",
              "x-forwarded-for": chain,
              "x-fah-client-ip": EDGE,
            }),
            hops,
            PROOF,
          );
          expect(withVisitor).toBe("203.0.113.7");
          const without = visitorAddress(
            stamped({ "x-forwarded-for": chain, "x-fah-client-ip": EDGE }),
            hops,
            PROOF,
          );
          expect(named(without), `${prefix} at ${hops}`).toBe(false);
          expect(without).toBe(hops === 4 ? "203.0.113.7" : null);
        }
    });

    it("from a Cloudflare edge without the stamp", () => {
      vi.spyOn(console, "warn").mockImplementation(() => {});
      for (const prefix of forged)
        expect(
          visitorAddress(
            headers({
              "x-fah-client-ip": EDGE,
              "x-forwarded-for": `${prefix}, ${CHAIN}`,
              "cf-connecting-ip": "198.51.100.9",
            }),
            4,
            PROOF,
          ),
        ).toBeNull();
    });
  });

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

  it("proves the edge with the current or the previous secret, and no other", () => {
    const before = "edge-secret-before";
    const carrying = (proof: string) => headers({ "x-origin-proof": proof });
    expect(originProven(carrying(PROOF), PROOF, before)).toBe(true);
    expect(originProven(carrying(before), PROOF, before)).toBe(true);
    for (const proof of ["wrong", before + "x", PROOF + before, ""])
      expect(originProven(carrying(proof), PROOF, before), proof).toBe(false);
    expect(originProven(headers(), PROOF, before)).toBe(false);
    for (const proof of [before, ""])
      expect(originProven(carrying(proof), PROOF, ""), proof).toBe(false);
    expect(originProven(carrying(before), "", before)).toBe(false);
  });

  it("has no address when the platform gave none and the request is unproven", () => {
    expect(
      visitorAddress(headers({ "x-forwarded-for": CHAIN }), 4, PROOF),
    ).toBeNull();
    expect(
      visitorAddress(headers({ "x-fah-client-ip": "not-an-ip" }), 4, PROOF),
    ).toBeNull();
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
