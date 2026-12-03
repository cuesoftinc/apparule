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
        setTimeout(
          () =>
            res
              .writeHead(answer.status, { "Content-Type": "application/json" })
              .end(answer.body),
          answer.delayMs,
        );
      });
    });
    await new Promise<void>((r) => server.listen(0, "127.0.0.1", r));
    base = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
  });
  afterAll(() => new Promise<void>((r) => server.close(() => r())));
  beforeEach(() => {
    calls.length = 0;
    answer = {
      status: 200,
      body: JSON.stringify(example("moderation.verdict")),
      delayMs: 0,
    };
  });

  const contract = new ContractService({ contractDir: CONTRACT_DIR });
  const client = (url = base, timeoutMs = 1000, onCloudRun = false) =>
    new ModerationClient(
      {
        moderation: { url, timeoutMs, reviewRetentionHours: 168 },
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
        details: { reason: "moderation_unavailable", retry_after: 30 },
      },
    });
  };

  it("fails closed on a 5xx", async () => {
    answer = { status: 500, body: "{}", delayMs: 0 };
    await rejects(client().check("post", files));
  });

  it("fails closed on a 4xx the gateway could not have caused", async () => {
    answer = { status: 422, body: JSON.stringify({ error: {} }), delayMs: 0 };
    await rejects(client().check("post", files));
  });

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
