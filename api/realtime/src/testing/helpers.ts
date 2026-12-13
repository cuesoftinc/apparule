import {
  generateKeyPairSync,
  randomUUID,
  sign,
  type KeyObject,
} from "node:crypto";
import type { Bus, Listener } from "../bus";
import type { Config } from "../config";

/** In-process stand-in for Redis pub/sub and the ticket key. */
export class MemoryBus implements Bus {
  readonly channels = new Map<string, Set<Listener>>();
  readonly seen = new Set<string>();
  published: { channel: string; payload: string }[] = [];
  up = true;
  failClaims = false;
  /** Holds each ticket claim and each subscribe for this long, to open a window for races. */
  claimDelayMs = 0;
  subscribeGate: Promise<void> | null = null;

  async subscribe(channel: string, listener: Listener) {
    if (this.subscribeGate) await this.subscribeGate;
    const set = this.channels.get(channel) ?? new Set<Listener>();
    this.channels.set(channel, set);
    set.add(listener);
    return () => {
      set.delete(listener);
      if (set.size === 0) this.channels.delete(channel);
    };
  }

  async publish(channel: string, payload: string) {
    this.published.push({ channel, payload });
    for (const l of [...(this.channels.get(channel) ?? [])]) l(payload);
  }

  async claimTicket(jti: string) {
    if (this.claimDelayMs) {
      await new Promise((r) => setTimeout(r, this.claimDelayMs));
    }
    if (this.failClaims) throw new Error("redis down");
    if (this.seen.has(jti)) return false;
    this.seen.add(jti);
    return true;
  }

  ready() {
    return this.up;
  }
  async close() {}
}

export const keyPair = () => {
  const { privateKey, publicKey } = generateKeyPairSync("ed25519");
  const x = publicKey.export({ format: "jwk" }).x as string;
  return { privateKey, raw: Buffer.from(x, "base64url") };
};

export const mintTicket = (
  privateKey: KeyObject,
  claims: Partial<{
    kid: string;
    jti: string;
    account_id: string;
    exp: number;
  }> = {},
  prefix = "ws1",
) => {
  const now = Math.floor(Date.now() / 1000);
  const body = {
    kid: "k1",
    jti: randomUUID(),
    account_id: randomUUID(),
    iat: now,
    exp: now + 60,
    ...claims,
  };
  const head = `${prefix}.${Buffer.from(JSON.stringify(body)).toString("base64url")}`;
  return {
    ticket: `${head}.${sign(null, Buffer.from(head), privateKey).toString("base64url")}`,
    claims: body,
  };
};

export const testConfig = (
  raw: Buffer,
  over: Partial<Config> = {},
): Config => ({
  port: 0,
  ticketPublicKeys: new Map([["k1", raw]]),
  redis: {
    host: "x",
    port: 6379,
    username: "",
    password: "",
    tls: false,
    db: 0,
    keyPrefix: "apparule",
  },
  allowedOrigins: ["https://apparule.test"],
  commonUrl: "",
  commonBearer: "",
  onCloudRun: false,
  maxConnections: 100,
  maxSocketsPerAccount: 2,
  maxRoomsPerSocket: 2,
  socketMaxSeconds: 3300,
  maxFrameBytes: 1024,
  roomRecheckSeconds: 45,
  framesPerSecond: 4,
  heartbeatMs: 25_000,
  ...over,
});
