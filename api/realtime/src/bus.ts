import { Redis } from "ioredis";
import type { Config } from "./config";
import type { Logger } from "./log";
import {
  backoffMs,
  COMMAND_TIMEOUT_MS,
  HEARTBEAT_MS,
  CONNECT_TIMEOUT_MS,
  isNetworkError,
  NETWORK_BUDGET_MS,
  waitForNetwork,
  type Probe,
} from "./startup";

export type Listener = (payload: string) => void;

/** Redis pub/sub, plus the one key the gateway writes (a ticket's single use). */
export interface Bus {
  /** Listens on a channel; the returned function stops it. */
  subscribe(channel: string, listener: Listener): Promise<() => void>;
  publish(channel: string, payload: string): Promise<void>;
  /** True the first time a ticket id is seen; false for a replay. Throws when Redis cannot say. */
  claimTicket(jti: string, ttlSeconds: number): Promise<boolean>;
  ready(): boolean;
  close(): Promise<void>;
}

export const accountChannel = (prefix: string, account: string) =>
  `${prefix}:rt:acct:${account}`;
export const liveChannel = (prefix: string, stream: string) =>
  `${prefix}:live:${stream}`;

/** Rejects when `sent` has not settled in `ms`; the subscriber itself must keep no timeout, or a quiet channel ends it. */
const within = async <T>(ms: number, sent: Promise<T>): Promise<T> => {
  let timer: NodeJS.Timeout | undefined;
  try {
    return await Promise.race([
      sent,
      new Promise<never>((_, reject) => {
        timer = setTimeout(
          () => reject(new Error("the cache did not answer")),
          ms,
        );
      }),
    ]);
  } finally {
    clearTimeout(timer);
  }
};

export interface BusOptions {
  probe?: Probe;
  sleep?: (ms: number) => Promise<void>;
  now?: () => number;
  heartbeatMs?: number;
}

export class RedisBus implements Bus {
  private readonly pub: Redis;
  private readonly sub: Redis;
  private readonly listeners = new Map<string, Set<Listener>>();
  private readonly prefix: string;
  private readonly began: number;
  private readonly connected = new Set<Redis>();
  private readonly stopping = new AbortController();
  private readonly opening = new WeakMap<Set<Listener>, Promise<unknown>>();
  private downSince?: number;
  private lastDownLog?: number;
  private announced = false;
  private readonly reopened = new Map<Redis, number>();
  private heartbeat?: NodeJS.Timeout;

  constructor(
    private readonly cfg: Config["redis"],
    private readonly log: Logger,
    private readonly opts: BusOptions = {},
  ) {
    this.prefix = cfg.keyPrefix;
    this.began = this.now();
    const options = {
      host: cfg.host,
      port: cfg.port,
      username: cfg.username || undefined,
      password: cfg.password || undefined,
      db: cfg.db,
      tls: cfg.tls ? { minVersion: "TLSv1.2" as const } : undefined,
      connectTimeout: CONNECT_TIMEOUT_MS,
      maxRetriesPerRequest: 2,
      retryStrategy: backoffMs,
      // start() connects once the network answers.
      lazyConnect: true,
      // The account may not run INFO; ioredis warns on every reconnect that the ready check was skipped.
      enableReadyCheck: false,
    };
    this.pub = new Redis({
      ...options,
      commandTimeout: COMMAND_TIMEOUT_MS,
      // A claim the cache carried out but never answered would, sent again, read as a ticket used twice.
      autoResendUnfulfilledCommands: false,
    });
    this.sub = new Redis({ ...options, maxRetriesPerRequest: null });
    for (const [name, client] of [
      ["pub", this.pub],
      ["sub", this.sub],
    ] as const) {
      // The subscriber has no command limit, so a cache that accepts and never answers would hold its handshake forever.
      let handshake: NodeJS.Timeout | undefined;
      client.on("connect", () => {
        clearTimeout(handshake);
        handshake = setTimeout(() => {
          if (client.status === "connect") client.disconnect(true);
        }, COMMAND_TIMEOUT_MS);
        handshake.unref();
      });
      client.on("close", () => clearTimeout(handshake));
      client.on("ready", () => {
        clearTimeout(handshake);
        if (this.connected.has(client)) return;
        this.connected.add(client);
        this.log.info("redis connected", {
          client: name,
          elapsed_ms: this.now() - this.began,
        });
      });
      client.on("error", (err: Error) => {
        // A cold start loses its first connects for a minute or more: that is not an error until the budget is spent.
        if (
          isNetworkError(err) &&
          !this.connected.has(client) &&
          this.now() - this.began < NETWORK_BUDGET_MS
        ) {
          this.log.info("redis connecting", {
            client: name,
            reason: err.message,
          });
          return;
        }
        this.log.warn("redis error", { error: err.message });
      });
    }
    this.sub.on("message", (channel: string, payload: string) => {
      for (const l of this.listeners.get(channel) ?? []) {
        try {
          l(payload);
        } catch (err) {
          this.log.error("listener failed", {
            error: String(err),
            errorKind: "ListenerError",
          });
        }
      }
    });
  }

  private async command<T>(sent: Promise<T>): Promise<T> {
    try {
      const reply = await sent;
      this.answered(true);
      return reply;
    } catch (err) {
      const replied = (err as Error).name === "ReplyError";
      this.answered(replied);
      if (!replied) this.reopen(this.pub);
      throw err;
    }
  }

  /** One line a minute while commands get no answer, and one when they do again; never the client's own error text. */
  private answered(ok: boolean) {
    const now = this.now();
    if (ok) {
      if (this.downSince !== undefined && this.announced)
        this.log.info("cache_available", {
          event: "cache_available",
          downSeconds: Math.round((now - this.downSince) / 1000),
        });
      this.downSince = undefined;
      this.announced = false;
      return;
    }
    this.downSince ??= now;
    if (this.lastDownLog !== undefined && now - this.lastDownLog < 60_000)
      return;
    this.lastDownLog = now;
    this.announced = true;
    this.log.error("cache_unavailable", {
      event: "cache_unavailable",
      reason: "no_answer",
      errorKind: "CacheUnavailable",
    });
  }

  /** A connection whose other end is gone looks open until TCP gives up, many minutes later: open a new one. */
  private reopen(client: Redis) {
    const now = this.now();
    if (
      client.status !== "ready" ||
      now - (this.reopened.get(client) ?? -Infinity) < COMMAND_TIMEOUT_MS
    )
      return;
    this.reopened.set(client, now);
    client.disconnect(true);
  }

  /**
   * The subscriber sends nothing by itself, so only a ping tells a quiet channel from a dead connection. With nobody connected it is also
   * the only thing that notices a lost cache: a ping sent while reconnecting waits, so a short drop is not reported.
   */
  private async beat() {
    try {
      await within(COMMAND_TIMEOUT_MS, this.sub.ping());
      this.answered(true);
    } catch {
      if (this.stopping.signal.aborted) return;
      this.answered(false);
      this.reopen(this.sub);
    }
  }

  private now(): number {
    return (this.opts.now ?? Date.now)();
  }

  /** Waits for the network to answer, then connects both clients; ioredis retries a lost connect. Never rejects. */
  async start(): Promise<void> {
    await waitForNetwork(
      { host: this.cfg.host, port: this.cfg.port },
      {
        log: this.log,
        probe: this.opts.probe,
        sleep: this.opts.sleep,
        now: this.opts.now,
        signal: this.stopping.signal,
      },
    );
    if (this.stopping.signal.aborted) return;
    for (const client of [this.pub, this.sub]) {
      // Rejects on the first lost connect while ioredis goes on retrying; the error event has logged it.
      client.connect().catch(() => undefined);
    }
    this.heartbeat = setInterval(
      () => void this.beat(),
      this.opts.heartbeatMs ?? HEARTBEAT_MS,
    );
    this.heartbeat.unref();
  }

  async subscribe(channel: string, listener: Listener) {
    let set = this.listeners.get(channel);
    if (!set) {
      set = new Set();
      this.listeners.set(channel, set);
      this.opening.set(
        set,
        within(COMMAND_TIMEOUT_MS, this.sub.subscribe(channel)),
      );
    }
    set.add(listener);
    try {
      // Whoever asks while the channel is still being opened waits for the same answer.
      await this.opening.get(set);
    } catch (err) {
      // Left in place, the next caller would think the channel is listened to.
      if (this.listeners.get(channel) === set) {
        this.listeners.delete(channel);
        this.sub.unsubscribe(channel).catch(() => undefined);
        this.answered(false);
        this.reopen(this.sub);
      }
      throw err;
    }
    return () => {
      const current = this.listeners.get(channel);
      if (!current) return;
      current.delete(listener);
      if (current.size === 0) {
        this.listeners.delete(channel);
        this.sub.unsubscribe(channel).catch(() => undefined);
      }
    };
  }

  async publish(channel: string, payload: string) {
    await this.command(this.pub.publish(channel, payload));
  }

  async claimTicket(jti: string, ttlSeconds: number) {
    const reply = await this.command(
      this.pub.set(
        `${this.prefix}:rt:jti:${jti}`,
        "1",
        "EX",
        Math.max(1, Math.ceil(ttlSeconds)),
        "NX",
      ),
    );
    return reply === "OK";
  }

  ready() {
    return this.pub.status === "ready" && this.sub.status === "ready";
  }

  async close() {
    this.stopping.abort();
    clearInterval(this.heartbeat);
    // A quit behind a waiting ping is never answered while the cache is gone.
    await Promise.allSettled(
      [this.pub, this.sub].map((c) => within(COMMAND_TIMEOUT_MS, c.quit())),
    );
    for (const c of [this.pub, this.sub]) c.disconnect();
  }
}
