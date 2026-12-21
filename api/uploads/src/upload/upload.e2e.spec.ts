import { createHash, randomUUID } from "node:crypto";
import { join } from "node:path";
import type { INestApplication } from "@nestjs/common";
import { Test } from "@nestjs/testing";
import sharp from "sharp";
import request from "supertest";
import { AppModule } from "../app.module";
import { CONFIG, type Config } from "../config/config";
import { ContractService } from "../contract/contract.service";
import { ApiError } from "../errors/api-error";
import { ErrorFilter } from "../errors/error.filter";
import { BUS_PRODUCER } from "../kafka/bus-producer";
import { ModerationClient } from "../moderation/moderation.client";
import type { GateKind, GateOutcome, Verdict } from "../moderation/verdict";
import { StorageService, type StoredObject } from "../storage/storage.service";
import { ACCOUNT_ID, makeSigner, SESSION_ID } from "../testing/tickets";
import { normaliseVideo } from "../video/normalise-video";

jest.mock("../video/normalise-video", () => ({
  ...jest.requireActual("../video/normalise-video"),
  normaliseVideo: jest.fn(),
}));

const signer = makeSigner("k1");
const CONTRACT_DIR =
  process.env.CONTRACT_DIR ??
  join(__dirname, "..", "..", "..", "common", "contract");
const POST_ID = "0d1e2f3a-4b5c-4d6e-8f70-81a2b3c4d5e6";

interface Sent {
  account_id: string;
  poses: Record<string, { width: number; height: number }>;
  images: unknown[];
  video?: {
    object: { key: string; content_type: string };
    width: number;
    height: number;
    duration_ms: number;
    poster: { key: string };
  };
}

const config: Config = {
  port: 0,
  corsOrigins: ["http://localhost:3000"],
  bus: { driver: "kafka", project: "", topicPrefix: "apparule" },
  kafka: { brokers: ["unused:9092"], username: "", password: "", sslCa: "" },
  storage: {
    driver: "s3",
    bucket: "b",
    prefix: "apparule/test",
    endpoint: "unused",
    accessKey: "",
    secretKey: "",
    useSsl: false,
  },
  ticketPublicKeys: new Map([["k1", signer.publicKey]]),
  contractDir: CONTRACT_DIR,
  wakeCommonUrl: "",
  onCloudRun: false,
  capabilities: { uploadsImages: true, uploadsVideo: true },
  moderation: {
    url: "http://moderation.test",
    timeoutMs: 1000,
    videoTimeoutMs: 105_000,
    startWaitMs: 0,
    reviewRetentionHours: 168,
    // The suite's refusals all come from one account: they never pause it.
    refusalsPerHour: 1000,
    refusalPauseMinutes: 60,
  },
  video: { maxSeconds: 20 },
};

const MESSAGES: Record<string, string> = {
  refused_not_fashion: "This doesn't look like a fashion photo.",
  refused_unsure: "We couldn't tell if this is a fashion photo.",
  refused_unsafe: "This photo can't be shared on Apparule.",
};

/** What api/moderation would answer: `outcome` for the image at `index`, allowed for the rest. */
const verdictOf = (
  outcome: GateOutcome,
  kind: GateKind,
  count: number,
  index = 0,
): Verdict => ({
  decision_id: randomUUID(),
  outcome,
  reason: {
    allowed: null,
    refused_not_fashion: "not_fashion",
    refused_unsure: "unsure",
    refused_unsafe: "nudity_sexual",
  }[outcome],
  message: MESSAGES[outcome] ?? null,
  gate_kind: kind,
  checks: kind === "post" ? ["fashion", "safety"] : ["safety"],
  model_version: "fake-1",
  policy_version: "gate-test",
  index: outcome === "allowed" ? null : index,
  items: Array.from({ length: count }, (_, i) => ({
    index: i,
    media: "image" as const,
    frames: 1,
    outcome: i === index ? outcome : "allowed",
    fashion_score: kind === "post" ? 0.5 : null,
    unsafe_scores: { nudity_sexual: 0, gore_violence: 0, hate_symbols: 0 },
  })),
});

/** A small JPEG carrying EXIF (camera make and a GPS-bearing IFD). */
const photo = (width = 600, height = 900) =>
  sharp({ create: { width, height, channels: 3, background: "#8a7" } })
    .withExif({
      IFD0: { Make: "TestCam", Model: "X1" },
      IFD3: { GPSLatitudeRef: "N", GPSLatitude: "6/1 27/1 0/1" },
    })
    .jpeg()
    .toBuffer();

describe("POST /api/v1/uploads", () => {
  let app: INestApplication;
  const stored: Array<{
    key: string;
    data: Buffer;
    contentType: string;
    cacheControl?: string;
    meta?: Record<string, string>;
  }> = [];
  const sent: Array<{ topic: string; key: string; data: Sent }> = [];
  let failKafka = false;
  let failStorageUnder: string | null = null;
  const asked: Array<{ kind: GateKind; files: number }> = [];
  // What the gate answers next, and whether it is reachable at all.
  let gate: { outcome: GateOutcome; index: number; down: boolean } = {
    outcome: "allowed",
    index: 0,
    down: false,
  };

  beforeAll(async () => {
    const contract = new ContractService(config);
    const moduleRef = await Test.createTestingModule({ imports: [AppModule] })
      .overrideProvider(CONFIG)
      .useValue(config)
      .overrideProvider(StorageService)
      .useValue({
        tmpKey: (
          kind: string,
          target: string,
          ticket: string,
          name: string,
          extension = "jpg",
        ) =>
          `apparule/test/tmp/${kind}/${target}/${ticket}/${name}.${extension}`,
        reviewKey: (
          kind: string,
          target: string,
          decision: string,
          index: number,
          extension = "jpg",
        ) =>
          `apparule/test/review/${kind}/${target}/${decision}/${index}.${extension}`,
        store: async (
          key: string,
          data: Buffer,
          contentType: string,
          sha256: string,
          cacheControl?: string,
          meta?: Record<string, string>,
        ): Promise<StoredObject> => {
          if (failStorageUnder && key.includes(failStorageUnder))
            throw new Error("disk full");
          stored.push({ key, data, contentType, cacheControl, meta });
          return {
            bucket: "b",
            key,
            size: data.length,
            content_type: contentType,
            sha256,
          };
        },
        ready: async () => undefined,
      })
      .overrideProvider(BUS_PRODUCER)
      .useValue({
        isReady: true,
        // Validate exactly as the real producer does.
        send: async (
          topic: string,
          key: string,
          data: Record<string, unknown>,
        ) => {
          if (failKafka) throw new Error("broker down");
          contract.validateData(topic, data);
          sent.push({ topic, key, data: data as unknown as Sent });
        },
      })
      .overrideProvider(ModerationClient)
      .useValue({
        // Answers as api/moderation would, and holds itself to the same schema.
        check: async (kind: GateKind, files: Buffer[]) => {
          asked.push({ kind, files: files.length });
          if (gate.down)
            throw new ApiError(503, "service_unavailable", "away", {
              reason: "moderation_unavailable",
              retry_after: 30,
            });
          const verdict = verdictOf(
            gate.outcome,
            kind,
            files.length,
            gate.index,
          );
          contract.validateData("apparule.moderation.verdict", verdict);
          return verdict;
        },
      })
      .compile();
    app = moduleRef.createNestApplication({ bodyParser: false, logger: false });
    app.useGlobalFilters(new ErrorFilter());
    await app.init();
  });

  afterAll(() => app.close());
  beforeEach(() => {
    stored.length = 0;
    sent.length = 0;
    asked.length = 0;
    failKafka = false;
    failStorageUnder = null;
    gate = { outcome: "allowed", index: 0, down: false };
    jest.mocked(normaliseVideo).mockReset();
  });

  it("stores both poses in tmp/ and publishes a valid capture.uploaded", async () => {
    const res = await request(app.getHttpServer())
      .post("/api/v1/uploads")
      .set("Upload-Ticket", signer.issue())
      .attach("image_front", await photo(), "IMG_0001.jpg")
      .attach("image_side", await photo(), "IMG_0002.jpg")
      .expect(202);

    expect(res.body).toEqual({
      target: { kind: "capture", id: SESSION_ID },
      status: "processing",
    });
    expect(stored.map((s) => s.key)).toEqual([
      expect.stringMatching(
        new RegExp(
          `^apparule/test/tmp/capture/${SESSION_ID}/[0-9a-f-]{36}/front\\.jpg$`,
        ),
      ),
      expect.stringMatching(
        new RegExp(
          `^apparule/test/tmp/capture/${SESSION_ID}/[0-9a-f-]{36}/side\\.jpg$`,
        ),
      ),
    ]);
    expect(sent.map((e) => e.topic)).toEqual([
      "apparule.moderation.decided",
      "apparule.capture.uploaded",
    ]);
    expect(sent[1].key).toBe(SESSION_ID);
    expect(sent[1].data.account_id).toBe(ACCOUNT_ID);
    expect(sent[1].data.poses.front).toMatchObject({ width: 600, height: 900 });
  });

  it("strips EXIF and GPS before storing", async () => {
    await request(app.getHttpServer())
      .post("/api/v1/uploads")
      .set("Upload-Ticket", signer.issue())
      .attach("image_front", await photo(), "a.jpg")
      .attach("image_side", await photo(), "b.jpg")
      .expect(202);
    for (const { data } of stored) {
      const meta = await sharp(data).metadata();
      expect(meta.exif).toBeUndefined();
      expect(data.includes(Buffer.from("TestCam"))).toBe(false);
    }
  });

  it("accepts a single-pose retake ticket", async () => {
    await request(app.getHttpServer())
      .post("/api/v1/uploads")
      .set("Upload-Ticket", signer.issue({ poses: ["side"], max_files: 1 }))
      .attach("image_side", await photo(), "retake.jpg")
      .expect(202);
    const capture = sent.find((e) => e.topic === "apparule.capture.uploaded");
    expect(Object.keys(capture?.data.poses ?? {})).toEqual(["side"]);
    expect(asked).toEqual([{ kind: "capture", files: 1 }]);
  });

  it("422s a capture missing a pose its ticket requires", async () => {
    const res = await request(app.getHttpServer())
      .post("/api/v1/uploads")
      .set("Upload-Ticket", signer.issue())
      .attach("image_front", await photo(), "a.jpg")
      .expect(422);
    expect(res.body.error.code).toBe("validation_failed");
    expect(stored).toHaveLength(0);
  });

  it("rejects a pose the retake ticket does not allow", async () => {
    const res = await request(app.getHttpServer())
      .post("/api/v1/uploads")
      .set("Upload-Ticket", signer.issue({ poses: ["side"], max_files: 1 }))
      .attach("image_front", await photo(), "a.jpg")
      .expect(422);
    expect(res.body.error.code).toBe("validation_failed");
  });

  it("publishes post media as media.uploaded", async () => {
    const res = await request(app.getHttpServer())
      .post("/api/v1/uploads")
      .set(
        "Upload-Ticket",
        signer.issue({
          target: { kind: "post_media", id: POST_ID },
          poses: undefined,
          max_files: 10,
        }),
      )
      .attach("images", await photo(), "look-1.jpg")
      .attach("images", await photo(800, 800), "look-2.jpg")
      .expect(202);
    expect(res.body).toEqual({
      target: { kind: "post_media", id: POST_ID },
      status: "received",
      count: 2,
    });
    const media = sent.find((e) => e.topic === "apparule.media.uploaded");
    expect(media?.data.images).toHaveLength(2);
  });

  it("stores a WebP ladder beside each post picture, written before its master", async () => {
    await request(app.getHttpServer())
      .post("/api/v1/uploads")
      .set(
        "Upload-Ticket",
        signer.issue({
          target: { kind: "post_media", id: POST_ID },
          poses: undefined,
          max_files: 10,
        }),
      )
      .attach("images", await photo(1350, 1688), "look.jpg")
      .expect(202);
    const keys = stored.map((s) => s.key.replace(/^.*\//, ""));
    expect(keys).toEqual([
      "0.w320.webp",
      "0.w640.webp",
      "0.w1080.webp",
      "0.jpg",
    ]);
    for (const s of stored) {
      expect(s.cacheControl).toBe("public, max-age=31536000, immutable");
      const meta = await sharp(s.data).metadata();
      expect(meta.exif).toBeUndefined();
      expect(s.data.includes(Buffer.from("TestCam"))).toBe(false);
    }
    const webp = stored.filter((s) => s.key.endsWith(".webp"));
    expect(webp.map((s) => s.contentType)).toEqual(Array(3).fill("image/webp"));
    const widths = await Promise.all(
      webp.map(async (s) => (await sharp(s.data).metadata()).width),
    );
    expect(widths).toEqual([320, 640, 1080]);
    // The master records exactly the copies written before it; the copies
    // carry no such record.
    expect(stored.find((s) => s.key.endsWith("0.jpg"))?.meta).toEqual({
      variants: "320,640,1080",
    });
    expect(webp.every((s) => s.meta === undefined)).toBe(true);
  });

  it("stores a capture's measurement photos alone, with no ladder and no cache header", async () => {
    await request(app.getHttpServer())
      .post("/api/v1/uploads")
      .set("Upload-Ticket", signer.issue())
      .attach("image_front", await photo(1350, 1688), "a.jpg")
      .attach("image_side", await photo(1350, 1688), "b.jpg")
      .expect(202);
    expect(stored.map((s) => s.key.replace(/^.*\//, ""))).toEqual([
      "front.jpg",
      "side.jpg",
    ]);
    expect(stored.every((s) => s.cacheControl === undefined)).toBe(true);
    expect(stored.every((s) => s.meta === undefined)).toBe(true);
  });

  const ticketFor = (kind: string, max_files = 1) =>
    signer.issue({
      target: { kind, id: POST_ID } as never,
      poses: undefined,
      max_files,
      max_bytes: 100 * 1024 * 1024,
    });

  it.each([
    ["story", "post"],
    ["ad_creative", "post"],
    ["event_cover", "post"],
    ["live_cover", "post"],
    ["sketch", "attachment"],
    ["avatar", "avatar"],
  ])(
    "accepts a %s photo, judges it as %s and publishes it as media.uploaded",
    async (kind, gate) => {
      const res = await request(app.getHttpServer())
        .post("/api/v1/uploads")
        .set("Upload-Ticket", ticketFor(kind))
        .attach("images", await photo(), "one.jpg")
        .expect(202);
      expect(res.body).toEqual({
        target: { kind, id: POST_ID },
        status: "received",
        count: 1,
      });
      expect(asked).toEqual([{ kind: gate, files: 1 }]);
      const media = sent.find((e) => e.topic === "apparule.media.uploaded");
      expect(media?.data.images).toHaveLength(1);
      expect(media?.data.video).toBeUndefined();
    },
  );

  it("415s a photo sent on a Reel ticket, which takes only a video", async () => {
    const res = await request(app.getHttpServer())
      .post("/api/v1/uploads")
      .set("Upload-Ticket", ticketFor("reel"))
      .attach("images", await photo(), "one.jpg")
      .expect(415);
    expect(res.body.error.code).toBe("unsupported_type");
    expect(stored).toHaveLength(0);
  });

  const MP4 = Buffer.concat([
    Buffer.from([0, 0, 0, 24]),
    Buffer.from("ftypmp42"),
    Buffer.alloc(40),
  ]);

  const clip = async () => ({
    data: Buffer.from("clip"),
    silent: Buffer.from("clip"),
    poster: await photo(720, 1280),
    seconds: 4.2,
    frames: 126,
  });

  it.each(["story", "reel", "ad_creative"])(
    "re-encodes a %s clip, judges it as a video and publishes media.uploaded with video",
    async (kind) => {
      jest.mocked(normaliseVideo).mockResolvedValueOnce(await clip());
      const res = await request(app.getHttpServer())
        .post("/api/v1/uploads")
        .set("Upload-Ticket", ticketFor(kind))
        .attach("images", MP4, "clip.mp4")
        .expect(202);
      expect(res.body).toEqual({
        target: { kind, id: POST_ID },
        status: "received",
        count: 1,
      });
      expect(asked).toEqual([{ kind: "video", files: 1 }]);
      expect(
        stored.map((s) => [s.key.split("/").pop(), s.contentType]),
      ).toEqual([
        ["0.mp4", "video/mp4"],
        ["poster.jpg", "image/jpeg"],
      ]);
      const media = sent.find((e) => e.topic === "apparule.media.uploaded");
      expect(media?.data.images).toBeUndefined();
      expect(media?.data.video).toMatchObject({
        width: 720,
        height: 1280,
        duration_ms: 4200,
      });
      expect(media?.data.video?.object.key).toMatch(/\/0\.mp4$/);
    },
  );

  it("holds a story clip to 15 s and a Reel clip to 20 s", async () => {
    for (const [kind, seconds] of [
      ["story", 15],
      ["reel", 20],
    ] as const) {
      jest.mocked(normaliseVideo).mockResolvedValueOnce(await clip());
      await request(app.getHttpServer())
        .post("/api/v1/uploads")
        .set("Upload-Ticket", ticketFor(kind))
        .attach("images", MP4, "clip.mp4")
        .expect(202);
      expect(jest.mocked(normaliseVideo).mock.lastCall?.[1]).toMatchObject({
        maxSeconds: seconds,
      });
    }
  });

  it("hands the kept part and the chosen cover to the re-encoder", async () => {
    jest.mocked(normaliseVideo).mockResolvedValueOnce(await clip());
    await request(app.getHttpServer())
      .post("/api/v1/uploads")
      .set("Upload-Ticket", ticketFor("reel"))
      .field("trim_start", "2.5")
      .field("trim_end", "14")
      .field("cover_at", "3.25")
      .attach("images", MP4, "clip.mp4")
      .expect(202);
    expect(jest.mocked(normaliseVideo).mock.lastCall?.[3]).toEqual({
      start: 2.5,
      end: 14,
      cover: 3.25,
    });
  });

  it("judges a chosen cover picture as a photo and stores it as the poster", async () => {
    jest.mocked(normaliseVideo).mockResolvedValueOnce(await clip());
    await request(app.getHttpServer())
      .post("/api/v1/uploads")
      .set("Upload-Ticket", ticketFor("reel"))
      .attach("cover", await photo(300, 400), "cover.jpg")
      .attach("images", MP4, "clip.mp4")
      .expect(202);
    expect(asked).toEqual([
      { kind: "video", files: 1 },
      { kind: "post", files: 1 },
    ]);
    const poster = stored.find((s) => s.key.endsWith("/poster.jpg"));
    expect(await sharp(poster?.data).metadata()).toMatchObject({
      width: 300,
      height: 400,
    });
    const media = sent.find((e) => e.topic === "apparule.media.uploaded");
    expect(media?.data.video).toMatchObject({ width: 720, height: 1280 });
  });

  it("refuses a cover that is not a photo, and a cover with no clip", async () => {
    jest.mocked(normaliseVideo).mockResolvedValueOnce(await clip());
    const notPhoto = await request(app.getHttpServer())
      .post("/api/v1/uploads")
      .set("Upload-Ticket", ticketFor("reel"))
      .attach("cover", Buffer.from("not a photo"), "cover.jpg")
      .attach("images", MP4, "clip.mp4")
      .expect(415);
    expect(notPhoto.body.error.code).toBe("unsupported_type");
    const noClip = await request(app.getHttpServer())
      .post("/api/v1/uploads")
      .set("Upload-Ticket", ticketFor("story"))
      .attach("cover", await photo(300, 400), "cover.jpg")
      .attach("images", await photo(), "a.jpg")
      .expect(422);
    expect(noClip.body.error.code).toBe("validation_failed");
    expect(stored).toHaveLength(0);
  });

  it("hands over no edit when the clip carries none", async () => {
    jest.mocked(normaliseVideo).mockResolvedValueOnce(await clip());
    await request(app.getHttpServer())
      .post("/api/v1/uploads")
      .set("Upload-Ticket", ticketFor("story"))
      .attach("images", MP4, "clip.mp4")
      .expect(202);
    expect(jest.mocked(normaliseVideo).mock.lastCall?.[3]).toEqual({
      start: undefined,
      end: undefined,
      cover: undefined,
    });
  });

  it.each(["abc", "-1", "1e3", "", "99999999"])(
    "refuses the trim value %j before reading the clip",
    async (value) => {
      const res = await request(app.getHttpServer())
        .post("/api/v1/uploads")
        .set("Upload-Ticket", ticketFor("reel"))
        .field("trim_start", value)
        .attach("images", MP4, "clip.mp4")
        .expect(422);
      expect(res.body.error.code).toBe("invalid_clip_edit");
      expect(stored).toHaveLength(0);
    },
  );

  it("takes no text parts on a ticket that has no video, and none but the three on one that has", async () => {
    await request(app.getHttpServer())
      .post("/api/v1/uploads")
      .set("Upload-Ticket", ticketFor("post_media"))
      .field("trim_start", "1")
      .attach("images", await photo(100, 100), "a.jpg")
      .expect(422);
    await request(app.getHttpServer())
      .post("/api/v1/uploads")
      .set("Upload-Ticket", ticketFor("reel"))
      .field("trim_start", "1")
      .field("trim_end", "5")
      .field("cover_at", "2")
      .field("extra", "3")
      .attach("images", MP4, "clip.mp4")
      .expect(422);
    expect(stored).toHaveLength(0);
  });

  it("passes on the re-encoder's refusal of a clip that is too long", async () => {
    jest.mocked(normaliseVideo).mockRejectedValueOnce(
      new ApiError(422, "video_too_long", "That video is too long", {
        max_seconds: 20,
      }),
    );
    const res = await request(app.getHttpServer())
      .post("/api/v1/uploads")
      .set("Upload-Ticket", ticketFor("reel"))
      .attach("images", MP4, "clip.mp4")
      .expect(422);
    expect(res.body.error.code).toBe("video_too_long");
    expect(stored).toHaveLength(0);
    expect(sent).toHaveLength(0);
  });

  it("415s a clip on a post media ticket", async () => {
    const res = await request(app.getHttpServer())
      .post("/api/v1/uploads")
      .set(
        "Upload-Ticket",
        signer.issue({
          target: { kind: "post_media", id: POST_ID },
          poses: undefined,
          max_files: 10,
        }),
      )
      .attach("images", MP4, "clip.mp4")
      .expect(415);
    expect(res.body.error.code).toBe("unsupported_type");
    expect(jest.mocked(normaliseVideo)).not.toHaveBeenCalled();
  });

  it("refuses a clip the gate refuses, storing nothing", async () => {
    jest.mocked(normaliseVideo).mockResolvedValueOnce(await clip());
    gate = { outcome: "refused_not_fashion", index: 0, down: false };
    const res = await request(app.getHttpServer())
      .post("/api/v1/uploads")
      .set("Upload-Ticket", ticketFor("story"))
      .attach("images", MP4, "clip.mp4")
      .expect(422);
    expect(res.body.error.code).toBe("refused_not_fashion");
    expect(stored).toHaveLength(0);
    expect(
      sent.filter((e) => e.topic === "apparule.media.uploaded"),
    ).toHaveLength(0);
  });

  it("401s without a ticket, before touching storage", async () => {
    const res = await request(app.getHttpServer())
      .post("/api/v1/uploads")
      .attach("image_front", await photo(), "a.jpg")
      .expect(401);
    expect(res.body.error.code).toBe("invalid_ticket");
    expect(stored).toHaveLength(0);
  });

  it("413s an image over the ticket limit, naming the pose", async () => {
    const res = await request(app.getHttpServer())
      .post("/api/v1/uploads")
      .set("Upload-Ticket", signer.issue({ max_bytes: 100 }))
      .attach("image_front", await photo(), "a.jpg")
      .attach("image_side", await photo(), "b.jpg")
      .expect(413);
    expect(res.body.error.code).toBe("file_too_large");
  });

  it("415s a file that is not an image, naming the pose", async () => {
    const res = await request(app.getHttpServer())
      .post("/api/v1/uploads")
      .set("Upload-Ticket", signer.issue())
      .attach("image_front", await photo(), "a.jpg")
      .attach("image_side", Buffer.from("%PDF-1.7\n"), "b.pdf")
      .expect(415);
    expect(res.body.error).toMatchObject({
      code: "unsupported_type",
      details: { pose: "side" },
    });
    expect(stored).toHaveLength(0);
  });

  it("422s an image that will not decode, naming the pose", async () => {
    const broken = Buffer.concat([
      Buffer.from([0xff, 0xd8, 0xff, 0xe0]),
      Buffer.alloc(64, 7),
    ]);
    const res = await request(app.getHttpServer())
      .post("/api/v1/uploads")
      .set("Upload-Ticket", signer.issue())
      .attach("image_front", broken, "a.jpg")
      .attach("image_side", await photo(), "b.jpg")
      .expect(422);
    expect(res.body.error).toMatchObject({
      code: "undecodable_image",
      details: { pose: "front" },
    });
  });

  it("downscales an oversized image to 2048 px", async () => {
    await request(app.getHttpServer())
      .post("/api/v1/uploads")
      .set("Upload-Ticket", signer.issue())
      .attach("image_front", await photo(1500, 3000), "a.jpg")
      .attach("image_side", await photo(), "b.jpg")
      .expect(202);
    const meta = await sharp(stored[0].data).metadata();
    expect([meta.width, meta.height]).toEqual([1024, 2048]);
  });

  it("503s while Kafka is away", async () => {
    failKafka = true;
    const res = await request(app.getHttpServer())
      .post("/api/v1/uploads")
      .set("Upload-Ticket", signer.issue())
      .attach("image_front", await photo(), "a.jpg")
      .attach("image_side", await photo(), "b.jpg")
      .expect(503);
    expect(res.body.error.code).toBe("service_unavailable");
  });

  describe("upload gate (ruling C25)", () => {
    const postTicket = (overrides = {}) =>
      signer.issue({
        target: { kind: "post_media", id: POST_ID },
        poses: undefined,
        max_files: 10,
        ...overrides,
      });
    const decidedEvents = () =>
      sent.filter((e) => e.topic === "apparule.moderation.decided");

    it("asks before it stores and records the decision before the media", async () => {
      await request(app.getHttpServer())
        .post("/api/v1/uploads")
        .set("Upload-Ticket", postTicket())
        .attach("images", await photo(), "look.jpg")
        .expect(202);
      expect(asked).toEqual([{ kind: "post", files: 1 }]);
      expect(sent.map((e) => e.topic)).toEqual([
        "apparule.moderation.decided",
        "apparule.media.uploaded",
      ]);
      expect(sent[0].data).toMatchObject({
        outcome: "allowed",
        gate_kind: "post",
        model_version: "fake-1",
        target: { kind: "post_media", id: POST_ID },
      });
      expect(sent[0].data).not.toHaveProperty("appeal");
    });

    it("asks about the two measurement photos for safety only and records the decision", async () => {
      await request(app.getHttpServer())
        .post("/api/v1/uploads")
        .set("Upload-Ticket", signer.issue())
        .attach("image_front", await photo(), "a.jpg")
        .attach("image_side", await photo(), "b.jpg")
        .expect(202);
      expect(asked).toEqual([{ kind: "capture", files: 2 }]);
      expect(decidedEvents()).toHaveLength(1);
      expect(decidedEvents()[0].data).toMatchObject({
        outcome: "allowed",
        gate_kind: "capture",
        checks: ["safety"],
        target: { kind: "capture", id: SESSION_ID },
      });
    });

    it("refuses an unsafe measurement photo naming its pose, and stores nothing", async () => {
      gate = { outcome: "refused_unsafe", index: 1, down: false };
      const res = await request(app.getHttpServer())
        .post("/api/v1/uploads")
        .set("Upload-Ticket", signer.issue())
        .attach("image_front", await photo(), "a.jpg")
        .attach("image_side", await photo(), "b.jpg")
        .expect(422);
      expect(res.body.error).toMatchObject({
        code: "refused_unsafe",
        message: MESSAGES.refused_unsafe,
        details: { outcome: "refused_unsafe", index: 1, pose: "side" },
      });
      expect(res.body.error.details).not.toHaveProperty("appeal_token");
      expect(stored).toHaveLength(0);
      expect(sent.map((e) => e.topic)).toEqual(["apparule.moderation.decided"]);
      expect(decidedEvents()[0].data).toMatchObject({
        outcome: "refused_unsafe",
        gate_kind: "capture",
        target: { kind: "capture", id: SESSION_ID },
      });
      expect(decidedEvents()[0].data).not.toHaveProperty("appeal");
    });

    it("never holds a measurement photo for staff, even if the gate answers unsure", async () => {
      gate = { outcome: "refused_unsure", index: 0, down: false };
      const res = await request(app.getHttpServer())
        .post("/api/v1/uploads")
        .set("Upload-Ticket", signer.issue())
        .attach("image_front", await photo(), "a.jpg")
        .attach("image_side", await photo(), "b.jpg")
        .expect(503);
      expect(res.body.error.details.reason).toBe("moderation_unavailable");
      expect(stored).toHaveLength(0);
      expect(sent).toHaveLength(0);
    });

    it("fails a capture closed while the gate is away", async () => {
      gate.down = true;
      await request(app.getHttpServer())
        .post("/api/v1/uploads")
        .set("Upload-Ticket", signer.issue())
        .attach("image_front", await photo(), "a.jpg")
        .attach("image_side", await photo(), "b.jpg")
        .expect(503);
      expect(stored).toHaveLength(0);
      expect(sent).toHaveLength(0);
    });

    it("gives a thread attachment the safety-only route", async () => {
      await request(app.getHttpServer())
        .post("/api/v1/uploads")
        .set(
          "Upload-Ticket",
          postTicket({
            target: { kind: "attachment", id: POST_ID },
            max_files: 1,
          }),
        )
        .attach("images", await photo(), "ref.jpg")
        .expect(202);
      expect(asked).toEqual([{ kind: "attachment", files: 1 }]);
    });

    it("refuses clear non-fashion with the reason, stores nothing and records it", async () => {
      gate.outcome = "refused_not_fashion";
      const res = await request(app.getHttpServer())
        .post("/api/v1/uploads")
        .set("Upload-Ticket", postTicket())
        .attach("images", await photo(), "cat.jpg")
        .expect(422);
      expect(res.body.error).toMatchObject({
        code: "refused_not_fashion",
        message: MESSAGES.refused_not_fashion,
        details: { outcome: "refused_not_fashion", index: 0 },
      });
      expect(res.body.error.details).not.toHaveProperty("appeal_token");
      expect(stored).toHaveLength(0);
      expect(sent.map((e) => e.topic)).toEqual(["apparule.moderation.decided"]);
      expect(sent[0].data).toMatchObject({
        outcome: "refused_not_fashion",
        reason: "not_fashion",
        message: MESSAGES.refused_not_fashion,
      });
    });

    it("refuses an unsafe image with no appeal and no stored copy", async () => {
      gate.outcome = "refused_unsafe";
      const res = await request(app.getHttpServer())
        .post("/api/v1/uploads")
        .set("Upload-Ticket", postTicket())
        .attach("images", await photo(), "x.jpg")
        .expect(422);
      expect(res.body.error.code).toBe("refused_unsafe");
      expect(res.body.error.details).not.toHaveProperty("appeal_token");
      expect(stored).toHaveLength(0);
      expect(sent[0].data).not.toHaveProperty("appeal");
    });

    it("holds an unsure upload for review and hands back an appeal token that matches the recorded hash", async () => {
      gate.outcome = "refused_unsure";
      const res = await request(app.getHttpServer())
        .post("/api/v1/uploads")
        .set("Upload-Ticket", postTicket())
        .attach("images", await photo(), "a.jpg")
        .attach("images", await photo(800, 800), "b.jpg")
        .expect(422);
      const { appeal_token: token, decision_id: decision } =
        res.body.error.details;
      expect(res.body.error.code).toBe("refused_unsure");
      expect(token).toMatch(/^[A-Za-z0-9_-]{43}$/);

      // Both images held under review/ with their ladders, none under tmp/.
      expect(stored.every((s) => s.key.includes("/review/"))).toBe(true);
      expect(
        stored.filter((s) => s.key.endsWith(".jpg")).map((s) => s.key),
      ).toEqual([
        `apparule/test/review/post_media/${POST_ID}/${decision}/0.jpg`,
        `apparule/test/review/post_media/${POST_ID}/${decision}/1.jpg`,
      ]);
      expect(sent.map((e) => e.topic)).toEqual(["apparule.moderation.decided"]);
      const appeal = (
        sent[0].data as unknown as {
          appeal: {
            token_sha256: string;
            images: unknown[];
            expires_at: string;
          };
        }
      ).appeal;
      expect(appeal.token_sha256).toBe(
        createHash("sha256").update(token).digest("hex"),
      );
      expect(appeal.images).toHaveLength(2);
      const hours = (Date.parse(appeal.expires_at) - Date.now()) / 3_600_000;
      expect(hours).toBeGreaterThan(167);
      expect(hours).toBeLessThanOrEqual(168);
    });

    it("judges a batch by its worst image and names it", async () => {
      gate.outcome = "refused_not_fashion";
      gate.index = 2;
      const res = await request(app.getHttpServer())
        .post("/api/v1/uploads")
        .set("Upload-Ticket", postTicket())
        .attach("images", await photo(), "1.jpg")
        .attach("images", await photo(), "2.jpg")
        .attach("images", await photo(), "3.jpg")
        .expect(422);
      expect(res.body.error.details.index).toBe(2);
      expect(stored).toHaveLength(0);
    });

    it("fails closed when the gate is away: 503, nothing stored or published", async () => {
      gate.down = true;
      const res = await request(app.getHttpServer())
        .post("/api/v1/uploads")
        .set("Upload-Ticket", postTicket())
        .attach("images", await photo(), "a.jpg")
        .expect(503);
      expect(res.body.error.details.reason).toBe("moderation_unavailable");
      expect(res.headers["retry-after"]).toBe("30");
      expect(stored).toHaveLength(0);
      expect(sent).toHaveLength(0);
    });

    it("cannot promise an appeal it cannot keep: 503 when the review copies or the record fail", async () => {
      gate.outcome = "refused_unsure";
      failStorageUnder = "/review/";
      await request(app.getHttpServer())
        .post("/api/v1/uploads")
        .set("Upload-Ticket", postTicket())
        .attach("images", await photo(), "a.jpg")
        .expect(503);
      failStorageUnder = null;
      failKafka = true;
      const res = await request(app.getHttpServer())
        .post("/api/v1/uploads")
        .set("Upload-Ticket", postTicket())
        .attach("images", await photo(), "a.jpg")
        .expect(503);
      expect(res.body.error.code).toBe("service_unavailable");
    });

    it("still checks the file before it asks the gate", async () => {
      await request(app.getHttpServer())
        .post("/api/v1/uploads")
        .set("Upload-Ticket", postTicket())
        .attach("images", Buffer.from("%PDF-1.7\n"), "x.pdf")
        .expect(415);
      expect(asked).toEqual([]);
    });

    it("turns a video away before the gate: only a clip run through normaliseVideo may be sent there", async () => {
      const mp4 = Buffer.concat([
        Buffer.from("\x00\x00\x00\x18ftypisom\x00\x00\x02\x00", "latin1"),
        Buffer.alloc(64),
      ]);
      const res = await request(app.getHttpServer())
        .post("/api/v1/uploads")
        .set("Upload-Ticket", postTicket())
        .attach("images", mp4, "clip.mp4")
        .expect(415);
      expect(res.body.error.code).toBe("unsupported_type");
      expect(asked).toEqual([]);
      expect(stored).toEqual([]);
    });
  });

  describe("deployment capabilities", () => {
    const on = { uploadsImages: true, uploadsVideo: true };
    afterEach(() => {
      config.capabilities = { ...on };
    });
    const expectUnavailable = (
      res: request.Response,
      capability: string,
      message: string,
    ) => {
      expect(res.status).toBe(503);
      expect(res.body.error).toEqual({
        code: "capability_unavailable",
        message,
        details: { capability },
      });
      expect(res.headers["retry-after"]).toBeUndefined();
      expect(asked).toEqual([]);
      expect(stored).toHaveLength(0);
      expect(sent).toHaveLength(0);
    };

    it.each([
      [
        "post_media",
        "uploads_images",
        "Photo uploads aren't available on this site yet",
      ],
      [
        "attachment",
        "uploads_images",
        "Photo uploads aren't available on this site yet",
      ],
      [
        "story",
        "uploads_images",
        "Photo uploads aren't available on this site yet",
      ],
      [
        "event_cover",
        "uploads_images",
        "Photo uploads aren't available on this site yet",
      ],
      [
        "live_cover",
        "uploads_images",
        "Photo uploads aren't available on this site yet",
      ],
      [
        "sketch",
        "uploads_images",
        "Photo uploads aren't available on this site yet",
      ],
      [
        "avatar",
        "uploads_images",
        "Photo uploads aren't available on this site yet",
      ],
      [
        "ad_creative",
        "ads_media",
        "Ad creatives aren't available on this site yet",
      ],
      ["reel", "reels", "Reels aren't available on this site yet"],
    ])(
      "answers 503 capability_unavailable for a %s upload without the gate, before reading the body",
      async (kind, capability, message) => {
        config.capabilities = { uploadsImages: false, uploadsVideo: false };
        const res = await request(app.getHttpServer())
          .post("/api/v1/uploads")
          .set("Upload-Ticket", ticketFor(kind))
          .attach("images", await photo(), "a.jpg");
        expectUnavailable(res, capability, message);
      },
    );

    it.each([
      [
        "story",
        "uploads_video",
        "Video uploads aren't available on this site yet",
      ],
      [
        "ad_creative",
        "uploads_video",
        "Video uploads aren't available on this site yet",
      ],
    ])(
      "refuses a %s clip where videos are off, and still takes its photo",
      async (kind, capability, message) => {
        config.capabilities = { uploadsImages: true, uploadsVideo: false };
        const res = await request(app.getHttpServer())
          .post("/api/v1/uploads")
          .set("Upload-Ticket", ticketFor(kind))
          .attach("images", MP4, "clip.mp4");
        expectUnavailable(res, capability, message);
        expect(normaliseVideo).not.toHaveBeenCalled();
        await request(app.getHttpServer())
          .post("/api/v1/uploads")
          .set("Upload-Ticket", ticketFor(kind))
          .attach("images", await photo(), "a.jpg")
          .expect(202);
      },
    );
  });
});
