import { Logger } from "@nestjs/common";
import { createServer, type Server } from "node:http";
import type { AddressInfo } from "node:net";
import type { Config } from "../config/config";
import { WakeService } from "./wake.service";

describe("WakeService", () => {
  let server: Server;
  let status = 200;
  let delayMs = 0;
  const hits: { method?: string; url?: string; auth?: string }[] = [];
  let base = "";

  beforeAll(async () => {
    server = createServer((req, res) => {
      hits.push({
        method: req.method,
        url: req.url,
        auth: req.headers.authorization,
      });
      setTimeout(
        () => res.writeHead(status).end(JSON.stringify({ caught_up: true })),
        delayMs,
      );
    });
    await new Promise<void>((resolve) =>
      server.listen(0, "127.0.0.1", resolve),
    );
    base = `http://127.0.0.1:${(server.address() as AddressInfo).port}/`;
  });
  afterAll(() => new Promise<void>((resolve) => server.close(() => resolve())));
  beforeEach(() => {
    hits.length = 0;
    status = 200;
    delayMs = 0;
  });

  const wake = (url: string) =>
    new WakeService({ wakeCommonUrl: url, onCloudRun: false } as Config);

  it("posts to /internal/settle", async () => {
    await wake(base).common("test");
    expect(hits).toEqual([
      { method: "POST", url: "/internal/settle", auth: undefined },
    ]);
  });

  it("settles on every upload and waits for the answer", async () => {
    const service = wake(base);
    delayMs = 50;
    const started = Date.now();
    await service.common("test");
    await service.common("test");
    expect(hits).toHaveLength(2);
    expect(Date.now() - started).toBeGreaterThanOrEqual(100);
  });

  it("does nothing without a URL", async () => {
    await wake("").common("test");
    expect(hits).toEqual([]);
  });

  it("never throws when common refuses or is away", async () => {
    const service = wake(base);
    status = 503;
    await expect(service.common("test")).resolves.toBeUndefined();
    await expect(
      wake("http://127.0.0.1:1/").common("test"),
    ).resolves.toBeUndefined();
  });

  it("signs the call with the service's ID token on Cloud Run", async () => {
    const calls: { url: string; init?: RequestInit }[] = [];
    const spy = jest
      .spyOn(globalThis, "fetch")
      .mockImplementation((input, init) => {
        calls.push({ url: String(input), init });
        const body = String(input).includes("metadata") ? "tok\n" : "{}";
        return Promise.resolve(new Response(body, { status: 200 }));
      });
    try {
      await new WakeService({
        wakeCommonUrl: "https://common.example/",
        onCloudRun: true,
      } as Config).common("test");
    } finally {
      spy.mockRestore();
    }
    expect(calls[0].url).toContain(
      `audience=${encodeURIComponent("https://common.example")}`,
    );
    expect(calls[1].url).toBe("https://common.example/internal/settle");
    expect(
      (calls[1].init?.headers as Record<string, string>).Authorization,
    ).toBe("Bearer tok");
  });

  describe("when common answers with a refusal", () => {
    it.each([401, 403, 404, 500, 503])(
      "warns, never logs a settled service, for status %i",
      async (code) => {
        const warn = jest.spyOn(Logger.prototype, "warn").mockImplementation();
        const log = jest.spyOn(Logger.prototype, "log").mockImplementation();
        status = code;
        try {
          await expect(wake(base).common("test")).resolves.toBeUndefined();
          expect(log).not.toHaveBeenCalled();
          expect(warn).toHaveBeenCalledTimes(1);
          expect(warn).toHaveBeenCalledWith(
            expect.objectContaining({
              message: "settle failed",
              error: `status ${code}`,
            }),
          );
        } finally {
          [warn, log].forEach((m) => m.mockRestore());
        }
      },
    );
  });

  it("bounds the settle call at 30 s and the ID token fetch at 5 s", async () => {
    const realTimeout = AbortSignal.timeout.bind(AbortSignal);
    const bounds = new Map<AbortSignal, number>();
    const timeout = jest
      .spyOn(AbortSignal, "timeout")
      .mockImplementation((ms: number) => {
        const signal = realTimeout(ms);
        bounds.set(signal, ms);
        return signal;
      });
    const calls: { url: string; init?: RequestInit }[] = [];
    const spy = jest
      .spyOn(globalThis, "fetch")
      .mockImplementation((input, init) => {
        calls.push({ url: String(input), init });
        const body = String(input).includes("metadata") ? "tok\n" : "{}";
        return Promise.resolve(new Response(body, { status: 200 }));
      });
    try {
      await new WakeService({
        wakeCommonUrl: "https://common.example/",
        onCloudRun: true,
      } as Config).common("test");
    } finally {
      spy.mockRestore();
      timeout.mockRestore();
    }
    expect(calls).toHaveLength(2);
    expect(calls[0].url).toContain("metadata");
    expect(bounds.get(calls[0].init?.signal as AbortSignal)).toBe(5_000);
    expect(calls[1].url).toBe("https://common.example/internal/settle");
    expect(bounds.get(calls[1].init?.signal as AbortSignal)).toBe(30_000);
    expect(calls[0].init?.headers).toEqual({ "Metadata-Flavor": "Google" });
  });

  describe("when the answer does not come", () => {
    const fails = (error: Error) => {
      const fetchSpy = jest.spyOn(globalThis, "fetch").mockRejectedValue(error);
      const warn = jest.spyOn(Logger.prototype, "warn").mockImplementation();
      const log = jest.spyOn(Logger.prototype, "log").mockImplementation();
      return {
        warn,
        log,
        restore: () => [fetchSpy, warn, log].forEach((m) => m.mockRestore()),
      };
    };

    it("logs a timeout as dispatched, not as a failure", async () => {
      const spies = fails(new DOMException("timed out", "TimeoutError"));
      try {
        await wake(base).common("test");
        expect(spies.warn).not.toHaveBeenCalled();
        expect(spies.log).toHaveBeenCalledWith(
          expect.objectContaining({
            message: expect.stringContaining("dispatched"),
          }),
        );
      } finally {
        spies.restore();
      }
    });

    it("warns, not dispatched, when the ID token fetch times out before the settle is sent", async () => {
      const calls: string[] = [];
      const fetchSpy = jest
        .spyOn(globalThis, "fetch")
        .mockImplementation((input) => {
          calls.push(String(input));
          return Promise.reject(new DOMException("timed out", "TimeoutError"));
        });
      const warn = jest.spyOn(Logger.prototype, "warn").mockImplementation();
      const log = jest.spyOn(Logger.prototype, "log").mockImplementation();
      try {
        await new WakeService({
          wakeCommonUrl: "https://common.example/",
          onCloudRun: true,
        } as Config).common("test");
        expect(calls).toHaveLength(1);
        expect(calls[0]).toContain("metadata");
        expect(log).not.toHaveBeenCalled();
        expect(warn).toHaveBeenCalledWith(
          expect.objectContaining({ message: "settle failed" }),
        );
      } finally {
        [fetchSpy, warn, log].forEach((m) => m.mockRestore());
      }
    });

    it("still warns when the request could not be sent", async () => {
      const spies = fails(new TypeError("fetch failed"));
      try {
        await wake(base).common("test");
        expect(spies.warn).toHaveBeenCalledWith(
          expect.objectContaining({ message: "settle failed" }),
        );
      } finally {
        spies.restore();
      }
    });
  });
});
