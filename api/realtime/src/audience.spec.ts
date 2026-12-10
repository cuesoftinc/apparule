import { CommonAudience } from "./audience";
import { silentLogger } from "./log";

const reply = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status });

describe("CommonAudience", () => {
  it("asks common once, with a bearer, and caches the answer", async () => {
    const calls: { url: string; init: RequestInit }[] = [];
    const fetcher = (async (url: string, init: RequestInit) => {
      calls.push({ url, init });
      return reply({ accounts: ["b"] });
    }) as unknown as typeof fetch;
    const a = new CommonAudience(
      "https://common",
      async () => "tok",
      silentLogger,
      fetcher,
    );
    expect(await a.others("c", "a")).toEqual(["b"]);
    expect(await a.others("c", "a")).toEqual(["b"]);
    expect(calls).toHaveLength(1);
    expect(calls[0].url).toBe("https://common/internal/realtime/audience");
    expect(
      (calls[0].init.headers as Record<string, string>).Authorization,
    ).toBe("Bearer tok");
    expect(JSON.parse(calls[0].init.body as string)).toEqual({
      conversation_id: "c",
      account_id: "a",
    });
  });

  it("answers nobody when common refuses or is down", async () => {
    const refused = new CommonAudience(
      "https://c",
      async () => "t",
      silentLogger,
      (async () => reply({}, 403)) as unknown as typeof fetch,
    );
    expect(await refused.others("c", "a")).toEqual([]);
    const down = new CommonAudience(
      "https://c",
      async () => "t",
      silentLogger,
      (async () => {
        throw new Error("boom");
      }) as unknown as typeof fetch,
    );
    expect(await down.others("c", "a")).toEqual([]);
  });

  it("asks common what an account may do in a live room and caches the answer", async () => {
    let n = 0;
    const fetcher = (async (url: string, init: RequestInit) => {
      n++;
      expect(url).toBe("https://common/internal/realtime/live-access");
      expect(JSON.parse(init.body as string)).toEqual({
        live_id: "l",
        account_id: "a",
      });
      return reply({ allowed: true });
    }) as unknown as typeof fetch;
    const a = new CommonAudience(
      "https://common",
      async () => "tok",
      silentLogger,
      fetcher,
    );
    expect(await a.access("l", "a")).toMatchObject({ allowed: true });
    expect(await a.access("l", "a")).toMatchObject({ allowed: true });
    expect(n).toBe(1);
  });

  it("trusts a yes for a few seconds only, and forgets an account on invalidate", async () => {
    let now = 0;
    let n = 0;
    const fetcher = (async () => {
      n++;
      return reply({ allowed: true, hearts: true });
    }) as unknown as typeof fetch;
    const a = new CommonAudience(
      "https://c",
      async () => "t",
      silentLogger,
      fetcher,
      () => now,
    );
    expect(await a.access("l", "a")).toEqual({ allowed: true, hearts: true });
    now = 6_000;
    await a.access("l", "a");
    expect(n).toBe(2);
    a.invalidate("a");
    await a.access("l", "a");
    expect(n).toBe(3);
    await a.access("l", "other");
    a.invalidate("a");
    await a.access("l", "other");
    expect(n).toBe(4);
  });

  it("never caches an answer asked for before the latest invalidate", async () => {
    let n = 0;
    const holder: { a?: CommonAudience } = {};
    const fetcher = (async () => {
      n++;
      if (n === 1) holder.a?.invalidate("a");
      return reply({ allowed: true, hearts: true });
    }) as unknown as typeof fetch;
    const a = new CommonAudience(
      "https://c",
      async () => "t",
      silentLogger,
      fetcher,
    );
    holder.a = a;
    expect(a.epoch("a")).toBe(0);
    await a.access("l", "a");
    expect(a.epoch("a")).toBe(1);
    await a.access("l", "a");
    expect(n).toBe(2);
    await a.access("l", "a");
    expect(n).toBe(2);
  });

  it("takes hearts away when common says the room is open but hearts are not", async () => {
    const a = new CommonAudience(
      "https://c",
      async () => "t",
      silentLogger,
      (async () =>
        reply({
          allowed: true,
          hearts: false,
          reason: "muted",
        })) as unknown as typeof fetch,
    );
    expect(await a.access("l", "a")).toEqual({
      allowed: true,
      hearts: false,
      reason: "muted",
    });
  });

  it("refuses a room when common says no, errors or cannot be reached", async () => {
    const mk = (f: unknown) =>
      new CommonAudience(
        "https://c",
        async () => "t",
        silentLogger,
        f as typeof fetch,
      );
    expect(
      await mk(async () => reply({ allowed: false })).access("l", "a"),
    ).toMatchObject({ allowed: false });
    expect(await mk(async () => reply({}, 500)).access("l", "a")).toMatchObject(
      { allowed: false },
    );
    expect(
      await mk(async () => reply({ allowed: "yes" })).access("l", "a"),
    ).toMatchObject({ allowed: false });
    expect(
      await mk(async () => {
        throw new Error("down");
      }).access("l", "a"),
    ).toMatchObject({ allowed: false });
  });

  it("asks again after the cache window", async () => {
    let now = 0;
    let n = 0;
    const fetcher = (async () => {
      n++;
      return reply({ accounts: ["b"] });
    }) as unknown as typeof fetch;
    const a = new CommonAudience(
      "https://c",
      async () => "t",
      silentLogger,
      fetcher,
      () => now,
    );
    await a.others("c", "a");
    now = 31_000;
    await a.others("c", "a");
    expect(n).toBe(2);
  });
});
