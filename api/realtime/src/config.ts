export interface Config {
  port: number;
  /** kid -> raw 32-byte Ed25519 public key (rotation keeps several). */
  ticketPublicKeys: Map<string, Buffer>;
  redis: {
    host: string;
    port: number;
    username: string;
    password: string;
    tls: boolean;
    db: number;
    keyPrefix: string;
  };
  /** Browser origins allowed to open a socket; a request with no Origin (the app) passes. */
  allowedOrigins: string[];
  /** api/common's base URL, asked who may see a typing frame; empty turns typing off. */
  commonUrl: string;
  /** A fixed bearer for common's internal routes where there is no metadata server (local runs). */
  commonBearer: string;
  onCloudRun: boolean;
  maxConnections: number;
  maxSocketsPerAccount: number;
  maxRoomsPerSocket: number;
  /** A socket lives at most this long; the client reconnects with a new ticket. */
  socketMaxSeconds: number;
  maxFrameBytes: number;
  /** Granted live rooms are checked with common again this often. */
  roomRecheckSeconds: number;
  framesPerSecond: number;
  /** A ping goes to every socket this often; one that never answered the last is dropped. */
  heartbeatMs: number;
}

/** WS_TICKET_PUBLIC_KEYS="kid1:<base64url raw key>,kid2:<…>". */
export const parsePublicKeys = (raw: string): Map<string, Buffer> => {
  const keys = new Map<string, Buffer>();
  for (const entry of raw.split(",")) {
    const trimmed = entry.trim();
    if (!trimmed) continue;
    const [kid, key] = trimmed.split(":");
    const bytes = key ? Buffer.from(key, "base64url") : Buffer.alloc(0);
    if (!kid || bytes.length !== 32) {
      throw new Error(
        `WS_TICKET_PUBLIC_KEYS: entry "${kid ?? ""}" must be kid:<32-byte base64url Ed25519 key>`,
      );
    }
    keys.set(kid, bytes);
  }
  return keys;
};

const positive = (
  env: NodeJS.ProcessEnv,
  name: string,
  fallback: number,
): number => {
  const raw = (env[name] ?? "").trim();
  if (raw === "") return fallback;
  const n = Number(raw);
  if (!Number.isInteger(n) || n <= 0) {
    throw new Error(`${name} must be a positive integer`);
  }
  return n;
};

const list = (raw: string | undefined): string[] =>
  (raw ?? "")
    .split(",")
    .map((s) => s.trim().replace(/\/+$/, ""))
    .filter(Boolean);

export const loadConfig = (env: NodeJS.ProcessEnv = process.env): Config => {
  const missing: string[] = [];
  const need = (name: string): string => {
    const v = (env[name] ?? "").trim();
    if (!v) missing.push(name);
    return v;
  };
  const keys = need("WS_TICKET_PUBLIC_KEYS");
  const redisHost = need("REDIS_HOST");
  if (missing.length > 0) {
    throw new Error(`Missing environment: ${missing.join(", ")}`);
  }
  const maxSeconds = positive(env, "SOCKET_MAX_SECONDS", 55 * 60);
  return {
    port: positive(env, "PORT", 8086),
    ticketPublicKeys: parsePublicKeys(keys),
    redis: {
      host: redisHost,
      port: positive(env, "REDIS_PORT", 6379),
      username: env.REDIS_USERNAME ?? "",
      password: env.REDIS_PASSWORD ?? "",
      tls: env.REDIS_TLS === "true",
      db: Number(env.REDIS_DB ?? 0) || 0,
      keyPrefix: (env.REDIS_KEY_PREFIX ?? "apparule").replace(/^:+|:+$/g, ""),
    },
    allowedOrigins: list(env.ALLOWED_ORIGINS),
    commonUrl: (env.COMMON_URL ?? "").trim().replace(/\/+$/, ""),
    commonBearer: (env.COMMON_BEARER ?? "").trim(),
    onCloudRun: (env.K_SERVICE ?? "") !== "",
    maxConnections: positive(env, "MAX_CONNECTIONS", 1000),
    maxSocketsPerAccount: positive(env, "MAX_SOCKETS_PER_ACCOUNT", 5),
    maxRoomsPerSocket: positive(env, "MAX_ROOMS_PER_SOCKET", 5),
    socketMaxSeconds: Math.min(maxSeconds, 55 * 60),
    maxFrameBytes: positive(env, "MAX_FRAME_BYTES", 1024),
    roomRecheckSeconds: positive(env, "ROOM_RECHECK_SECONDS", 45),
    framesPerSecond: positive(env, "FRAMES_PER_SECOND", 4),
    heartbeatMs: positive(env, "HEARTBEAT_MS", 25_000),
  };
};
