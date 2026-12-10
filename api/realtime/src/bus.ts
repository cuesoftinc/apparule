import { Redis } from "ioredis";
import type { Config } from "./config";
import type { Logger } from "./log";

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

export class RedisBus implements Bus {
  private readonly pub: Redis;
  private readonly sub: Redis;
  private readonly listeners = new Map<string, Set<Listener>>();
  private readonly prefix: string;

  constructor(
    cfg: Config["redis"],
    private readonly log: Logger,
  ) {
    this.prefix = cfg.keyPrefix;
    const options = {
      host: cfg.host,
      port: cfg.port,
      username: cfg.username || undefined,
      password: cfg.password || undefined,
      db: cfg.db,
      tls: cfg.tls ? { minVersion: "TLSv1.2" as const } : undefined,
      connectTimeout: 5_000,
      maxRetriesPerRequest: 2,
      retryStrategy: (n: number) => Math.min(n * 200, 5_000),
    };
    this.pub = new Redis(options);
    this.sub = new Redis({ ...options, maxRetriesPerRequest: null });
    for (const client of [this.pub, this.sub]) {
      client.on("error", (err: Error) =>
        this.log.warn("redis error", { error: err.message }),
      );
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

  async subscribe(channel: string, listener: Listener) {
    let set = this.listeners.get(channel);
    if (!set) {
      set = new Set();
      this.listeners.set(channel, set);
      await this.sub.subscribe(channel);
    }
    set.add(listener);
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
    await this.pub.publish(channel, payload);
  }

  async claimTicket(jti: string, ttlSeconds: number) {
    const reply = await this.pub.set(
      `${this.prefix}:rt:jti:${jti}`,
      "1",
      "EX",
      Math.max(1, Math.ceil(ttlSeconds)),
      "NX",
    );
    return reply === "OK";
  }

  ready() {
    return this.pub.status === "ready" && this.sub.status === "ready";
  }

  async close() {
    await Promise.allSettled([this.pub.quit(), this.sub.quit()]);
  }
}
