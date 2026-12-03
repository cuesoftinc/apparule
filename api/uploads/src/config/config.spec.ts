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
      reviewRetentionHours: 168,
    });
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
