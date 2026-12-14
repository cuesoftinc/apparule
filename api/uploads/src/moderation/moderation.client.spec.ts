import { readFileSync } from "node:fs";
import { createServer, type Server } from "node:http";
import type { AddressInfo } from "node:net";
import { join } from "node:path";
import type { Config } from "../config/config";
import { ContractService } from "../contract/contract.service";
import { ModerationClient } from "./moderation.client";

const CONTRACT_DIR =
  process.env.CONTRACT_DIR ??
  join(__dirname, "..", "..", "..", "common", "contract");
const example = (name: string) =>
  JSON.parse(
    readFileSync(
      join(CONTRACT_DIR, "examples", "http", `${name}.json`),
      "utf8",
    ),
  );

describe("ModerationClient", () => {
  let server: Server;
  let base = "";
  let answer: { status: number; body: string; delayMs: number };
  // Answers handed out first, one per call, before `answer` takes over.
  let queued: (typeof answer)[] = [];
  const calls: { url?: string; type?: string; auth?: string; body: string }[] =
    [];

  beforeAll(async () => {
    server = createServer((req, res) => {
      const chunks: Buffer[] = [];
      req.on("data", (c: Buffer) => chunks.push(c));
      req.on("end", () => {
        calls.push({
          url: req.url,
          type: req.headers["content-type"],
          auth: req.headers.authorization,
          body: Buffer.concat(chunks).toString("latin1"),
        });
        const reply = queued.shift() ?? answer;
        setTimeout(
          () =>
            res
              .writeHead(reply.status, { "Content-Type": "application/json" })
              .end(reply.body),
          reply.delayMs,
        );
      });
    });
    await new Promise<void>((r) => server.listen(0, "127.0.0.1", r));
    base = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
  });
  afterAll(() => new Promise<void>((r) => server.close(() => r())));
  beforeEach(() => {
    calls.length = 0;
    queued = [];
    answer = {
      status: 200,
      body: JSON.stringify(example("moderation.verdict")),
      delayMs: 0,
    };
  });

  const contract = new ContractService({ contractDir: CONTRACT_DIR });
  const client = (
    url = base,
    timeoutMs = 1000,
    onCloudRun = false,
    videoTimeoutMs = 105_000,
  ) =>
    new ModerationClient(
      {
        moderation: {
          url,
          timeoutMs,
          videoTimeoutMs,
          startWaitMs: 0,
          reviewRetentionHours: 168,
          refusalsPerHour: 5,
          refusalPauseMinutes: 60,
        },
        onCloudRun,
      } as Pick<Config, "moderation" | "onCloudRun">,
      contract,
    );
  const files = [Buffer.from("one"), Buffer.from("two")];

  it("posts the kind and every file as multipart items, and returns the verdict", async () => {
    const verdict = await client().check("post", files);
    expect(verdict).toEqual(example("moderation.verdict"));
    expect(calls).toHaveLength(1);
    expect(calls[0].url).toBe("/v1/moderate");
    expect(calls[0].type).toMatch(/^multipart\/form-data; boundary=/);
    expect(calls[0].auth).toBeUndefined();
    expect(calls[0].body).toContain('name="kind"');
    expect(calls[0].body).toMatch(/\r\npost\r\n/);
    expect(calls[0].body.match(/name="items"/g)).toHaveLength(2);
  });

  const unavailable = {
    status: 503,
    code: "service_unavailable",
  };
  const rejects = async (promise: Promise<unknown>) => {
    const error = await promise.then(
      () => undefined,
      (e: unknown) => e,
    );
    expect(error).toMatchObject({ status: unavailable.status });
    expect(
      (error as { getResponse: () => unknown }).getResponse(),
    ).toMatchObject({
      error: {
        code: unavailable.code,
        details: { reason: "moderation_unavailable" },
      },
    });
    return (
      error as { getResponse: () => { error: { details: object } } }
    ).getResponse().error.details;
  };
  const gateError = JSON.stringify({
    error: { code: "internal", message: "boom", details: {} },
  });

  it("tries a gate that answers 503 while it starts once more, once it is ready, and returns its verdict", async () => {
    queued = [{ status: 503, body: "{}", delayMs: 0 }];
    await expect(client().check("post", files, "image", 5000)).resolves.toEqual(
      example("moderation.verdict"),
    );
    expect(calls.map((c) => c.url)).toEqual([
      "/v1/moderate",
      "/ready",
      "/v1/moderate",
    ]);
  });

  it("waits out a cold start Cloud Run refuses without an envelope, then sends once the gate is ready", async () => {
    queued = [
      { status: 429, body: "Rate exceeded.", delayMs: 0 },
      { status: 500, body: "<html>quota</html>", delayMs: 0 },
      { status: 503, body: '{"status":"not_ready"}', delayMs: 0 },
    ];
    await expect(
      client().check("post", files, "image", 10_000),
    ).resolves.toEqual(example("moderation.verdict"));
    expect(calls.map((c) => c.url)).toEqual([
      "/v1/moderate",
      "/ready",
      "/ready",
      "/ready",
      "/v1/moderate",
    ]);
  }, 15_000);

  it("refuses as starting when the gate is not ready before the wait runs out", async () => {
    answer = { status: 503, body: "{}", delayMs: 0 };
    expect(await rejects(client().check("post", files))).toEqual({
      reason: "moderation_unavailable",
      starting: true,
      retry_after: 15,
    });
    expect(calls.map((c) => c.url)).toEqual(["/v1/moderate", "/ready"]);
  });

  it("does not try the gate's own 500 again", async () => {
    answer = { status: 500, body: gateError, delayMs: 0 };
    expect(await rejects(client().check("post", files))).toEqual({
      reason: "moderation_unavailable",
      retry_after: 30,
    });
    expect(calls).toHaveLength(1);
  });

  it("fails closed on a 4xx the gateway could not have caused", async () => {
    answer = { status: 422, body: JSON.stringify({ error: {} }), delayMs: 0 };
    await rejects(client().check("post", files));
  });

  const gateRefusal = (status: number, code: string, details = {}) => {
    answer = {
      status,
      body: JSON.stringify({
        error: { code, message: "Said by the gate", details },
      }),
      delayMs: 0,
    };
  };

  it.each([
    [422, "undecodable_image", { index: 0 }],
    [422, "video_too_long", { index: 0, max_seconds: 120 }],
    [422, "video_too_large", { index: 0, reason: "cuts" }],
    [413, "file_too_large", { index: 0, max_bytes: 100 }],
  ])(
    "passes the gate's %i %s on as it is: the file can never pass, so no retry is offered",
    async (status, code, details) => {
      gateRefusal(status, code, details);
      const error = await client()
        .check("post", files)
        .then(
          () => undefined,
          (e: unknown) => e,
        );
      expect(error).toMatchObject({ status });
      expect((error as { getResponse: () => unknown }).getResponse()).toEqual({
        error: { code, message: "Said by the gate", details },
      });
    },
  );

  it.each([
    [422, "validation_failed"],
    [415, "unsupported_type"],
    [413, "undecodable_image"],
    [429, "file_too_large"],
    [503, "busy"],
  ])(
    "still answers 503 for the gate's %i %s: that is a fault, not a verdict on the file",
    async (status, code) => {
      gateRefusal(status, code);
      await rejects(client().check("post", files));
    },
  );

  it("fails closed on a body that breaks the contract", async () => {
    answer = {
      status: 200,
      body: JSON.stringify({
        ...example("moderation.verdict"),
        outcome: "maybe",
      }),
      delayMs: 0,
    };
    await rejects(client().check("post", files));
    answer = { status: 200, body: "not json", delayMs: 0 };
    await rejects(client().check("post", files));
  });

  it("fails closed when it is slow or away", async () => {
    answer = { ...answer, delayMs: 300 };
    await rejects(client(base, 50).check("post", files));
    await rejects(client("http://127.0.0.1:1").check("post", files));
  });

  it("gives a video the longer timeout, so a valid long clip is never cut off", async () => {
    answer = { ...answer, delayMs: 300 };
    // The same slow answer is too slow for a photo and in time for a video.
    await rejects(client(base, 100, false, 2000).check("post", files));
    await expect(
      client(base, 100, false, 2000).check("video", files, "video"),
    ).resolves.toEqual(example("moderation.verdict"));
  });

  it("still fails closed on a video once its own timeout has passed", async () => {
    answer = { ...answer, delayMs: 400 };
    await rejects(client(base, 50, false, 100).check("video", files, "video"));
  });

  it("never waits longer than the budget it is given", async () => {
    answer = { ...answer, delayMs: 300 };
    await expect(client(base, 1000).check("post", files)).resolves.toEqual(
      example("moderation.verdict"),
    );
    await rejects(client(base, 1000).check("post", files, "image", 50));
    await rejects(
      client(base, 1000, false, 2000).check("video", files, "video", 50),
    );
  });

  it("signs the call with the service's ID token on Cloud Run", async () => {
    const seen: { url: string; headers?: Record<string, string> }[] = [];
    const spy = jest
      .spyOn(globalThis, "fetch")
      .mockImplementation((input, init) => {
        seen.push({
          url: String(input),
          headers: init?.headers as Record<string, string>,
        });
        const body = String(input).includes("metadata")
          ? "tok\n"
          : JSON.stringify(example("moderation.verdict.allowed"));
        return Promise.resolve(new Response(body, { status: 200 }));
      });
    try {
      await client("https://moderation.example", 1000, true).check(
        "avatar",
        files,
      );
    } finally {
      spy.mockRestore();
    }
    expect(seen[0].url).toContain(
      `audience=${encodeURIComponent("https://moderation.example")}`,
    );
    expect(seen[1].url).toBe("https://moderation.example/v1/moderate");
    expect(seen[1].headers?.Authorization).toBe("Bearer tok");
  });
});
