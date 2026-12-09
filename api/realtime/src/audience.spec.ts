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

  it("asks common whether an account may join a live room and caches the answer", async () => {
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
    expect(await a.canJoin("l", "a")).toBe(true);
    expect(await a.canJoin("l", "a")).toBe(true);
    expect(n).toBe(1);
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
      await mk(async () => reply({ allowed: false })).canJoin("l", "a"),
    ).toBe(false);
    expect(await mk(async () => reply({}, 500)).canJoin("l", "a")).toBe(false);
    expect(
      await mk(async () => reply({ allowed: "yes" })).canJoin("l", "a"),
    ).toBe(false);
    expect(
      await mk(async () => {
        throw new Error("down");
      }).canJoin("l", "a"),
    ).toBe(false);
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
