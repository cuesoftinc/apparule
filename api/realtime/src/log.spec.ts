import { createLogger } from "@cuesoftinc/observability-node";
import { contractLogger, metaOf } from "./log";

const emit = (fn: (l: ReturnType<typeof contractLogger>) => void) => {
  const lines: string[] = [];
  const sink = createLogger({
    service: "apparule-api-realtime",
    env: "staging",
    version: "sha-1a2b3c4",
    stream: { write: (s) => void lines.push(s) },
    getTrace: () => ({}),
  });
  fn(contractLogger(sink));
  return JSON.parse(lines[0] ?? "{}") as Record<string, unknown>;
};

describe("contractLogger", () => {
  it("writes the contract record with service, env and release", () => {
    const rec = emit((l) => l.info("realtime listening", { port: 8086 }));
    expect(rec["SeverityText"]).toBe("INFO");
    expect(rec["Body"]).toBe("realtime listening");
    expect(rec["dd.service"]).toBe("apparule-api-realtime");
    expect(rec["dd.env"]).toBe("staging");
    expect(rec["dd.version"]).toBe("sha-1a2b3c4");
    expect((rec["Attributes"] as Record<string, unknown>)["port"]).toBe(8086);
  });

  it("records a socket error with exception message and type", () => {
    const rec = emit((l) =>
      l.error("socket error", {
        error: "ECONNRESET",
        errorKind: "WebSocketError",
      }),
    );
    const attrs = rec["Attributes"] as Record<string, unknown>;
    expect(rec["SeverityText"]).toBe("ERROR");
    expect(attrs["exception.message"]).toBe("ECONNRESET");
    expect(attrs["exception.type"]).toBe("WebSocketError");
    expect(rec).not.toHaveProperty("error");
  });

  it("keeps other fields as attributes and never leaves error as one", () => {
    expect(metaOf({ why: "origin" })).toEqual({
      attributes: { why: "origin" },
    });
    expect(metaOf({ error: "x" })).toEqual({ exceptionMessage: "x" });
  });
});
