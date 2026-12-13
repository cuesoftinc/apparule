import { afterEach, describe, expect, it, vi } from "vitest";

const me = vi.fn();
vi.mock("@/models/repositories/account-repo", () => ({
  accountRepo: {
    me: (...a: unknown[]) => me(...a),
    restore: (...a: unknown[]) => me(...a),
  },
}));
const startGoogleSso = vi.fn();
const startAppleSso = vi.fn();
vi.mock("./sso", () => ({
  startGoogleSso: () => startGoogleSso(),
  startAppleSso: () => startAppleSso(),
}));
const postEmailCode = vi.fn();
const postEmailVerify = vi.fn();
vi.mock("./email-code", () => ({
  postEmailCode: (...a: unknown[]) => postEmailCode(...a),
  postEmailVerify: (...a: unknown[]) => postEmailVerify(...a),
}));
const setTokenSource = vi.fn();
vi.mock("@/lib/api", async () => {
  const actual = await vi.importActual<typeof import("@/lib/api")>("@/lib/api");
  return {
    ApiError: actual.ApiError,
    setTokenSource: (...a: unknown[]) => setTokenSource(...a),
  };
});
import { ApiError } from "@/lib/api";

import { SsoAuthProvider } from "./sso-provider";

afterEach(() => {
  me.mockReset();
  startGoogleSso.mockReset();
  startAppleSso.mockReset();
  postEmailCode.mockReset();
  postEmailVerify.mockReset();
  vi.unstubAllGlobals();
});

describe("SsoAuthProvider", () => {
  it("reports a redirect after starting Google sign-in", async () => {
    startGoogleSso.mockResolvedValue(undefined);
    const result = await new SsoAuthProvider().signInWithGoogle();
    expect(result).toMatchObject({ ok: false, code: "redirecting" });
  });

  it("reports unavailable when the browser state cannot be set", async () => {
    startGoogleSso.mockRejectedValue(new Error("no storage"));
    const result = await new SsoAuthProvider().signInWithGoogle();
    expect(result).toMatchObject({ ok: false, code: "sso_unavailable" });
  });

  it("serves the exchanged token as the bearer and drops it on failure", async () => {
    const provider = new SsoAuthProvider();
    const source = setTokenSource.mock.calls.at(-1)?.[0] as () => Promise<
      string | null
    >;
    me.mockResolvedValue({ username: "kiki" });
    expect(await provider.completeSignIn("jwt")).toMatchObject({ ok: true });
    expect(await source()).toBe("jwt");
    me.mockRejectedValue(new Error("down"));
    expect(await provider.completeSignIn("jwt2")).toMatchObject({
      ok: false,
      code: "network_failed",
    });
    expect(await source()).toBeNull();
  });

  it("restores from the session cookie and reads a failure as signed out", async () => {
    const provider = new SsoAuthProvider();
    me.mockResolvedValue({ username: "kiki" });
    expect(await provider.restore()).toEqual({ account: { username: "kiki" } });
    me.mockRejectedValue(new Error("401"));
    expect(await provider.restore()).toBeNull();
  });

  it("calls logout with credentials and swallows network errors", async () => {
    const fetchMock = vi.fn().mockRejectedValue(new Error("offline"));
    vi.stubGlobal("fetch", fetchMock);
    await new SsoAuthProvider().signOut();
    expect(fetchMock).toHaveBeenCalledWith("/api/v1/auth/logout", {
      method: "POST",
      credentials: "include",
    });
  });

  it("reports a redirect after starting Apple sign-in, and unavailable without storage", async () => {
    startAppleSso.mockResolvedValue(undefined);
    expect(await new SsoAuthProvider().signInWithApple()).toMatchObject({
      ok: false,
      code: "redirecting",
    });
    startAppleSso.mockRejectedValue(new Error("no storage"));
    expect(await new SsoAuthProvider().signInWithApple()).toMatchObject({
      ok: false,
      code: "sso_unavailable",
    });
  });

  describe("email code", () => {
    it("reports how long the code lasts and when to resend", async () => {
      postEmailCode.mockResolvedValue({ expires_in: 600, resend_after: 30 });
      expect(await new SsoAuthProvider().requestEmailCode("a@b.co")).toEqual({
        ok: true,
        expiresIn: 600,
        resendAfter: 30,
      });
    });

    it("maps a rate limit, a bad address and a network failure", async () => {
      const provider = new SsoAuthProvider();
      postEmailCode.mockRejectedValue(
        new ApiError("rate_limited", "Wait", 429, undefined, undefined, 3600),
      );
      expect(await provider.requestEmailCode("a@b.co")).toMatchObject({
        ok: false,
        code: "rate_limited",
        message: expect.stringContaining("Try again in"),
      });
      postEmailCode.mockRejectedValue(
        new ApiError("validation_failed", "Bad", 422),
      );
      expect(await provider.requestEmailCode("nope")).toMatchObject({
        ok: false,
        code: "invalid_email",
      });
      postEmailCode.mockRejectedValue(new TypeError("fetch"));
      expect(await provider.requestEmailCode("a@b.co")).toMatchObject({
        ok: false,
        code: "network_failed",
      });
    });

    it("hands the human proof to the request", async () => {
      postEmailCode.mockResolvedValue({ expires_in: 600, resend_after: 30 });
      const proof = { platform: "web", token: "tok" } as const;
      await new SsoAuthProvider().requestEmailCode("a@b.co", proof);
      expect(postEmailCode).toHaveBeenCalledWith("a@b.co", proof);
    });

    it("tells a refused proof from an unavailable check", async () => {
      const provider = new SsoAuthProvider();
      postEmailCode.mockRejectedValue(
        new ApiError("human_proof_required", "Reload the page", 403),
      );
      expect(await provider.requestEmailCode("a@b.co")).toEqual({
        ok: false,
        code: "human_proof_required",
        message: "Reload the page",
      });
      postEmailCode.mockRejectedValue(
        new ApiError("human_proof_unavailable", "Try again soon", 503),
      );
      expect(await provider.requestEmailCode("a@b.co")).toEqual({
        ok: false,
        code: "human_proof_unavailable",
        message: "Try again soon",
      });
    });

    it("signs in with a verified code and serves its token", async () => {
      const provider = new SsoAuthProvider();
      const source = setTokenSource.mock.calls.at(-1)?.[0] as () => Promise<
        string | null
      >;
      postEmailVerify.mockResolvedValue("jwt-email");
      me.mockResolvedValue({ username: "grace" });
      expect(await provider.verifyEmailCode("g@x.co", "123456")).toMatchObject({
        ok: true,
      });
      expect(postEmailVerify).toHaveBeenCalledWith("g@x.co", "123456");
      expect(await source()).toBe("jwt-email");
    });

    it("maps each refusal to its own result", async () => {
      const provider = new SsoAuthProvider();
      const cases: [ApiError | Error, string][] = [
        [new ApiError("code_invalid", "x", 401), "code_invalid"],
        [new ApiError("account_disabled", "Off", 403), "account_disabled"],
        [new ApiError("rate_limited", "Slow", 429), "rate_limited"],
        [new TypeError("fetch"), "network_failed"],
      ];
      for (const [error, code] of cases) {
        postEmailVerify.mockRejectedValue(error);
        expect(
          await provider.verifyEmailCode("g@x.co", "123456"),
        ).toMatchObject({
          ok: false,
          code,
        });
      }
    });
  });
});
