/**
 * Typed environment config (CueLABS standard: fail fast). Names follow
 * docs/system-design.md §10.3. Nothing else in the service reads
 * process.env.
 */

export interface Config {
  port: number;
  corsOrigins: string[];
  /**
   * Which bus carries the upload events (BUS_DRIVER, default kafka). Only the
   * chosen driver's settings are read: a Pub/Sub deployment needs no KAFKA_*.
   */
  bus: {
    driver: "kafka" | "pubsub";
    /** PUBSUB_PROJECT, else GOOGLE_CLOUD_PROJECT; empty on kafka. */
    project: string;
    /** PUBSUB_TOPIC_PREFIX: topics are <prefix>-uploads and so on. */
    topicPrefix: string;
  };
  /** Empty brokers on pubsub: no Kafka client is built. */
  kafka: {
    brokers: string[];
    username: string;
    password: string;
    sslCa: string;
  };
  storage: {
    driver: "gcs" | "s3";
    bucket: string;
    /** e.g. apparule/stg — every key starts with it. */
    prefix: string;
    endpoint: string;
    accessKey: string;
    secretKey: string;
    useSsl: boolean;
  };
  /** kid -> raw 32-byte Ed25519 public key (S-15; rotation keeps several). */
  ticketPublicKeys: Map<string, Buffer>;
  /** JSON Schemas copied from api/common/contract. */
  contractDir: string;
  /**
   * api/common's base URL, settled after each upload event (scale to zero,
   * shared-messaging.md). Empty where common always runs, and on pubsub, where
   * a push subscription delivers the event to common.
   */
  wakeCommonUrl: string;
  /** True on Cloud Run: calls to common and moderation carry this service's ID token. */
  onCloudRun: boolean;
  /**
   * Which parts of uploading this deployment runs (the same switches api/common
   * reports at GET /api/v1/capabilities). Without api/moderation nothing is
   * stored, measurement photos included: the gate never fails open.
   */
  capabilities: {
    /** Photos for posts, thread attachments, stories, ads, covers and measurements (needs the gate). */
    uploadsImages: boolean;
    /** Clips: the gate and the sandbox that re-encodes them. */
    uploadsVideo: boolean;
  };
  /** The upload gate (ruling C25): api/moderation, asked before anything is stored. */
  moderation: {
    /** Empty where api/moderation is not deployed: see capabilities. */
    url: string;
    /** Past this a photo check fails closed (503); never an allow. */
    timeoutMs: number;
    /**
     * Same, for a request that carries a video: it must outlast everything the
     * gate may spend on one request (its CLASSIFY_QUEUE_SECONDS wait plus its
     * REQUEST_DEADLINE_SECONDS, 8 + 90 s by default), so a valid long clip is
     * never cut off while the gate is still working on it.
     */
    videoTimeoutMs: number;
    /**
     * How long an upload may wait for a gate that is starting (it scales to
     * zero; a cold start takes one to two minutes), counted from its turn at
     * the gate and never less than the photo or video timeout. It stays under
     * the service's request timeout (180 s) with the re-encode and the store.
     */
    startWaitMs: number;
    /** How long the copies of an "unsure" upload wait in review/ for an appeal. */
    reviewRetentionHours: number;
    /**
     * The upload pause (flows/upload-gate.md section 9): this many refusals
     * within an hour pause an account's uploads for `refusalPauseMinutes` from
     * the latest. The same values as api/common's RefusalsPerHour and
     * RefusalPause.
     */
    refusalsPerHour: number;
    refusalPauseMinutes: number;
  };
  /** Clips (story, Reel, ad creative): what the re-encoder lets through. */
  video: {
    /** The longest clip accepted (ruling C64: 20 s); a story is held to 15 s as well. */
    maxSeconds: number;
  };
}

export const CONFIG = Symbol("CONFIG");

const required = (
  env: NodeJS.ProcessEnv,
  name: string,
  missing: string[],
): string => {
  const value = env[name]?.trim() ?? "";
  if (!value) missing.push(name);
  return value;
};

const positive = (
  env: NodeJS.ProcessEnv,
  name: string,
  fallback: number,
): number => {
  const raw = env[name]?.trim();
  if (!raw) return fallback;
  const value = Number(raw);
  if (!Number.isFinite(value) || value <= 0)
    throw new Error(`${name} must be a positive number`);
  return value;
};

/** UPLOAD_TICKET_PUBLIC_KEYS="kid1:<base64url raw key>,kid2:<…>". */
export const parsePublicKeys = (raw: string): Map<string, Buffer> => {
  const keys = new Map<string, Buffer>();
  for (const entry of raw
    .split(",")
    .map((e) => e.trim())
    .filter(Boolean)) {
    const [kid, encoded] = entry.split(":");
    const key = Buffer.from(encoded ?? "", "base64url");
    if (!kid || key.length !== 32) {
      throw new Error(
        `UPLOAD_TICKET_PUBLIC_KEYS: entry "${kid ?? ""}" must be kid:<32-byte base64url Ed25519 key>`,
      );
    }
    keys.set(kid, key);
  }
  return keys;
};

const BUS_DRIVERS = ["kafka", "pubsub"] as const;
const DEFAULT_TOPIC_PREFIX = "apparule";
/** A Pub/Sub topic id starts with a letter and holds letters, digits and -_.~+% (we add "-uploads"). */
const TOPIC_PREFIX = /^[A-Za-z][A-Za-z0-9_.~+%-]{2,200}$/;

/** Reads the chosen bus driver's settings only; unknown drivers and missing settings go to `missing`. */
const loadBus = (env: NodeJS.ProcessEnv, missing: string[]): Config["bus"] => {
  const name = env.BUS_DRIVER?.trim() || "kafka";
  const driver = BUS_DRIVERS.find((d) => d === name);
  if (!driver) {
    missing.push(`BUS_DRIVER (${BUS_DRIVERS.join("|")}), got "${name}"`);
    return { driver: "kafka", project: "", topicPrefix: DEFAULT_TOPIC_PREFIX };
  }
  if (driver === "kafka") {
    return { driver, project: "", topicPrefix: DEFAULT_TOPIC_PREFIX };
  }
  const project =
    env.PUBSUB_PROJECT?.trim() || env.GOOGLE_CLOUD_PROJECT?.trim() || "";
  if (!project) missing.push("PUBSUB_PROJECT (or GOOGLE_CLOUD_PROJECT)");
  const topicPrefix = env.PUBSUB_TOPIC_PREFIX?.trim() || DEFAULT_TOPIC_PREFIX;
  if (!TOPIC_PREFIX.test(topicPrefix))
    missing.push(
      `PUBSUB_TOPIC_PREFIX ("${topicPrefix}" is not a valid topic id prefix)`,
    );
  return { driver, project, topicPrefix };
};

export const loadConfig = (env: NodeJS.ProcessEnv = process.env): Config => {
  const missing: string[] = [];
  const bus = loadBus(env, missing);
  const onKafka = bus.driver === "kafka";
  const brokers = onKafka ? required(env, "KAFKA_BROKERS", missing) : "";
  const bucket = required(env, "STORAGE_BUCKET", missing);
  const prefix = required(env, "STORAGE_PREFIX", missing);
  const keys = required(env, "UPLOAD_TICKET_PUBLIC_KEYS", missing);
  const moderationUrl = (env.MODERATION_URL ?? "").trim();
  const driver = (
    env.STORAGE_DRIVER ?? "gcs"
  ).trim() as Config["storage"]["driver"];
  if (driver !== "gcs" && driver !== "s3")
    missing.push("STORAGE_DRIVER (gcs|s3)");
  if (driver === "s3") required(env, "STORAGE_ENDPOINT", missing);
  const timeoutMs = positive(env, "MODERATION_TIMEOUT_MS", 10_000);
  const videoTimeoutMs = positive(env, "MODERATION_VIDEO_TIMEOUT_MS", 105_000);
  if (videoTimeoutMs < timeoutMs)
    missing.push(
      "MODERATION_VIDEO_TIMEOUT_MS (not below MODERATION_TIMEOUT_MS)",
    );
  const startWaitMs = positive(env, "MODERATION_START_WAIT_MS", 100_000);
  if (missing.length) {
    throw new Error(`missing or invalid configuration: ${missing.join(", ")}`);
  }

  return {
    port: Number(env.PORT ?? 8082),
    corsOrigins: (env.CORS_ORIGINS ?? "http://localhost:3000")
      .split(",")
      .map((o) => o.trim())
      .filter(Boolean),
    bus,
    kafka: {
      brokers: brokers
        .split(",")
        .map((b) => b.trim())
        .filter(Boolean),
      username: onKafka ? (env.KAFKA_USERNAME ?? "") : "",
      password: onKafka ? (env.KAFKA_PASSWORD ?? "") : "",
      sslCa: onKafka ? (env.KAFKA_SSL_CA ?? "") : "",
    },
    storage: {
      driver,
      bucket,
      prefix: prefix.replace(/\/+$/, ""),
      endpoint: env.STORAGE_ENDPOINT ?? "",
      accessKey: env.STORAGE_ACCESS_KEY ?? "",
      secretKey: env.STORAGE_SECRET_KEY ?? "",
      useSsl: (env.STORAGE_USE_SSL ?? "true") !== "false",
    },
    ticketPublicKeys: parsePublicKeys(keys),
    contractDir: env.CONTRACT_DIR ?? "contract",
    wakeCommonUrl: onKafka ? (env.WAKE_COMMON_URL ?? "").trim() : "",
    onCloudRun: (env.K_SERVICE ?? "") !== "",
    capabilities: {
      uploadsImages: moderationUrl !== "",
      uploadsVideo:
        moderationUrl !== "" &&
        (env.VIDEO_UPLOADS_ENABLED ?? "").trim().toLowerCase() !== "false",
    },
    moderation: {
      url: moderationUrl.replace(/\/+$/, ""),
      timeoutMs,
      videoTimeoutMs,
      startWaitMs,
      reviewRetentionHours: positive(env, "REVIEW_RETENTION_HOURS", 168),
      refusalsPerHour: positive(env, "REFUSALS_PER_HOUR", 5),
      refusalPauseMinutes: positive(env, "REFUSAL_PAUSE_MINUTES", 60),
    },
    video: {
      maxSeconds: positive(env, "VIDEO_MAX_SECONDS", 20),
    },
  };
};
