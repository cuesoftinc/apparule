import {
  createServer,
  type IncomingMessage,
  type Server,
  type ServerResponse,
} from "node:http";
import type { Duplex } from "node:stream";
import { WebSocketServer } from "ws";
import type { Audience } from "./audience";
import type { Bus } from "./bus";
import type { Config } from "./config";
import type { Logger } from "./log";
import { Router } from "./router";
import { Session } from "./session";
import { versionInfo } from "./version";
import { TicketError, TicketVerifier } from "./ticket";

export interface Deps {
  cfg: Config;
  bus: Bus;
  audience: Audience;
  log: Logger;
  /** How long an upgrade waits for Redis on a cold start before refusing. */
  busWaitMs?: number;
}

export interface Gateway {
  server: Server;
  /** Sends every socket a goodbye and stops accepting new ones. */
  drain(): void;
  connections(): number;
}

const refuse = (socket: Duplex, status: number, text: string) => {
  socket.write(
    `HTTP/1.1 ${status} ${text}\r\nConnection: close\r\nContent-Length: 0\r\n\r\n`,
  );
  socket.destroy();
};

const BUS_WAIT_MS = 10_000;
const BUS_POLL_MS = 100;

// Cloud Run routes to a new instance as soon as it listens, while Redis is
// still connecting; the first sockets of a cold start wait for it here.
const busReady = async (bus: Bus, waitMs: number) => {
  const until = Date.now() + waitMs;
  while (!bus.ready()) {
    if (Date.now() >= until) return false;
    await new Promise((r) => setTimeout(r, BUS_POLL_MS));
  }
  return true;
};

const ticketOf = (req: IncomingMessage): string | undefined =>
  new URL(req.url ?? "/", "http://gateway").searchParams.get("ticket") ??
  undefined;

export const createGateway = (deps: Deps): Gateway => {
  const { cfg, bus, log } = deps;
  const verifier = new TicketVerifier(cfg.ticketPublicKeys);
  const sockets = new Map<string, Set<Session>>();
  let total = 0;
  let draining = false;
  // A socket that stopped answering pings is dropped.
  const alive = new WeakSet<object>();

  const wss = new WebSocketServer({
    noServer: true,
    maxPayload: cfg.maxFrameBytes,
    perMessageDeflate: false,
  });

  const json = (res: ServerResponse, status: number, body: unknown) => {
    res.writeHead(status, { "Content-Type": "application/json" });
    res.end(JSON.stringify(body));
  };
  const router = new Router()
    .get("/health", (_req, res) => json(res, 200, { status: "healthy" }))
    .get("/version", (_req, res) => json(res, 200, versionInfo()))
    .get("/ready", (_req, res) =>
      bus.ready() && !draining
        ? json(res, 200, { status: "ready", connections: total })
        : json(res, 503, { status: "not_ready" }),
    );

  const server = createServer((req, res) => {
    const path = (req.url ?? "").split("?")[0];
    const handler = router.match(req.method, path);
    if (handler) return handler(req, res);
    json(res, 404, { error: "not_found" });
  });

  server.on("upgrade", (req, socket, head) => {
    void (async () => {
      const path = (req.url ?? "").split("?")[0];
      if (path !== "/v1/socket") return refuse(socket, 404, "Not Found");
      if (draining || total >= cfg.maxConnections) {
        return refuse(socket, 503, "Service Unavailable");
      }
      // The slot is taken here, before any await, so concurrent upgrades cannot all pass the cap.
      total++;
      let handedOff = false;
      let released = false;
      const release = () => {
        if (released) return;
        released = true;
        total--;
      };
      socket.once("close", () => {
        if (!handedOff) release();
      });
      const origin = req.headers.origin;
      if (origin !== undefined && !cfg.allowedOrigins.includes(origin)) {
        log.warn("socket refused", { why: "origin" });
        return refuse(socket, 403, "Forbidden");
      }
      let claims;
      try {
        claims = verifier.verify(ticketOf(req));
      } catch (err) {
        log.warn("socket refused", {
          why: err instanceof TicketError ? err.message : "ticket",
        });
        return refuse(socket, 401, "Unauthorized");
      }
      if (!(await busReady(bus, deps.busWaitMs ?? BUS_WAIT_MS))) {
        log.error("socket refused", {
          why: "bus_not_ready",
          errorKind: "BusNotReady",
        });
        return refuse(socket, 503, "Service Unavailable");
      }
      try {
        const ttl = claims.exp - Date.now() / 1000 + 60;
        if (!(await bus.claimTicket(claims.jti, ttl))) {
          log.warn("socket refused", { why: "ticket_used" });
          return refuse(socket, 401, "Unauthorized");
        }
      } catch (err) {
        // Without Redis a ticket cannot be made single use: refuse rather than guess.
        log.error("ticket claim failed", {
          error: String(err),
          errorKind: "TicketClaimError",
        });
        return refuse(socket, 503, "Service Unavailable");
      }
      // A drain that began during the awaits above must not take a new socket.
      if (draining) return refuse(socket, 503, "Service Unavailable");
      handedOff = true;
      wss.handleUpgrade(req, socket, head, (ws) => {
        // handleUpgrade with a callback never emits "connection", so a socket is marked alive here.
        alive.add(ws);
        ws.on("pong", () => alive.add(ws));
        const session = new Session(claims.account_id, ws, deps, (s) => {
          release();
          const set = sockets.get(s.account);
          set?.delete(s);
          if (set?.size === 0) sockets.delete(s.account);
        });
        const set = sockets.get(claims.account_id) ?? new Set<Session>();
        sockets.set(claims.account_id, set);
        set.add(session);
        while (set.size > cfg.maxSocketsPerAccount) {
          const oldest = [...set].sort((a, b) => a.startedAt - b.startedAt)[0];
          oldest.close("replaced");
        }
        session.start().catch((err) => {
          log.error("subscribe failed", {
            error: String(err),
            errorKind: "SubscribeError",
          });
          session.close("ticket_expired");
        });
      });
    })().catch((err) => {
      log.error("upgrade failed", {
        error: String(err),
        errorKind: "UpgradeError",
      });
      socket.destroy();
    });
  });

  const heartbeat = setInterval(() => {
    for (const ws of wss.clients) {
      if (!alive.has(ws)) {
        log.warn("socket dropped", { why: "no_pong" });
        ws.terminate();
        continue;
      }
      alive.delete(ws);
      ws.ping();
    }
  }, cfg.heartbeatMs);
  heartbeat.unref();
  server.on("close", () => clearInterval(heartbeat));

  return {
    server,
    connections: () => total,
    drain: () => {
      draining = true;
      for (const set of [...sockets.values()]) {
        for (const s of [...set]) s.close("ticket_expired");
      }
    },
  };
};
