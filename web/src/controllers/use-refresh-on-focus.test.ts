// A return to the tab or the window refreshes a list, at most once per gap.
import { afterEach, describe, expect, it, vi } from "vitest";
import { renderHook } from "@testing-library/react";
import { useRefreshOnFocus } from "./use-refresh-on-focus";

afterEach(() => vi.useRealTimers());

describe("useRefreshOnFocus", () => {
  it("refreshes on a tab return after the gap, once for the event pair", () => {
    vi.useFakeTimers();
    const refresh = vi.fn();
    renderHook(() => useRefreshOnFocus(refresh, true, 10_000));

    vi.advanceTimersByTime(5_000);
    document.dispatchEvent(new Event("visibilitychange"));
    expect(refresh).not.toHaveBeenCalled();

    vi.advanceTimersByTime(10_000);
    document.dispatchEvent(new Event("visibilitychange"));
    window.dispatchEvent(new Event("focus"));
    expect(refresh).toHaveBeenCalledTimes(1);
  });

  it("waits while disabled and stops after unmount", () => {
    vi.useFakeTimers();
    const refresh = vi.fn();
    const { unmount, rerender } = renderHook(
      ({ on }) => useRefreshOnFocus(refresh, on, 0),
      { initialProps: { on: false } },
    );
    vi.advanceTimersByTime(60_000);
    window.dispatchEvent(new Event("focus"));
    expect(refresh).not.toHaveBeenCalled();
    rerender({ on: true });
    window.dispatchEvent(new Event("focus"));
    expect(refresh).toHaveBeenCalledTimes(1);
    unmount();
    window.dispatchEvent(new Event("focus"));
    expect(refresh).toHaveBeenCalledTimes(1);
  });
});
