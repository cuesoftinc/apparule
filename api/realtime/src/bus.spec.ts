import { createServer, type Server, type Socket } from "node:net";
import type Redis from "ioredis";
import { RedisBus } from "./bus";
import type { Config } from "./config";
import type { Logger } from "./log";
import { NETWORK_BUDGET_MS } from "./startup";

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

const redisCfg = (port: number): Config["redis"] => ({
  host: "127.0.0.1",
  port,
  username: "",
  password: "",
  tls: false,
  db: 0,
  keyPrefix: "apparule",
});

/** Answers every command with +OK, which is enough for ioredis to go ready. */
const fakeRedis = () => {
  const sockets = new Set<Socket>();
  let connections = 0;
  const server: Server = createServer((socket) => {
    connections += 1;
    sockets.add(socket);
    socket.on("close", () => sockets.delete(socket));
    socket.on("error", () => undefined);
    socket.on("data", (chunk) => {
      const commands =
        chunk.toString().match(/(^|\r\n)\*\d+\r\n/g)?.length ?? 0;
      socket.write("+OK\r\n".repeat(commands));
    });
  });
  return {
    connections: () => connections,
    listen: (port = 0) =>
      new Promise<number>((resolve) =>
        server.listen(port, "127.0.0.1", () =>
          resolve((server.address() as { port: number }).port),
        ),
      ),
    close: () =>
      new Promise<void>((resolve) => {
        for (const s of sockets) s.destroy();
        server.close(() => resolve());
      }),
  };
};

const until = async (what: string, ok: () => boolean, ms = 8_000) => {
  const end = Date.now() + ms;
  while (!ok()) {
    if (Date.now() > end) throw new Error(`timed out waiting for ${what}`);
    await new Promise((r) => setTimeout(r, 20));
  }
};

const clientsOf = (bus: RedisBus) =>
  bus as unknown as { pub: Redis; sub: Redis };

describe("RedisBus client options", () => {
  it("waits 10 s per connect and backs off 0.5, 1, 2, 4 s between retries", async () => {
    const bus = new RedisBus(redisCfg(1), recorder().log);
    for (const client of [clientsOf(bus).pub, clientsOf(bus).sub]) {
      expect(client.options.lazyConnect).toBe(true);
      expect(client.options.connectTimeout).toBe(10_000);
      const retry = client.options.retryStrategy as (n: number) => number;
      expect([1, 2, 3, 4, 5, 20].map(retry)).toEqual([
        500, 1000, 2000, 4000, 4000, 4000,
      ]);
    }
    await bus.close();
  });

  it("never sends INFO, which the Redis account may not run", async () => {
    const seen: string[] = [];
    const sockets = new Set<Socket>();
    const server = createServer((socket) => {
      sockets.add(socket);
      socket.on("error", () => undefined);
      socket.on("data", (chunk) => {
        seen.push(chunk.toString());
        const commands =
          chunk.toString().match(/(^|\r\n)\*\d+\r\n/g)?.length ?? 0;
        socket.write("+OK\r\n".repeat(commands));
      });
    });
    const port = await new Promise<number>((resolve) =>
      server.listen(0, "127.0.0.1", () =>
        resolve((server.address() as { port: number }).port),
      ),
    );
    const bus = new RedisBus(redisCfg(port), recorder().log, {
      probe: () => Promise.resolve(),
    });
    await bus.start();
    await until("both clients ready", () => bus.ready());
    expect(clientsOf(bus).pub.options.enableReadyCheck).toBe(false);
    expect(seen.join("")).not.toMatch(/\r\ninfo\r\n/i);
    await bus.close();
    for (const s of sockets) s.destroy();
    await new Promise<void>((resolve) => server.close(() => resolve()));
  });

  it("does not connect until start() has seen the network answer", async () => {
    const redis = fakeRedis();
    const port = await redis.listen();
    let answer: () => void = () => undefined;
    const answered = new Promise<void>((r) => (answer = r));
    const bus = new RedisBus(redisCfg(port), recorder().log, {
      probe: () => answered,
    });
    const started = bus.start();
    await new Promise((r) => setTimeout(r, 300));
    expect(redis.connections()).toBe(0);
    expect(bus.ready()).toBe(false);
    answer();
    await started;
    await until("both clients ready", () => bus.ready());
    expect(redis.connections()).toBe(2);
    await bus.close();
    await redis.close();
  });
});

describe("RedisBus cold start", () => {
  it("logs info, never an error, while the network is not answering yet, then connects", async () => {
    const { lines, log } = recorder();
    const redis = fakeRedis();
    const port = await redis.listen();
    await redis.close();
    const bus = new RedisBus(redisCfg(port), log);
    void bus.start();
    setTimeout(() => void redis.listen(port), 700);
    await until("redis connected", () =>
      lines.some((l) => l.message === "redis connected"),
    );
    await until("both clients ready", () => bus.ready());
    expect(lines.filter((l) => l.level !== "info")).toEqual([]);
    const ready = lines.find((l) => l.message === "redis network ready");
    expect(ready?.fields?.probes).toBeGreaterThan(1);
    const connected = lines.filter((l) => l.message === "redis connected");
    expect(connected.map((l) => l.fields?.client).sort()).toEqual([
      "pub",
      "sub",
    ]);
    expect(typeof connected[0].fields?.elapsed_ms).toBe("number");
    await bus.close();
    await redis.close();
  }, 15_000);

  it("logs a lost connect after the network answered as info, with the reason", async () => {
    const { lines, log } = recorder();
    const redis = fakeRedis();
    const port = await redis.listen();
    await redis.close();
    const bus = new RedisBus(redisCfg(port), log, {
      probe: async () => undefined,
    });
    await bus.start();
    await until("a refused connect", () =>
      lines.some((l) => l.message === "redis connecting"),
    );
    expect(lines.filter((l) => l.level !== "info")).toEqual([]);
    const connecting = lines.find((l) => l.message === "redis connecting");
    expect(String(connecting?.fields?.reason)).toMatch(/ECONNREFUSED/);
    expect(connecting?.fields).not.toHaveProperty("error");
    await bus.close();
  });
});

describe("RedisBus error logs", () => {
  const net = Object.assign(new Error("connect ETIMEDOUT"), {
    code: "ETIMEDOUT",
  });
  const setup = () => {
    const { lines, log } = recorder();
    let t = 5_000_000;
    const bus = new RedisBus(redisCfg(1), log, { now: () => t });
    return { lines, bus, advance: (ms: number) => void (t += ms) };
  };

  it("keeps a lost connect quiet inside the startup window", async () => {
    const { lines, bus, advance } = setup();
    advance(NETWORK_BUDGET_MS - 1);
    clientsOf(bus).pub.emit("error", net);
    clientsOf(bus).sub.emit("error", net);
    expect(lines.map((l) => l.level)).toEqual(["info", "info"]);
    await bus.close();
  });

  it("warns for the same error once the window has passed", async () => {
    const { lines, bus, advance } = setup();
    advance(NETWORK_BUDGET_MS);
    clientsOf(bus).pub.emit("error", net);
    expect(lines).toEqual([
      {
        level: "warn",
        message: "redis error",
        fields: { error: "connect ETIMEDOUT" },
      },
    ]);
    await bus.close();
  });

  it("warns for the same error once the client has been ready", async () => {
    const { lines, bus } = setup();
    clientsOf(bus).pub.emit("ready");
    clientsOf(bus).pub.emit("error", net);
    expect(lines.map((l) => [l.level, l.message])).toEqual([
      ["info", "redis connected"],
      ["warn", "redis error"],
    ]);
    await bus.close();
  });

  it("keeps the sub client's window open while only the pub client is ready", async () => {
    const { lines, bus } = setup();
    clientsOf(bus).pub.emit("ready");
    lines.length = 0;
    clientsOf(bus).sub.emit("error", net);
    expect(lines.map((l) => l.level)).toEqual(["info"]);
    await bus.close();
  });

  it("warns at once when Redis itself refuses the client", async () => {
    const { lines, bus } = setup();
    clientsOf(bus).pub.emit(
      "error",
      new Error("WRONGPASS invalid username-password pair"),
    );
    expect(lines.map((l) => [l.level, l.message])).toEqual([
      ["warn", "redis error"],
    ]);
    await bus.close();
  });
});

describe("RedisBus close", () => {
  it("ends a bus that never connected without opening a connection", async () => {
    const redis = fakeRedis();
    const port = await redis.listen();
    const bus = new RedisBus(redisCfg(port), recorder().log);
    await bus.close();
    await new Promise((r) => setTimeout(r, 100));
    expect(redis.connections()).toBe(0);
    await redis.close();
  });

  it("stops a start() that is still waiting for the network", async () => {
    const { lines, log } = recorder();
    const redis = fakeRedis();
    const port = await redis.listen();
    const bus = new RedisBus(redisCfg(port), log, {
      probe: async () => {
        throw new Error("connect ETIMEDOUT");
      },
      sleep: (ms) => new Promise((r) => setTimeout(r, ms)),
    });
    const started = bus.start();
    await new Promise((r) => setTimeout(r, 50));
    await bus.close();
    await started;
    expect(redis.connections()).toBe(0);
    expect(lines.filter((l) => l.level !== "info")).toEqual([]);
    await redis.close();
  });
});

describe("RedisBus against a cache that stops answering", () => {
  it("gives up, says so once, and opens new connections by itself", async () => {
    const { lines, log } = recorder();
    // A socket that went silent never answers again, and nothing closes it.
    let silent = false;
    const dead = new Set<Socket>();
    const sockets = new Set<Socket>();
    let received = "";
    const server = createServer((socket) => {
      sockets.add(socket);
      if (silent) dead.add(socket);
      socket.on("error", () => undefined);
      socket.on("data", (chunk) => {
        received += chunk.toString();
        if (dead.has(socket)) return;
        for (const command of chunk.toString().split(/(?=\*\d+\r\n)/)) {
          const [, , name = "", , channel = ""] = command.split("\r\n");
          const kind = name.toLowerCase();
          socket.write(
            kind.endsWith("subscribe")
              ? `*3\r\n$${kind.length}\r\n${kind}\r\n$${channel.length}\r\n${channel}\r\n:1\r\n`
              : "+OK\r\n",
          );
        }
      });
    });
    const port = await new Promise<number>((resolve) =>
      server.listen(0, "127.0.0.1", () =>
        resolve((server.address() as { port: number }).port),
      ),
    );
    const bus = new RedisBus(redisCfg(port), log, {
      probe: () => Promise.resolve(),
    });
    await bus.start();
    await until("both clients ready", () => bus.ready());
    expect(await bus.claimTicket("a", 60)).toBe(true);

    silent = true;
    for (const s of sockets) dead.add(s);
    const began = Date.now();
    const settled = await Promise.allSettled([
      bus.claimTicket("b", 60),
      // Still unanswered when the connection is dropped for the claim before it.
      new Promise((resolve) => setTimeout(resolve, 2_000)).then(() =>
        bus.claimTicket("later", 60),
      ),
      bus.subscribe("c", () => undefined),
      bus.subscribe("c", () => undefined),
    ]);
    expect(settled.map((s) => s.status)).toEqual([
      "rejected",
      "rejected",
      "rejected",
      "rejected",
    ]);
    expect(Date.now() - began).toBeLessThan(8_000);
    const down = lines.filter((l) => l.message === "cache_unavailable");
    expect(down).toHaveLength(1);
    expect(down[0]).toMatchObject({
      level: "error",
      fields: { event: "cache_unavailable", reason: "no_answer" },
    });

    silent = false;
    let claimed = false;
    for (let i = 0; i < 4 && !claimed; i++)
      claimed = await bus.claimTicket(`d${i}`, 60).catch(() => false);
    expect(claimed).toBe(true);
    expect(received.split(":rt:jti:later").length - 1).toBe(1);
    let stop: (() => void) | undefined;
    for (let i = 0; i < 4 && !stop; i++)
      stop = await bus.subscribe("c", () => undefined).catch(() => undefined);
    expect(stop).toBeDefined();
    stop?.();
    expect(lines.some((l) => l.message === "cache_available")).toBe(true);
    await bus.close();
    for (const s of sockets) s.destroy();
    await new Promise<void>((resolve) => server.close(() => resolve()));
  }, 40_000);

  it("reports a lost cache and its return while nobody is connected", async () => {
    const { lines, log } = recorder();
    const first = fakeRedis();
    const port = await first.listen();
    const bus = new RedisBus(redisCfg(port), log, {
      probe: () => Promise.resolve(),
      heartbeatMs: 50,
    });
    await bus.start();
    await until("both clients ready", () => bus.ready());
    await first.close();
    const of = (message: string) => lines.filter((l) => l.message === message);
    await until(
      "the outage line",
      () => of("cache_unavailable").length > 0,
      10_000,
    );
    expect(of("cache_unavailable")).toEqual([
      expect.objectContaining({
        level: "error",
        fields: expect.objectContaining({ event: "cache_unavailable" }),
      }),
    ]);
    const second = fakeRedis();
    await second.listen(port);
    await until(
      "the recovery line",
      () => of("cache_available").length > 0,
      10_000,
    );
    expect(of("cache_unavailable")).toHaveLength(1);
    await bus.close();
    await second.close();
  }, 25_000);

  it("closes within its limit while the cache is gone", async () => {
    const redis = fakeRedis();
    const port = await redis.listen();
    const bus = new RedisBus(redisCfg(port), recorder().log, {
      probe: () => Promise.resolve(),
      heartbeatMs: 50,
    });
    await bus.start();
    await until("both clients ready", () => bus.ready());
    await redis.close();
    // Long enough for a heartbeat's ping to be waiting for the connection.
    await new Promise((r) => setTimeout(r, 300));
    const began = Date.now();
    await bus.close();
    expect(Date.now() - began).toBeLessThan(6_000);
  }, 15_000);

  it("replaces a quiet subscriber whose connection died", async () => {
    const { log } = recorder();
    const redis = fakeRedis();
    const port = await redis.listen();
    const bus = new RedisBus(redisCfg(port), log, {
      probe: () => Promise.resolve(),
      heartbeatMs: 50,
    });
    await bus.start();
    await until("both clients ready", () => bus.ready());
    const { sub } = clientsOf(bus);
    jest.spyOn(sub, "ping").mockReturnValue(new Promise(() => undefined));
    const before = redis.connections();
    await until(
      "a new subscriber connection",
      () => redis.connections() > before,
    );
    await bus.close();
    await redis.close();
  }, 15_000);
});
