import { Redis } from "ioredis";
import type { Config } from "./config";
import type { Logger } from "./log";
import {
  backoffMs,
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

export interface BusOptions {
  probe?: Probe;
  sleep?: (ms: number) => Promise<void>;
  now?: () => number;
}

export class RedisBus implements Bus {
  private readonly pub: Redis;
  private readonly sub: Redis;
  private readonly listeners = new Map<string, Set<Listener>>();
  private readonly prefix: string;
  private readonly began: number;
  private readonly connected = new Set<Redis>();
  private readonly stopping = new AbortController();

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
    this.pub = new Redis(options);
    this.sub = new Redis({ ...options, maxRetriesPerRequest: null });
    for (const [name, client] of [
      ["pub", this.pub],
      ["sub", this.sub],
    ] as const) {
      client.on("ready", () => {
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
    this.stopping.abort();
    await Promise.allSettled([this.pub.quit(), this.sub.quit()]);
  }
}
