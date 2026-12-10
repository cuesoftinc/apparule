import { createServer, type Server } from "node:net";
import type { Logger } from "./log";
import {
  backoffMs,
  isNetworkError,
  NETWORK_BUDGET_MS,
  PROBE_TIMEOUT_MS,
  tcpProbe,
  waitForNetwork,
} from "./startup";

interface Line {
  level: "info" | "warn" | "error";
  message: string;
  fields?: Record<string, unknown>;
}

const recorder = () => {
  const lines: Line[] = [];
  const log: Logger = {
    info: (message, fields) =>
      void lines.push({ level: "info", message, fields }),
    warn: (message, fields) =>
      void lines.push({ level: "warn", message, fields }),
    error: (message, fields) =>
      void lines.push({ level: "error", message, fields }),
  };
  return { lines, log };
};

/** A clock that only the sleeps move. */
const clock = () => {
  let t = 1_000_000;
  const sleeps: number[] = [];
  return {
    sleeps,
    now: () => t,
    sleep: async (ms: number) => {
      sleeps.push(ms);
      t += ms;
    },
  };
};

const target = { host: "redis.test", port: 6379 };

describe("backoffMs", () => {
  it("waits 0.5, 1, 2, then 4 s after each failed attempt", () => {
    expect([1, 2, 3, 4, 5, 9].map(backoffMs)).toEqual([
      500, 1000, 2000, 4000, 4000, 4000,
    ]);
  });
});

describe("waitForNetwork", () => {
  it("retries a dropped probe with backoff and logs no error while the network is coming up", async () => {
    const { lines, log } = recorder();
    const c = clock();
    let calls = 0;
    const probe = async () => {
      calls += 1;
      if (calls < 4) throw new Error("connect ETIMEDOUT");
    };
    const reached = await waitForNetwork(target, { log, probe, ...c });
    expect(reached).toBe(true);
    expect(calls).toBe(4);
    expect(c.sleeps).toEqual([500, 1000, 2000]);
    expect(lines.map((l) => [l.level, l.message])).toEqual([
      ["info", "redis network ready"],
    ]);
    expect(lines[0].fields).toEqual({ probes: 4, waited_s: 3.5 });
  });

  it("probes once and does not wait when the network is already up", async () => {
    const { lines, log } = recorder();
    const c = clock();
    const probe = jest.fn(async () => undefined);
    expect(await waitForNetwork(target, { log, probe, ...c })).toBe(true);
    expect(probe).toHaveBeenCalledTimes(1);
    expect(c.sleeps).toEqual([]);
    expect(lines).toHaveLength(1);
  });

  it("gives up at the budget with one warning and a bounded number of probes", async () => {
    const { lines, log } = recorder();
    const c = clock();
    const started = c.now();
    const probe = jest.fn(async () => {
      throw new Error("connect ETIMEDOUT");
    });
    expect(await waitForNetwork(target, { log, probe, ...c })).toBe(false);
    expect(c.now() - started).toBeLessThan(NETWORK_BUDGET_MS);
    expect(c.sleeps.slice(0, 5)).toEqual([500, 1000, 2000, 4000, 4000]);
    expect(Math.max(...c.sleeps)).toBe(4000);
    // 4 backoffs, then one probe per 4 s: far under the 64 NAT ports of an instance.
    expect(probe.mock.calls.length).toBeGreaterThan(30);
    expect(probe.mock.calls.length).toBeLessThan(42);
    expect(lines.map((l) => [l.level, l.message])).toEqual([
      ["warn", "redis network still unreachable"],
    ]);
    expect(lines[0].fields?.probes).toBe(probe.mock.calls.length);
  });

  it("cuts a probe to 1 s, and to the time the budget has left", async () => {
    const { log } = recorder();
    const c = clock();
    const timeouts: number[] = [];
    const probe = async (_h: string, _p: number, timeoutMs: number) => {
      timeouts.push(timeoutMs);
      throw new Error("connect ETIMEDOUT");
    };
    await waitForNetwork(target, { log, probe, budgetMs: 5_000, ...c });
    expect(timeouts[0]).toBe(PROBE_TIMEOUT_MS);
    expect(timeouts.every((t) => t >= 1 && t <= PROBE_TIMEOUT_MS)).toBe(true);
  });

  it("stops without a warning when the service is stopping", async () => {
    const { lines, log } = recorder();
    const abort = new AbortController();
    const probe = async () => {
      abort.abort();
      throw new Error("connect ETIMEDOUT");
    };
    const reached = await waitForNetwork(target, {
      log,
      probe,
      signal: abort.signal,
      sleep: async () => undefined,
    });
    expect(reached).toBe(false);
    expect(lines).toEqual([]);
  });
});

describe("tcpProbe", () => {
  let server: Server | undefined;
  afterEach(async () => {
    await new Promise<void>((r) => (server ? server.close(() => r()) : r()));
    server = undefined;
  });

  it("answers when something listens and rejects when nothing does", async () => {
    server = createServer((s) => s.destroy());
    await new Promise<void>((r) => server?.listen(0, "127.0.0.1", r));
    const { port } = server.address() as { port: number };
    await expect(tcpProbe("127.0.0.1", port, 1000)).resolves.toBeUndefined();
    await new Promise<void>((r) => server?.close(() => r()));
    server = undefined;
    await expect(tcpProbe("127.0.0.1", port, 1000)).rejects.toMatchObject({
      code: "ECONNREFUSED",
    });
  });
});

describe("isNetworkError", () => {
  it("is true for a lost connect and false for Redis refusing the client", () => {
    const lost = Object.assign(new Error("connect ETIMEDOUT"), {
      code: "ETIMEDOUT",
    });
    expect(isNetworkError(lost)).toBe(true);
    expect(isNetworkError(new Error("Connection is closed."))).toBe(true);
    expect(
      isNetworkError(new Error("WRONGPASS invalid username-password")),
    ).toBe(false);
  });
});
