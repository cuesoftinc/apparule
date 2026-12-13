import type { WebSocket } from "ws";
import { NO_ACCESS, type Audience } from "./audience";
import { accountChannel, liveChannel, type Bus } from "./bus";
import type { Config } from "./config";
import { inbound, outbound, type Frame, type Kind } from "./frames";
import type { Logger } from "./log";

export interface SessionDeps {
  cfg: Config;
  bus: Bus;
  audience: Audience;
  log: Logger;
  now?: () => number;
}

/** What a socket may say again: typing once every 2 seconds per conversation. */
const TYPING_GAP_MS = 2_000;
/** Live frames reach a socket at most once a second per kind and room. */
const COALESCE_MS = 1_000;
/** This many refused frames inside the window close the socket. */
const ABUSE_LIMIT = 40;
const ABUSE_WINDOW_MS = 10_000;

interface Pending {
  frame: Frame;
  timer: NodeJS.Timeout;
}

export class Session {
  readonly startedAt: number;
  private readonly unsubscribers = new Map<string, () => void>();
  /** Rooms asked for (a marker held while the access check and the subscription are in flight). */
  private readonly rooms = new Set<string>();
  /** Rooms common let this account into, and whether it may send hearts there. */
  private readonly granted = new Map<string, { hearts: boolean }>();
  private readonly recheckTimer: NodeJS.Timeout;
  private readonly lastSent = new Map<string, number>();
  private readonly pending = new Map<string, Pending>();
  private readonly typedAt = new Map<string, number>();
  private tokens: number;
  private refilledAt: number;
  private refused: number[] = [];
  private closed = false;
  private readonly lifetime: NodeJS.Timeout;

  constructor(
    readonly account: string,
    private readonly ws: WebSocket,
    private readonly d: SessionDeps,
    private readonly onClosed: (s: Session) => void,
  ) {
    const now = this.now();
    this.startedAt = now;
    this.tokens = d.cfg.framesPerSecond;
    this.refilledAt = now;
    this.lifetime = setTimeout(
      () => this.goodbye("ticket_expired"),
      d.cfg.socketMaxSeconds * 1000,
    );
    // A block never depends on one best-effort message: granted rooms are asked about again on a timer.
    this.recheckTimer = setInterval(
      () => void this.recheck(),
      d.cfg.roomRecheckSeconds * 1000,
    );
    this.recheckTimer.unref();
    ws.on("message", (data, isBinary) => this.onMessage(data, isBinary));
    ws.on("close", () => this.dispose());
    ws.on("error", (err) => {
      this.d.log.error("socket error", {
        error: err.message,
        errorKind: "WebSocketError",
      });
      this.dispose();
    });
  }

  private now() {
    return (this.d.now ?? Date.now)();
  }

  /** Starts listening on the account's channel; throws when Redis is unreachable. */
  async start() {
    await this.listen("account", this.account, (payload) =>
      this.deliver("account", this.account, payload),
    );
  }

  private async listen(
    kind: Kind,
    id: string,
    handler: (payload: string) => void,
  ) {
    const channel =
      kind === "account"
        ? accountChannel(this.d.cfg.redis.keyPrefix, id)
        : liveChannel(this.d.cfg.redis.keyPrefix, id);
    const stop = await this.d.bus.subscribe(channel, handler);
    const key = `${kind}:${id}`;
    // Closed, left again while this was in flight, or already listening: drop the listener just made.
    if (
      this.closed ||
      (kind === "live" && !this.rooms.has(id)) ||
      this.unsubscribers.has(key)
    ) {
      stop();
      return;
    }
    this.unsubscribers.set(key, stop);
  }

  private deliver(kind: Kind, id: string, payload: string) {
    const frame = outbound(kind, id, payload);
    if (!frame) return;
    if (frame.t === "goodbye") {
      this.d.audience.invalidate(this.account);
      this.goodbye(frame.reason as "ticket_expired" | "replaced" | "blocked");
      return;
    }
    if (frame.t === "rooms.recheck") {
      // Internal: common says something changed; nothing is sent to the client.
      this.d.audience.invalidate(this.account);
      void this.recheck();
      return;
    }
    if (frame.t === "live.state" || frame.t === "live.comments") {
      this.coalesce(frame, false);
    } else if (frame.t === "live.hearts") {
      this.coalesce(frame, true);
    } else {
      this.send(frame);
    }
  }

  /** At most one frame a second per kind and room; the latest wins, hearts add up. */
  private coalesce(frame: Frame, sum: boolean) {
    const key = `${frame.t}:${frame.live_id}`;
    const waiting = this.pending.get(key);
    if (waiting) {
      if (sum) {
        waiting.frame = {
          ...frame,
          count: Number(waiting.frame.count) + Number(frame.count),
        };
      } else {
        waiting.frame = frame;
      }
      return;
    }
    const wait = (this.lastSent.get(key) ?? 0) + COALESCE_MS - this.now();
    if (wait <= 0) {
      this.lastSent.set(key, this.now());
      this.send(frame);
      return;
    }
    const entry: Pending = {
      frame,
      timer: setTimeout(() => {
        this.pending.delete(key);
        this.lastSent.set(key, this.now());
        this.send(entry.frame);
      }, wait),
    };
    this.pending.set(key, entry);
  }

  private send(frame: Frame) {
    if (this.closed || this.ws.readyState !== this.ws.OPEN) return;
    this.ws.send(JSON.stringify(frame));
  }

  goodbye(reason: "ticket_expired" | "replaced" | "blocked") {
    if (this.closed) return;
    this.send({ t: "goodbye", reason });
    this.ws.close(1000, reason);
    this.dispose();
  }

  private refuse(why: string) {
    const now = this.now();
    this.refused = this.refused.filter((t) => now - t < ABUSE_WINDOW_MS);
    this.refused.push(now);
    if (this.refused.length >= ABUSE_LIMIT) {
      this.d.log.warn("socket closed for abuse", { why });
      this.ws.close(1008, "too many frames");
      this.dispose();
    }
  }

  private takeToken(): boolean {
    const now = this.now();
    const cap = this.d.cfg.framesPerSecond;
    this.tokens = Math.min(
      cap,
      this.tokens + ((now - this.refilledAt) / 1000) * cap,
    );
    this.refilledAt = now;
    if (this.tokens < 1) return false;
    this.tokens -= 1;
    return true;
  }

  private onMessage(data: unknown, isBinary: boolean) {
    if (this.closed) return;
    if (isBinary) {
      this.ws.close(1003, "text frames only");
      this.dispose();
      return;
    }
    if (!this.takeToken()) return this.refuse("rate");
    const frame = inbound(String(data));
    if (!frame) return this.refuse("invalid");
    void this.handle(frame).catch((err) =>
      this.d.log.warn("frame failed", { error: String(err) }),
    );
  }

  private async handle(frame: NonNullable<ReturnType<typeof inbound>>) {
    switch (frame.t) {
      case "subscribe": {
        if (this.rooms.has(frame.live_id)) return;
        if (this.rooms.size >= this.d.cfg.maxRoomsPerSocket) {
          return this.refuse("rooms");
        }
        const live = frame.live_id;
        this.rooms.add(live);
        // An answer asked for before an invalidate may predate a block: ask again, and refuse if it keeps changing.
        let access = NO_ACCESS;
        for (let tries = 0; tries < 3; tries++) {
          const epoch = this.d.audience.epoch(this.account);
          access = await this.d.audience.access(live, this.account);
          if (this.d.audience.epoch(this.account) === epoch) break;
          access = NO_ACCESS;
        }
        if (!this.rooms.has(live)) return; // left while the check ran
        if (!access.allowed) {
          this.rooms.delete(live);
          return this.refuse("room_refused");
        }
        this.granted.set(live, { hearts: access.hearts });
        await this.listen("live", live, (payload) =>
          this.deliver("live", live, payload),
        );
        // Anything published before the listener was in place is lost: the client rereads on this.
        if (this.rooms.has(live)) this.send({ t: "subscribed", live_id: live });
        return;
      }
      case "unsubscribe": {
        this.leave(frame.live_id);
        return;
      }
      case "hearts": {
        if (
          !this.granted.get(frame.live_id)?.hearts ||
          !this.rooms.has(frame.live_id)
        ) {
          return this.refuse("not_in_room");
        }
        await this.d.bus.publish(
          liveChannel(this.d.cfg.redis.keyPrefix, frame.live_id),
          JSON.stringify({
            t: "live.hearts",
            live_id: frame.live_id,
            count: frame.count,
          }),
        );
        return;
      }
      case "typing": {
        const last = this.typedAt.get(frame.conversation_id) ?? 0;
        if (this.now() - last < TYPING_GAP_MS) return;
        this.typedAt.set(frame.conversation_id, this.now());
        const others = await this.d.audience.others(
          frame.conversation_id,
          this.account,
        );
        const payload = JSON.stringify({
          t: "typing",
          conversation_id: frame.conversation_id,
          account_id: this.account,
        });
        await Promise.all(
          others.map((a) =>
            this.d.bus.publish(
              accountChannel(this.d.cfg.redis.keyPrefix, a),
              payload,
            ),
          ),
        );
        return;
      }
    }
  }

  /** Asks common again about every room asked for, granted or still in flight: one no longer allowed is left quietly, hearts are kept or taken back. */
  private async recheck() {
    for (const live of [...this.rooms]) {
      let access;
      try {
        access = await this.d.audience.access(live, this.account);
      } catch {
        continue;
      }
      if (this.closed || !this.rooms.has(live)) continue;
      if (!access.allowed) this.leave(live);
      else if (this.granted.has(live)) {
        this.granted.set(live, { hearts: access.hearts });
      }
    }
  }

  private leave(live: string) {
    this.rooms.delete(live);
    this.granted.delete(live);
    this.unsubscribers.get(`live:${live}`)?.();
    this.unsubscribers.delete(`live:${live}`);
  }

  /** Closes the socket with a goodbye (a deploy or a shutdown). */
  close(reason: "ticket_expired" | "replaced" = "ticket_expired") {
    this.goodbye(reason);
  }

  private dispose() {
    if (this.closed) return;
    this.closed = true;
    clearTimeout(this.lifetime);
    clearInterval(this.recheckTimer);
    for (const p of this.pending.values()) clearTimeout(p.timer);
    this.pending.clear();
    for (const stop of this.unsubscribers.values()) stop();
    this.unsubscribers.clear();
    this.onClosed(this);
  }
}
