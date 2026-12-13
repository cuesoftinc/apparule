import { describe, expect, it } from "vitest";
import { ApiError } from "@/lib/api";
import { classifyAdsError } from "./use-ads";

describe("classifyAdsError", () => {
  it("a 403 for a non-designer is denied as designer_required", () => {
    expect(
      classifyAdsError(
        new ApiError("forbidden", "x", 403, { reason: "designer_required" }),
      ),
    ).toEqual({ status: "denied", reason: "designer_required" });
  });

  it("a 403 for a minor is denied as minor", () => {
    expect(
      classifyAdsError(
        new ApiError("forbidden", "x", 403, { reason: "minor" }),
      ),
    ).toEqual({ status: "denied", reason: "minor" });
  });

  it("a 404 is a campaign that is not available", () => {
    expect(classifyAdsError(new ApiError("not_found", "x", 404))).toEqual({
      status: "denied",
      reason: "not_found",
    });
  });

  it("a server fault is an error that is not offline", () => {
    expect(classifyAdsError(new ApiError("internal", "x", 500))).toEqual({
      status: "error",
      offline: false,
    });
  });

  it("a network failure is an error that is offline", () => {
    expect(classifyAdsError(new TypeError("Failed to fetch"))).toEqual({
      status: "error",
      offline: true,
    });
  });
});
