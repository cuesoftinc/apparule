// Orders controller: the list loads in pages as the end scrolls in, a failed
// page can be tried again, and a return to the tab reads page one again.
import { beforeEach, afterEach, describe, expect, it, vi } from "vitest";
import { act, renderHook, waitFor } from "@testing-library/react";
import type { CommissionRequest } from "@/models";

const list = vi.fn();
vi.mock("@/models/repositories/orders-repo", () => ({
  ordersRepo: { list: (...a: unknown[]) => list(...a) },
}));

import { useOrders } from "./use-orders";

const order = (id: string) => ({ id }) as CommissionRequest;

beforeEach(() => list.mockReset());
afterEach(() => vi.useRealTimers());

describe("useOrders", () => {
  it("loads page one, then page two with no duplicate", async () => {
    list
      .mockResolvedValueOnce({
        items: [order("a"), order("b")],
        next_cursor: "c2",
      })
      .mockResolvedValueOnce({
        items: [order("b"), order("c")],
        next_cursor: null,
      });
    const { result } = renderHook(() => useOrders("customer"));
    expect(result.current.loading).toBe(true);
    await waitFor(() => expect(result.current.loading).toBe(false));
    expect(list).toHaveBeenCalledWith("customer");

    act(() => result.current.more.loadMore());
    await waitFor(() => expect(result.current.orders).toHaveLength(3));
    expect(list).toHaveBeenLastCalledWith("customer", "c2");
    expect(result.current.orders.map((o) => o.id)).toEqual(["a", "b", "c"]);
    expect(result.current.more.hasMore).toBe(false);
  });

  it("a failed first page is an error and reload reads it again", async () => {
    list
      .mockRejectedValueOnce(new Error("offline"))
      .mockResolvedValueOnce({ items: [order("a")], next_cursor: null });
    const { result } = renderHook(() => useOrders("customer"));
    await waitFor(() => expect(result.current.error).not.toBeNull());
    act(() => result.current.reload());
    await waitFor(() => expect(result.current.orders).toHaveLength(1));
    expect(result.current.error).toBeNull();
  });

  it("a failed next page waits for a retry", async () => {
    list
      .mockResolvedValueOnce({ items: [order("a")], next_cursor: "c2" })
      .mockRejectedValueOnce(new Error("offline"))
      .mockResolvedValueOnce({ items: [order("b")], next_cursor: null });
    const { result } = renderHook(() => useOrders("designer"));
    await waitFor(() => expect(result.current.loading).toBe(false));
    act(() => result.current.more.loadMore());
    await waitFor(() => expect(result.current.more.loadMoreFailed).toBe(true));
    act(() => result.current.more.loadMore());
    await waitFor(() => expect(result.current.orders).toHaveLength(2));
  });

  it("a return to the tab reads page one again and keeps the loaded pages", async () => {
    vi.useFakeTimers({ toFake: ["Date"] });
    list
      .mockResolvedValueOnce({ items: [order("a")], next_cursor: "c2" })
      .mockResolvedValueOnce({ items: [order("b")], next_cursor: null });
    const { result } = renderHook(() => useOrders("customer"));
    await waitFor(() => expect(result.current.loading).toBe(false));
    act(() => result.current.more.loadMore());
    await waitFor(() => expect(result.current.orders).toHaveLength(2));

    list.mockResolvedValueOnce({
      items: [order("z"), order("a")],
      next_cursor: "c2",
    });
    vi.setSystemTime(Date.now() + 60_000);
    await act(async () => {
      document.dispatchEvent(new Event("visibilitychange"));
    });
    await waitFor(() =>
      expect(result.current.orders.map((o) => o.id)).toEqual(["z", "a", "b"]),
    );
  });
});
