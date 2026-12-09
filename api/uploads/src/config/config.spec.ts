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
      refusalsPerHour: 5,
      refusalPauseMinutes: 60,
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

  it("starts without a moderation URL and then takes no upload that needs the gate", () => {
    const config = loadConfig({ ...base, MODERATION_URL: "" });
    expect(config.moderation.url).toBe("");
    expect(config.capabilities).toEqual({
      uploadsImages: false,
      uploadsVideo: false,
    });
  });

  it("takes photos and clips when the gate is there", () => {
    expect(loadConfig(base).capabilities).toEqual({
      uploadsImages: true,
      uploadsVideo: true,
    });
  });

  it("turns clips off alone with VIDEO_UPLOADS_ENABLED=false", () => {
    for (const value of ["false", "FALSE", " False "]) {
      expect(
        loadConfig({ ...base, VIDEO_UPLOADS_ENABLED: value }).capabilities,
      ).toEqual({ uploadsImages: true, uploadsVideo: false });
    }
    expect(
      loadConfig({ ...base, VIDEO_UPLOADS_ENABLED: "true" }).capabilities,
    ).toEqual({ uploadsImages: true, uploadsVideo: true });
  });

  it("keeps clips off without the gate even when VIDEO_UPLOADS_ENABLED is true", () => {
    expect(
      loadConfig({
        ...base,
        MODERATION_URL: " ",
        VIDEO_UPLOADS_ENABLED: "true",
      }).capabilities,
    ).toEqual({ uploadsImages: false, uploadsVideo: false });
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
