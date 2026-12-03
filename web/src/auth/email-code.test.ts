import { beforeEach, describe, expect, it, vi } from "vitest";

const apiFetch = vi.fn();
vi.mock("@/lib/api", () => ({
  apiFetch: (...a: unknown[]) => apiFetch(...a),
}));

import {
  EMAIL_CODE_PATTERN,
  looksLikeEmail,
  postEmailCode,
  postEmailVerify,
} from "./email-code";

beforeEach(() => apiFetch.mockReset());

describe("email code requests", () => {
  it("posts the address with credentials", async () => {
    apiFetch.mockResolvedValue({ expires_in: 600, resend_after: 30 });
    await postEmailCode("a@b.co");
    expect(apiFetch).toHaveBeenCalledWith("/v1/auth/email/code", {
      method: "POST",
      json: { email: "a@b.co" },
      credentials: "include",
    });
  });

  it("posts the code and returns the session token", async () => {
    apiFetch.mockResolvedValue({ access_token: "jwt" });
    expect(await postEmailVerify("a@b.co", "123456")).toBe("jwt");
    expect(apiFetch).toHaveBeenCalledWith("/v1/auth/email/verify", {
      method: "POST",
      json: { email: "a@b.co", code: "123456" },
      credentials: "include",
    });
  });

  it("refuses an answer with no token", async () => {
    apiFetch.mockResolvedValue({});
    await expect(postEmailVerify("a@b.co", "123456")).rejects.toThrow(
      /session token/,
    );
  });
});

describe("shape checks", () => {
  it("accepts plain addresses and rejects the rest", () => {
    expect(looksLikeEmail(" a@b.co ")).toBe(true);
    for (const bad of ["", "a", "a@b", "a b@c.co", "@b.co"]) {
      expect(looksLikeEmail(bad)).toBe(false);
    }
  });

  it("wants exactly six digits", () => {
    expect(EMAIL_CODE_PATTERN.test("123456")).toBe(true);
    for (const bad of ["12345", "1234567", "12345a", ""]) {
      expect(EMAIL_CODE_PATTERN.test(bad)).toBe(false);
    }
  });
});
