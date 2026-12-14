// A screen's list in cursor pages: the load states of useLoad, the next page
// on `more.loadMore` with no duplicate, a failed page that retries.
import { describe, expect, it, vi } from "vitest";
import { act, renderHook, waitFor } from "@testing-library/react";
import { usePagedLoad } from "./use-paged-load";

interface Row {
  id: string;
}
const row = (id: string): Row => ({ id });

describe("usePagedLoad", () => {
  it("loads page one, then the next page without a duplicate", async () => {
    const read = vi
      .fn()
      .mockResolvedValueOnce({ items: [row("a"), row("b")], next_cursor: "c2" })
      .mockResolvedValueOnce({
        items: [row("b"), row("c")],
        next_cursor: null,
      });
    const { result } = renderHook(() => usePagedLoad<Row>(read, "k"));
    expect(result.current.state.status).toBe("loading");
    await waitFor(() => expect(result.current.state.status).toBe("ready"));
    expect(read).toHaveBeenLastCalledWith();
    expect(result.current.more.hasMore).toBe(true);

    act(() => result.current.more.loadMore());
    await waitFor(() => expect(result.current.more.hasMore).toBe(false));
    expect(read).toHaveBeenLastCalledWith("c2");
    const state = result.current.state;
    if (state.status !== "ready") throw new Error("not ready");
    expect(state.data.map((r) => r.id)).toEqual(["a", "b", "c"]);
  });

  it("a failed page waits for a retry and a failed first page is an error", async () => {
    const read = vi
      .fn()
      .mockResolvedValueOnce({ items: [row("a")], next_cursor: "c2" })
      .mockRejectedValueOnce(new Error("offline"))
      .mockResolvedValueOnce({ items: [row("b")], next_cursor: null });
    const { result } = renderHook(() => usePagedLoad<Row>(read, "k"));
    await waitFor(() => expect(result.current.state.status).toBe("ready"));
    act(() => result.current.more.loadMore());
    await waitFor(() => expect(result.current.more.loadMoreFailed).toBe(true));
    act(() => result.current.more.loadMore());
    await waitFor(() => expect(result.current.more.hasMore).toBe(false));

    const down = vi.fn().mockRejectedValue(new Error("offline"));
    const { result: failed } = renderHook(() => usePagedLoad<Row>(down, "x"));
    await waitFor(() => expect(failed.current.state.status).toBe("error"));
  });

  it("update changes the loaded rows in place", async () => {
    const read = vi
      .fn()
      .mockResolvedValue({ items: [row("a")], next_cursor: null });
    const { result } = renderHook(() => usePagedLoad<Row>(read, "k"));
    await waitFor(() => expect(result.current.state.status).toBe("ready"));
    act(() => result.current.update((rows) => [...rows, row("z")]));
    const state = result.current.state;
    if (state.status !== "ready") throw new Error("not ready");
    expect(state.data).toHaveLength(2);
  });
});
