// Sign-in returns only to a same-site path, and a Google or Apple round trip keeps it.
import { afterEach, describe, expect, it } from "vitest";
import {
  clearReturnPath,
  DEFAULT_RETURN_PATH,
  readReturnPath,
  rememberReturnPath,
  safeReturnPath,
} from "./return-path";

afterEach(() => window.sessionStorage.clear());

describe("safeReturnPath", () => {
  it.each([
    "/dashboard/settings/account/delete",
    "/dashboard/orders?tab=open",
    "/p/123#comments",
  ])("follows the same-site path %s", (path) => {
    expect(safeReturnPath(path)).toBe(path);
  });

  it.each([
    undefined,
    null,
    ["/dashboard"],
    "",
    "dashboard",
    "https://evil.example/dashboard",
    "//evil.example/dashboard",
    "/\\evil.example",
    "javascript:alert(1)",
    "/signin",
    "/signin?redirectTo=/signin",
    "/auth/callback",
  ])("refuses %j and lands on the dashboard", (raw) => {
    expect(safeReturnPath(raw)).toBe(DEFAULT_RETURN_PATH);
  });
});

describe("the return path across a provider round trip", () => {
  it("is kept, read back validated, then forgotten", () => {
    rememberReturnPath("/dashboard/settings/account/delete");
    expect(readReturnPath()).toBe("/dashboard/settings/account/delete");
    clearReturnPath();
    expect(readReturnPath()).toBe(DEFAULT_RETURN_PATH);
  });

  it("never keeps another site", () => {
    rememberReturnPath("https://evil.example/");
    expect(readReturnPath()).toBe(DEFAULT_RETURN_PATH);
    window.sessionStorage.setItem("apparule_return_to", "//evil.example");
    expect(readReturnPath()).toBe(DEFAULT_RETURN_PATH);
  });
});
