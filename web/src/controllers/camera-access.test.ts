import { describe, expect, it } from "vitest";
import { cameraGate } from "./camera-access";

describe("cameraGate", () => {
  it("opens the stream only after a press or an earlier allow", () => {
    const g = (
      support: "ok" | "insecure" | "unavailable",
      permission: "unknown" | "prompt" | "granted" | "denied",
      asked = false,
    ) => cameraGate({ support, permission, asked });
    expect(g("insecure", "granted", true)).toBe("insecure");
    expect(g("unavailable", "prompt")).toBe("unavailable");
    expect(g("ok", "unknown", true)).toBe("checking");
    expect(g("ok", "prompt")).toBe("prompt");
    expect(g("ok", "prompt", true)).toBe("open");
    expect(g("ok", "granted")).toBe("open");
    expect(g("ok", "denied")).toBe("denied");
    expect(g("ok", "denied", true)).toBe("open");
  });
});
