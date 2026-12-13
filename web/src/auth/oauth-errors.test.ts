import { describe, expect, it } from "vitest";
import { ApiError } from "@/lib/api";
import {
  getOAuthRedirectErrorMessage,
  getSsoCompletionErrorMessage,
  getSsoRestartErrorMessage,
} from "./oauth-errors";
import { readCallbackContract } from "./callback-contract";

const params = (q: string) => new URLSearchParams(q);

describe("oauth redirect messages", () => {
  it("maps known codes and falls back for unknown ones", () => {
    expect(getOAuthRedirectErrorMessage(params("error=access_denied"))).toMatch(
      /cancelled/,
    );
    expect(getOAuthRedirectErrorMessage(params("error=weird"))).toMatch(
      /could not be completed/,
    );
    expect(getOAuthRedirectErrorMessage(params("message=x"))).toMatch(
      /could not be completed/,
    );
  });

  it("names the provider the tab started, Google by default", () => {
    expect(getOAuthRedirectErrorMessage(params("error=access_denied"))).toBe(
      "Google sign-in was cancelled. You can try again when you are ready.",
    );
    expect(
      getOAuthRedirectErrorMessage(params("error=sso_failed"), "apple"),
    ).toBe("Apple sign-in is temporarily unavailable. Please try again.");
    expect(getOAuthRedirectErrorMessage(params("error=weird"), "apple")).toBe(
      "Apple sign-in could not be completed. Please try again.",
    );
    expect(
      getOAuthRedirectErrorMessage(params("error=account_conflict"), "apple"),
    ).toMatch(/linked to a different Apple ID/);
    expect(
      getOAuthRedirectErrorMessage(params("error=account_conflict"), "google"),
    ).toBe("Google sign-in could not be completed. Please try again.");
  });

  it("drops codes the API no longer sends", () => {
    for (const code of ["account_deleting", "apple_no_email"]) {
      expect(getOAuthRedirectErrorMessage(params(`error=${code}`))).toBe(
        "Google sign-in could not be completed. Please try again.",
      );
    }
  });

  it("names the provider when a restart fails", () => {
    expect(getSsoRestartErrorMessage("google")).toBe(
      "Google sign-in could not restart. Please try again.",
    );
    expect(getSsoRestartErrorMessage("apple")).toBe(
      "Apple sign-in could not restart. Please try again.",
    );
  });

  it("returns null when there is no error", () => {
    expect(getOAuthRedirectErrorMessage(params(""))).toBeNull();
  });
});

describe("exchange failure messages", () => {
  it("distinguishes a spent handoff, an outage and a network failure", () => {
    expect(
      getSsoCompletionErrorMessage(new ApiError("handoff_invalid", "x", 401)),
    ).toMatch(/already used/);
    expect(
      getSsoCompletionErrorMessage(new ApiError("internal", "x", 500)),
    ).toMatch(/temporarily unavailable/);
    expect(getSsoCompletionErrorMessage(new TypeError("fetch"))).toMatch(
      /could not reach/,
    );
    expect(getSsoCompletionErrorMessage(new Error("x"))).toMatch(
      /could not be completed/,
    );
    expect(
      getSsoCompletionErrorMessage(new ApiError("internal", "x", 500), "apple"),
    ).toBe("Apple sign-in is temporarily unavailable. Please try again.");
  });
});

describe("callback URL contract", () => {
  const handoff = "a".repeat(43);
  it("accepts a bare handoff or an empty query", () => {
    expect(readCallbackContract(`?handoff=${handoff}`, "")).toEqual({
      kind: "exchange",
      handoff,
    });
    expect(readCallbackContract("", "")).toEqual({
      kind: "exchange",
      handoff: null,
    });
  });

  it("rejects hashes, extra keys, repeats and malformed handoffs", () => {
    expect(readCallbackContract("", "#x").kind).toBe("invalid");
    expect(readCallbackContract(`?handoff=${handoff}&a=1`, "").kind).toBe(
      "invalid",
    );
    expect(
      readCallbackContract(`?handoff=${handoff}&handoff=${handoff}`, "").kind,
    ).toBe("invalid");
    expect(readCallbackContract("?handoff=short", "").kind).toBe("invalid");
  });

  it("surfaces oauth errors and rejects unknown keys", () => {
    expect(readCallbackContract("?error=access_denied", "").kind).toBe(
      "oauth-error",
    );
    expect(readCallbackContract("?foo=1", "").kind).toBe("invalid");
  });
});
