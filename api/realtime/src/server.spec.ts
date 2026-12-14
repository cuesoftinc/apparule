import { randomUUID } from "node:crypto";
import type { AddressInfo } from "node:net";
import WebSocket from "ws";
import { accountChannel, liveChannel } from "./bus";
import type { Audience } from "./audience";
import { silentLogger } from "./log";
import { createGateway, type Gateway } from "./server";
import { keyPair, mintTicket, MemoryBus, testConfig } from "./testing/helpers";
import type { Config } from "./config";

const { privateKey, raw } = keyPair();
let bus: MemoryBus;
let gateway: Gateway;
let port: number;
interface Stub extends Audience {
  asked: string[][];
  members: string[];
  joinAsked: string[][];
  allowJoin: boolean;
  allowHearts: boolean;
  invalidated: string[];
  epochs: Map<string, number>;
  /** Runs inside the next access() call, to change things while it is in flight. */
  during: (() => void) | null;
  /** Holds the next access() answer (computed already) until released. */
  gate: Promise<void> | null;
}
let audience: Stub;

const start = async (over: Partial<Config> = {}, busWaitMs = 200) => {
  bus = new MemoryBus();
  audience = {
    asked: [],
    members: [],
    joinAsked: [],
    allowJoin: true,
    allowHearts: true,
    invalidated: [],
    epochs: new Map(),
    during: null,
    gate: null,
    epoch(account) {
      return audience.epochs.get(account) ?? 0;
    },
    async access(live, account) {
      audience.joinAsked.push([live, account]);
      const answer = {
        allowed: audience.allowJoin,
        hearts: audience.allowJoin && audience.allowHearts,
      };
      const run = audience.during;
      audience.during = null;
      run?.();
      const gate = audience.gate;
      audience.gate = null;
      if (gate) await gate;
      return answer;
    },
    invalidate(account) {
      audience.epochs.set(account, audience.epoch(account) + 1);
      audience.invalidated.push(account);
    },
    async others(conv, account) {
      audience.asked.push([conv, account]);
      return audience.members;
    },
  };
  gateway = createGateway({
    cfg: testConfig(raw, over),
    bus,
    audience,
    log: silentLogger,
    busWaitMs,
  });
  await new Promise<void>((r) => gateway.server.listen(0, r));
  port = (gateway.server.address() as AddressInfo).port;
};

afterEach(async () => {
  gateway.drain();
  await new Promise((r) => gateway.server.close(r));
  gateway.server.closeAllConnections();
});

const open = (
  ticket: string | undefined,
  origin?: string,
): Promise<{ ws: WebSocket; status?: number }> =>
  new Promise((resolve) => {
    const url = `ws://127.0.0.1:${port}/v1/socket${ticket ? `?ticket=${ticket}` : ""}`;
    const ws = new WebSocket(url, { origin });
    ws.on("open", () => resolve({ ws }));
    ws.on("unexpected-response", (_req, res) => {
      resolve({ ws, status: res.statusCode });
      res.resume();
    });
    ws.on("error", () => undefined);
  });

const nextMessage = (ws: WebSocket) =>
  new Promise<Record<string, unknown>>((resolve) =>
    ws.once("message", (d) => resolve(JSON.parse(String(d)))),
  );

const settle = () => new Promise((r) => setTimeout(r, 30));

describe("gateway", () => {
  it("serves the release it runs at /version", async () => {
    await start();
    const res = await fetch(`http://127.0.0.1:${port}/version`);
    expect(res.status).toBe(200);
    expect(Object.keys(await res.json()).sort()).toEqual([
      "commit",
      "env",
      "service",
      "version",
    ]);
  });

  it("answers health and readiness", async () => {
    await start();
    const base = `http://127.0.0.1:${port}`;
    expect((await fetch(`${base}/health`)).status).toBe(200);
    expect((await fetch(`${base}/ready`)).status).toBe(200);
    bus.up = false;
    expect((await fetch(`${base}/ready`)).status).toBe(503);
    expect((await fetch(`${base}/nope`)).status).toBe(404);
  });

  it("refuses a missing, forged, used and upload-prefixed ticket", async () => {
    await start();
    expect((await open(undefined)).status).toBe(401);
    expect((await open(mintTicket(keyPair().privateKey).ticket)).status).toBe(
      401,
    );
    expect((await open(mintTicket(privateKey, {}, "v1").ticket)).status).toBe(
      401,
    );
    const { ticket } = mintTicket(privateKey);
    const first = await open(ticket);
    expect(first.status).toBeUndefined();
    first.ws.close();
    expect((await open(ticket)).status).toBe(401);
  });

  it("fails closed when Redis cannot claim the ticket", async () => {
    await start();
    bus.failClaims = true;
    expect((await open(mintTicket(privateKey).ticket)).status).toBe(503);
  });

  it("holds an upgrade until Redis is up, then refuses past the wait", async () => {
    await start();
    bus.up = false;
    setTimeout(() => (bus.up = true), 120);
    const late = await open(mintTicket(privateKey).ticket);
    expect(late.status).toBeUndefined();
    late.ws.close();
    bus.up = false;
    expect((await open(mintTicket(privateKey).ticket)).status).toBe(503);
  });

  it("checks the origin of a browser and lets the app through without one", async () => {
    await start();
    expect(
      (await open(mintTicket(privateKey).ticket, "https://evil.test")).status,
    ).toBe(403);
    const ok = await open(
      mintTicket(privateKey).ticket,
      "https://apparule.test",
    );
    expect(ok.status).toBeUndefined();
    ok.ws.close();
    const app = await open(mintTicket(privateKey).ticket);
    expect(app.status).toBeUndefined();
    app.ws.close();
  });

  it("holds the cap against upgrades that arrive together", async () => {
    await start({ maxConnections: 1 });
    bus.claimDelayMs = 40;
    const tries = await Promise.all(
      [1, 2, 3].map(() => open(mintTicket(privateKey).ticket)),
    );
    const connected = tries.filter((t) => t.status === undefined);
    expect(connected).toHaveLength(1);
    expect(tries.filter((t) => t.status === 503)).toHaveLength(2);
    expect(gateway.connections()).toBe(1);
    connected[0].ws.close();
    await settle();
    expect(gateway.connections()).toBe(0);
  });

  it("gives the slot back when a ticket is refused", async () => {
    await start({ maxConnections: 1 });
    expect((await open(mintTicket(keyPair().privateKey).ticket)).status).toBe(
      401,
    );
    await settle();
    expect(gateway.connections()).toBe(0);
    const ok = await open(mintTicket(privateKey).ticket);
    expect(ok.status).toBeUndefined();
    ok.ws.close();
  });

  it("refuses past the connection cap", async () => {
    await start({ maxConnections: 1 });
    const a = await open(mintTicket(privateKey).ticket);
    expect((await open(mintTicket(privateKey).ticket)).status).toBe(503);
    a.ws.close();
  });

  it("forwards an inbox ping to the account's socket and nothing else", async () => {
    await start();
    const account = randomUUID();
    const { ws } = await open(
      mintTicket(privateKey, { account_id: account }).ticket,
    );
    await settle();
    const conv = randomUUID();
    const msg = randomUUID();
    const got = nextMessage(ws);
    await bus.publish(
      accountChannel("apparule", account),
      JSON.stringify({
        t: "inbox.updated",
        conversation_id: conv,
        message_id: msg,
        body: "x",
      }),
    );
    expect(await got).toEqual({
      t: "inbox.updated",
      conversation_id: conv,
      message_id: msg,
    });
    ws.close();
    await settle();
    expect(bus.channels.size).toBe(0);
  });

  it("sends typing to the audience common names, once every two seconds", async () => {
    await start();
    const me = randomUUID();
    const other = randomUUID();
    audience.members = [other];
    const { ws } = await open(
      mintTicket(privateKey, { account_id: me }).ticket,
    );
    await settle();
    const conv = randomUUID();
    ws.send(JSON.stringify({ t: "typing", conversation_id: conv }));
    ws.send(JSON.stringify({ t: "typing", conversation_id: conv }));
    await settle();
    expect(audience.asked).toEqual([[conv, me]]);
    expect(bus.published).toHaveLength(1);
    expect(bus.published[0].channel).toBe(accountChannel("apparule", other));
    expect(JSON.parse(bus.published[0].payload)).toEqual({
      t: "typing",
      conversation_id: conv,
      account_id: me,
    });
    ws.close();
  });

  it("joins a live room, fans out its frames and publishes hearts to the room", async () => {
    await start();
    const live = randomUUID();
    const a = await open(mintTicket(privateKey).ticket);
    const b = await open(mintTicket(privateKey).ticket);
    for (const s of [a, b])
      s.ws.send(JSON.stringify({ t: "subscribe", live_id: live }));
    await settle();
    const gotA = nextMessage(a.ws);
    const gotB = nextMessage(b.ws);
    a.ws.send(JSON.stringify({ t: "hearts", live_id: live, count: 3 }));
    expect(await gotA).toEqual({ t: "live.hearts", live_id: live, count: 3 });
    expect(await gotB).toEqual({ t: "live.hearts", live_id: live, count: 3 });
    a.ws.send(JSON.stringify({ t: "unsubscribe", live_id: live }));
    await settle();
    expect(bus.channels.get(liveChannel("apparule", live))?.size).toBe(1);
    a.ws.close();
    b.ws.close();
  });

  it("tells the client the room is listening, so it rereads what it missed", async () => {
    await start();
    const live = randomUUID();
    const { ws } = await open(mintTicket(privateKey).ticket);
    const got = nextMessage(ws);
    ws.send(JSON.stringify({ t: "subscribe", live_id: live }));
    expect(await got).toEqual({ t: "subscribed", live_id: live });
    ws.close();
  });

  it("coalesces live frames to one a second", async () => {
    await start();
    const live = randomUUID();
    const { ws } = await open(mintTicket(privateKey).ticket);
    ws.send(JSON.stringify({ t: "subscribe", live_id: live }));
    await settle();
    const received: Record<string, unknown>[] = [];
    ws.on("message", (d) => received.push(JSON.parse(String(d))));
    for (let viewers = 1; viewers <= 5; viewers++) {
      await bus.publish(
        liveChannel("apparule", live),
        JSON.stringify({
          t: "live.state",
          live_id: live,
          status: "live",
          viewers,
        }),
      );
    }
    await settle();
    expect(received).toHaveLength(1);
    expect(received[0].viewers).toBe(1);
    await new Promise((r) => setTimeout(r, 1100));
    expect(received).toHaveLength(2);
    expect(received[1].viewers).toBe(5);
    ws.close();
  });

  it("refuses a room common says no to, and the hearts sent into it", async () => {
    await start();
    audience.allowJoin = false;
    const live = randomUUID();
    const { ws } = await open(mintTicket(privateKey).ticket);
    ws.send(JSON.stringify({ t: "subscribe", live_id: live }));
    await settle();
    ws.send(JSON.stringify({ t: "hearts", live_id: live, count: 2 }));
    await settle();
    expect(audience.joinAsked).toHaveLength(1);
    expect(bus.channels.size).toBe(1); // the account channel only
    expect(bus.published).toHaveLength(0);
    ws.close();
  });

  it("takes no hearts where common allows the room but not hearts", async () => {
    await start();
    audience.allowHearts = false;
    const live = randomUUID();
    const { ws } = await open(mintTicket(privateKey).ticket);
    ws.send(JSON.stringify({ t: "subscribe", live_id: live }));
    await settle();
    ws.send(JSON.stringify({ t: "hearts", live_id: live, count: 2 }));
    await settle();
    expect(bus.channels.get(liveChannel("apparule", live))?.size).toBe(1);
    expect(bus.published).toHaveLength(0);
    ws.close();
  });

  it("drops a room quietly on a recheck ping, forgets the cache and keeps the socket", async () => {
    await start();
    const account = randomUUID();
    const live = randomUUID();
    const { ws } = await open(
      mintTicket(privateKey, { account_id: account }).ticket,
    );
    ws.send(JSON.stringify({ t: "subscribe", live_id: live }));
    await settle();
    expect(bus.channels.get(liveChannel("apparule", live))?.size).toBe(1);
    const received: unknown[] = [];
    ws.on("message", (d) => received.push(JSON.parse(String(d))));
    audience.allowJoin = false;
    await bus.publish(
      accountChannel("apparule", account),
      JSON.stringify({ t: "rooms.recheck" }),
    );
    await settle();
    expect(audience.invalidated).toContain(account);
    expect(bus.channels.get(liveChannel("apparule", live))).toBeUndefined();
    expect(received).toEqual([]);
    expect(ws.readyState).toBe(WebSocket.OPEN);
    ws.close();
  });

  it("asks again when the account was invalidated while the answer was in flight", async () => {
    await start();
    const account = randomUUID();
    const live = randomUUID();
    const { ws } = await open(
      mintTicket(privateKey, { account_id: account }).ticket,
    );
    await settle();
    // The first answer says yes, but a block lands before it comes back: the answer is stale.
    audience.during = () => {
      audience.invalidate(account);
      audience.allowJoin = false;
    };
    ws.send(JSON.stringify({ t: "subscribe", live_id: live }));
    await settle();
    expect(audience.joinAsked.length).toBeGreaterThanOrEqual(2);
    expect(bus.channels.get(liveChannel("apparule", live))).toBeUndefined();
    ws.close();
  });

  it("rechecks a room whose access answer is still in flight too", async () => {
    await start({ roomRecheckSeconds: 1 });
    const live = randomUUID();
    const { ws } = await open(mintTicket(privateKey).ticket);
    await settle();
    let release!: () => void;
    audience.gate = new Promise<void>((r) => (release = r));
    ws.send(JSON.stringify({ t: "subscribe", live_id: live }));
    await settle();
    audience.allowJoin = false;
    await new Promise((r) => setTimeout(r, 1200));
    release();
    await settle();
    expect(bus.channels.get(liveChannel("apparule", live))).toBeUndefined();
    ws.close();
  });

  it("rechecks granted rooms on a timer, so a lost ping does not keep someone in", async () => {
    await start({ roomRecheckSeconds: 1 });
    const live = randomUUID();
    const { ws } = await open(mintTicket(privateKey).ticket);
    ws.send(JSON.stringify({ t: "subscribe", live_id: live }));
    await settle();
    audience.allowJoin = false;
    await new Promise((r) => setTimeout(r, 1200));
    expect(bus.channels.get(liveChannel("apparule", live))).toBeUndefined();
    ws.close();
  });

  it("keeps a listener out of a room left while the subscription was in flight", async () => {
    await start();
    const live = randomUUID();
    let release!: () => void;
    const { ws } = await open(mintTicket(privateKey).ticket);
    await settle();
    bus.subscribeGate = new Promise<void>((r) => (release = r));
    ws.send(JSON.stringify({ t: "subscribe", live_id: live }));
    await settle();
    ws.send(JSON.stringify({ t: "unsubscribe", live_id: live }));
    await settle();
    bus.subscribeGate = null;
    release();
    await settle();
    expect(bus.channels.get(liveChannel("apparule", live))).toBeUndefined();
    ws.close();
  });

  it("does not take hearts for a room the socket never joined", async () => {
    await start();
    const { ws } = await open(mintTicket(privateKey).ticket);
    ws.send(JSON.stringify({ t: "hearts", live_id: randomUUID(), count: 1 }));
    await settle();
    expect(bus.published).toHaveLength(0);
    ws.close();
  });

  it("closes a frame over the size cap and a binary frame", async () => {
    await start();
    const big = await open(mintTicket(privateKey).ticket);
    const bigClosed = new Promise<number>((r) =>
      big.ws.on("close", (code) => r(code)),
    );
    big.ws.send("x".repeat(2000));
    expect(await bigClosed).toBe(1009);
    const bin = await open(mintTicket(privateKey).ticket);
    const binClosed = new Promise<number>((r) =>
      bin.ws.on("close", (code) => r(code)),
    );
    bin.ws.send(Buffer.from([1, 2, 3]));
    expect(await binClosed).toBe(1003);
  });

  it("closes a socket that keeps sending invalid frames", async () => {
    await start({ framesPerSecond: 1000 });
    const { ws } = await open(mintTicket(privateKey).ticket);
    const closed = new Promise<number>((r) =>
      ws.on("close", (code) => r(code)),
    );
    for (let i = 0; i < 60; i++) ws.send("nonsense");
    expect(await closed).toBe(1008);
  });

  it("drops frames over four a second without closing", async () => {
    await start({ framesPerSecond: 4 });
    audience.members = [randomUUID()];
    const { ws } = await open(mintTicket(privateKey).ticket);
    await settle();
    for (let i = 0; i < 10; i++) {
      ws.send(JSON.stringify({ t: "typing", conversation_id: randomUUID() }));
    }
    await settle();
    expect(audience.asked.length).toBeLessThanOrEqual(5);
    expect(ws.readyState).toBe(WebSocket.OPEN);
    ws.close();
  });

  it("replaces the oldest socket past the per-account cap", async () => {
    await start({ maxSocketsPerAccount: 2 });
    const account = randomUUID();
    const mk = () =>
      open(mintTicket(privateKey, { account_id: account }).ticket);
    const first = await mk();
    const bye = nextMessage(first.ws);
    await settle();
    const second = await mk();
    await new Promise((r) => setTimeout(r, 5));
    const third = await mk();
    expect(await bye).toEqual({ t: "goodbye", reason: "replaced" });
    second.ws.close();
    third.ws.close();
  });

  it("says goodbye when the socket reaches its lifetime and on drain", async () => {
    await start({ socketMaxSeconds: 1 });
    const { ws } = await open(mintTicket(privateKey).ticket);
    expect(await nextMessage(ws)).toEqual({
      t: "goodbye",
      reason: "ticket_expired",
    });
    await settle();
    expect(gateway.connections()).toBe(0);
  });

  it("pings a live socket on every heartbeat and keeps it open", async () => {
    await start({ heartbeatMs: 50 });
    const { ws } = await open(mintTicket(privateKey).ticket);
    let pings = 0;
    ws.on("ping", () => pings++);
    await new Promise((r) => setTimeout(r, 400));
    expect(pings).toBeGreaterThanOrEqual(3);
    expect(ws.readyState).toBe(WebSocket.OPEN);
    ws.close();
  });

  it("drains every socket on shutdown and refuses new ones", async () => {
    await start();
    const { ws } = await open(mintTicket(privateKey).ticket);
    const bye = nextMessage(ws);
    gateway.drain();
    expect(await bye).toEqual({ t: "goodbye", reason: "ticket_expired" });
    expect((await open(mintTicket(privateKey).ticket)).status).toBe(503);
  });

  it("honours a goodbye published by common", async () => {
    await start();
    const account = randomUUID();
    const { ws } = await open(
      mintTicket(privateKey, { account_id: account }).ticket,
    );
    await settle();
    const bye = nextMessage(ws);
    await bus.publish(
      accountChannel("apparule", account),
      JSON.stringify({ t: "goodbye", reason: "blocked" }),
    );
    expect(await bye).toEqual({ t: "goodbye", reason: "blocked" });
  });
});
