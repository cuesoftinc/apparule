import { loadConfig } from "./config";

const base: NodeJS.ProcessEnv = {
  KAFKA_BROKERS: "k:9092",
  STORAGE_BUCKET: "b",
  STORAGE_PREFIX: "apparule/test/",
  STORAGE_DRIVER: "s3",
  STORAGE_ENDPOINT: "s:8333",
  UPLOAD_TICKET_PUBLIC_KEYS: `k1:${Buffer.alloc(32, 1).toString("base64url")}`,
  MODERATION_URL: "http://moderation:8084/",
};

describe("loadConfig: the upload gate", () => {
  it("takes the moderation URL and defaults the timeout and review retention", () => {
    expect(loadConfig(base).moderation).toEqual({
      url: "http://moderation:8084",
      timeoutMs: 10_000,
      videoTimeoutMs: 105_000,
      reviewRetentionHours: 168,
    });
  });

  it("limits a clip to 20 s unless VIDEO_MAX_SECONDS says otherwise", () => {
    expect(loadConfig(base).video).toEqual({ maxSeconds: 20 });
    expect(
      loadConfig({ ...base, VIDEO_MAX_SECONDS: "12" }).video.maxSeconds,
    ).toBe(12);
  });

  it("gives a video request longer than the gate's own deadline (8 s queue plus 90 s)", () => {
    expect(loadConfig(base).moderation.videoTimeoutMs).toBeGreaterThan(
      (8 + 90) * 1000,
    );
  });

  it("reads the video timeout, rejects nonsense and a video wait shorter than a photo's", () => {
    expect(
      loadConfig({ ...base, MODERATION_VIDEO_TIMEOUT_MS: "120000" }).moderation
        .videoTimeoutMs,
    ).toBe(120_000);
    expect(() =>
      loadConfig({ ...base, MODERATION_VIDEO_TIMEOUT_MS: "0" }),
    ).toThrow(/MODERATION_VIDEO_TIMEOUT_MS/);
    expect(() =>
      loadConfig({
        ...base,
        MODERATION_TIMEOUT_MS: "20000",
        MODERATION_VIDEO_TIMEOUT_MS: "10000",
      }),
    ).toThrow(/MODERATION_VIDEO_TIMEOUT_MS/);
  });

  it("fails fast without a moderation URL: the gate cannot be left off by omission", () => {
    expect(() => loadConfig({ ...base, MODERATION_URL: "" })).toThrow(
      /MODERATION_URL/,
    );
  });

  it("reads the timeout and retention, and rejects nonsense", () => {
    expect(
      loadConfig({
        ...base,
        MODERATION_TIMEOUT_MS: "2500",
        REVIEW_RETENTION_HOURS: "72",
      }).moderation,
    ).toMatchObject({ timeoutMs: 2500, reviewRetentionHours: 72 });
    expect(() => loadConfig({ ...base, MODERATION_TIMEOUT_MS: "0" })).toThrow(
      /MODERATION_TIMEOUT_MS/,
    );
    expect(() =>
      loadConfig({ ...base, REVIEW_RETENTION_HOURS: "soon" }),
    ).toThrow(/REVIEW_RETENTION_HOURS/);
  });
});
