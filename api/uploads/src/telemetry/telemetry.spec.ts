import { appLogger } from "./logger";
import { corsOptions } from "./cors";
import { versionInfo } from "./version";

describe("appLogger", () => {
  const saved = { ...process.env };
  afterEach(() => {
    process.env = { ...saved };
  });

  const emit = (fn: (l: ReturnType<typeof appLogger>) => void) => {
    process.env.DD_SERVICE = "apparule-api-uploads";
    process.env.DD_ENV = "staging";
    process.env.DD_VERSION = "sha-1a2b3c4";
    const lines: string[] = [];
    fn(appLogger({ write: (s) => void lines.push(s) }));
    return JSON.parse(lines[0] ?? "{}") as Record<string, unknown>;
  };

  it("writes a contract record carrying service, env and release", () => {
    const rec = emit((l) => l.log("ran", "Ctx"));
    expect(rec["SeverityText"]).toBe("INFO");
    expect(rec["Body"]).toBe("ran");
    expect(rec["dd.service"]).toBe("apparule-api-uploads");
    expect(rec["dd.env"]).toBe("staging");
    expect(rec["dd.version"]).toBe("sha-1a2b3c4");
  });

  it("lifts an error into exception attributes, leaving no error key", () => {
    const rec = emit((l) =>
      l.error({ message: "put failed", error: "boom", errorKind: "IOError" }),
    );
    const attrs = rec["Attributes"] as Record<string, unknown>;
    expect(attrs["exception.message"]).toBe("boom");
    expect(attrs["exception.type"]).toBe("IOError");
    expect(rec).not.toHaveProperty("error");
  });
});

describe("corsOptions", () => {
  const options = corsOptions(["https://apparule.com"]);

  it("keeps the exact allowlist and no credentials", () => {
    expect(options.origin).toEqual(["https://apparule.com"]);
    expect(options.credentials).toBe(false);
    expect(options.methods).toEqual(["POST", "OPTIONS"]);
  });

  it("allows Upload-Ticket and the trace propagation headers", () => {
    const allowed = options.allowedHeaders.map((h) => h.toLowerCase());
    expect(allowed).toEqual(
      expect.arrayContaining([
        "content-type",
        "upload-ticket",
        "traceparent",
        "x-datadog-trace-id",
      ]),
    );
  });
});

describe("versionInfo", () => {
  it("reads the release identity from the environment", () => {
    expect(
      versionInfo({
        DD_VERSION: "v1.2.3",
        DD_GIT_COMMIT_SHA: "abc",
        DD_ENV: "production",
      }),
    ).toEqual({
      service: "apparule-api-uploads",
      version: "v1.2.3",
      commit: "abc",
      env: "production",
    });
  });

  it("says unknown when nothing is stamped", () => {
    expect(versionInfo({}).version).toBe("unknown");
  });
});
