import { beforeEach, describe, expect, it, vi } from "vitest";

const apiFetch = vi.fn();
vi.mock("@/lib/api", () => ({
  apiFetch: (...a: unknown[]) => apiFetch(...a),
}));

import { EMAIL_CODE_PATTERN, looksLikeEmail } from "./email-code";

const BINDING = /^[A-Za-z0-9_-]{43}$/;

let mod: typeof import("./email-code");

// A fresh module each test: the bindings it keeps in memory start empty.
beforeEach(async () => {
  apiFetch.mockReset();
  window.sessionStorage.clear();
  vi.resetModules();
  mod = await import("./email-code");
});

function postedBody(call: number): Record<string, string> {
  return apiFetch.mock.calls[call][1].json;
}

describe("email code requests", () => {
  it("posts the address with a fresh binding and credentials", async () => {
    apiFetch.mockResolvedValue({ expires_in: 600, resend_after: 30 });
    await mod.postEmailCode("a@b.co");
    expect(apiFetch).toHaveBeenCalledWith("/v1/auth/email/code", {
      method: "POST",
      json: { email: "a@b.co", binding: expect.stringMatching(BINDING) },
      credentials: "include",
    });
  });

  it("sends the human proof with the request, and none when there is none", async () => {
    apiFetch.mockResolvedValue({ expires_in: 600, resend_after: 30 });
    await mod.postEmailCode("a@b.co", { platform: "web", token: "tok" });
    await mod.postEmailCode("c@d.co");
    expect(apiFetch.mock.calls[0][1].json).toEqual({
      email: "a@b.co",
      binding: expect.stringMatching(BINDING),
      proof: { platform: "web", token: "tok" },
    });
    expect(apiFetch.mock.calls[1][1].json).not.toHaveProperty("proof");
  });

  it("keeps one binding per address across a resend, and gives others their own", async () => {
    apiFetch.mockResolvedValue({ expires_in: 600, resend_after: 30 });
    await mod.postEmailCode("a@b.co");
    await mod.postEmailCode(" A@B.co ");
    await mod.postEmailCode("c@d.co");
    expect(postedBody(1).binding).toBe(postedBody(0).binding);
    expect(postedBody(2).binding).toMatch(BINDING);
    expect(postedBody(2).binding).not.toBe(postedBody(0).binding);
  });

  it("posts the code with the binding it was asked with and returns the session token", async () => {
    apiFetch.mockResolvedValueOnce({ expires_in: 600, resend_after: 30 });
    await mod.postEmailCode("a@b.co");
    const binding = postedBody(0).binding;
    apiFetch.mockResolvedValueOnce({ access_token: "jwt" });
    expect(await mod.postEmailVerify("a@b.co", "123456")).toBe("jwt");
    expect(apiFetch).toHaveBeenLastCalledWith("/v1/auth/email/verify", {
      method: "POST",
      json: { email: "a@b.co", code: "123456", binding },
      credentials: "include",
    });
  });

  it("starts a new binding once a code has signed in", async () => {
    apiFetch.mockResolvedValue({
      expires_in: 600,
      resend_after: 30,
      access_token: "jwt",
    });
    await mod.postEmailCode("a@b.co");
    await mod.postEmailVerify("a@b.co", "123456");
    await mod.postEmailCode("a@b.co");
    expect(postedBody(2).binding).not.toBe(postedBody(0).binding);
  });

  it("keeps the binding when the code was wrong", async () => {
    apiFetch.mockResolvedValueOnce({ expires_in: 600, resend_after: 30 });
    await mod.postEmailCode("a@b.co");
    apiFetch.mockRejectedValueOnce(new Error("code_invalid"));
    await expect(mod.postEmailVerify("a@b.co", "000000")).rejects.toThrow();
    apiFetch.mockResolvedValueOnce({ expires_in: 600, resend_after: 30 });
    await mod.postEmailCode("a@b.co");
    expect(postedBody(2).binding).toBe(postedBody(0).binding);
  });

  it("recovers the binding from the tab after a reload", async () => {
    apiFetch.mockResolvedValue({ expires_in: 600, resend_after: 30 });
    await mod.postEmailCode("a@b.co");
    const binding = postedBody(0).binding;
    vi.resetModules();
    const reloaded = await import("./email-code");
    apiFetch.mockResolvedValueOnce({ access_token: "jwt" });
    await reloaded.postEmailVerify("a@b.co", "123456");
    expect(postedBody(1).binding).toBe(binding);
  });

  it("sends no binding for an address that never asked in this tab", async () => {
    apiFetch.mockResolvedValue({ access_token: "jwt" });
    await mod.postEmailVerify("a@b.co", "123456");
    expect(postedBody(0).binding).toBe("");
  });

  it("refuses an answer with no token", async () => {
    apiFetch.mockResolvedValue({});
    await expect(mod.postEmailVerify("a@b.co", "123456")).rejects.toThrow(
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
