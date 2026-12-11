// Analytics controller — event register + transport seam (pages.md Part A).
import { afterEach, describe, expect, it, vi } from "vitest";
import { renderHook } from "@testing-library/react";
import {
  setAnalyticsTransport,
  track,
  usePageView,
  type AnalyticsEvent,
} from "./use-analytics";

afterEach(() => {
  setAnalyticsTransport(null);
});

describe("analytics controller", () => {

  it("never throws when the transport fails", () => {
    setAnalyticsTransport({
      send: () => {
        throw new Error("transport down");
      },
    });
    expect(() => track("faq_open", { faq: "faq-1" })).not.toThrow();
  });

  it("usePageView fires page_view once on mount with the path", () => {
    const events: AnalyticsEvent[] = [];
    setAnalyticsTransport({ send: (e) => events.push(e) });

    const { rerender } = renderHook(({ path }) => usePageView(path), {
      initialProps: { path: "/" },
    });
    rerender({ path: "/" });

    expect(events.filter((e) => e.name === "page_view")).toHaveLength(1);
    expect(events[0].props).toEqual({ path: "/" });
  });
});
