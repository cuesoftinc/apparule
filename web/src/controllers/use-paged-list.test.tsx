// The cursor-paged list: page one on open, the next page as the end scrolls
// in (no duplicate), a retry for a failed page, a quiet page-one refresh that
// keeps the loaded pages, and a return to the tab that triggers it.
import { afterEach, describe, expect, it, vi } from "vitest";
import { act, renderHook, waitFor } from "@testing-library/react";
import { usePagedList } from "./use-paged-list";

interface Row {
  id: string;
  mark?: string;
}
const row = (id: string, mark?: string): Row => ({ id, mark });

function pages(...answers: Array<{ items: Row[]; next: string | null }>) {
  const fetchPage = vi.fn();
  for (const answer of answers) {
    fetchPage.mockResolvedValueOnce({
      items: answer.items,
      next_cursor: answer.next,
    });
  }
  return fetchPage;
}

afterEach(() => vi.useRealTimers());

describe("usePagedList", () => {
  it("loads page one, then page two on loadMore with no duplicate", async () => {
    const fetchPage = pages(
      { items: [row("a"), row("b")], next: "c2" },
      { items: [row("b"), row("c")], next: null },
    );
    const { result } = renderHook(() =>
      usePagedList<Row>({ key: "k", fetchPage }),
    );
    expect(result.current.loading).toBe(true);
    await waitFor(() => expect(result.current.loading).toBe(false));
    expect(fetchPage).toHaveBeenLastCalledWith(undefined);
    expect(result.current.hasMore).toBe(true);

    act(() => result.current.loadMore());
    expect(result.current.loadingMore).toBe(true);
    await waitFor(() => expect(result.current.loadingMore).toBe(false));
    expect(fetchPage).toHaveBeenLastCalledWith("c2");
    expect(result.current.items.map((r) => r.id)).toEqual(["a", "b", "c"]);
    expect(result.current.hasMore).toBe(false);
  });

  it("asks for one page at a time", async () => {
    const fetchPage = pages(
      { items: [row("a")], next: "c2" },
      { items: [row("b")], next: null },
    );
    const { result } = renderHook(() =>
      usePagedList<Row>({ key: "k", fetchPage }),
    );
    await waitFor(() => expect(result.current.loading).toBe(false));
    act(() => {
      result.current.loadMore();
      result.current.loadMore();
    });
    await waitFor(() => expect(result.current.items).toHaveLength(2));
    expect(fetchPage).toHaveBeenCalledTimes(2);
  });

  it("a failed page shows the failure and loadMore retries it", async () => {
    const fetchPage = vi
      .fn()
      .mockResolvedValueOnce({ items: [row("a")], next_cursor: "c2" })
      .mockRejectedValueOnce(new Error("offline"))
      .mockResolvedValueOnce({ items: [row("b")], next_cursor: null });
    const { result } = renderHook(() =>
      usePagedList<Row>({ key: "k", fetchPage }),
    );
    await waitFor(() => expect(result.current.loading).toBe(false));
    act(() => result.current.loadMore());
    await waitFor(() => expect(result.current.loadMoreFailed).toBe(true));
    expect(result.current.items.map((r) => r.id)).toEqual(["a"]);

    act(() => result.current.loadMore());
    await waitFor(() => expect(result.current.loadMoreFailed).toBe(false));
    await waitFor(() => expect(result.current.items).toHaveLength(2));
  });

  it("a failed first page is an error, and reload reads it again", async () => {
    const fetchPage = vi
      .fn()
      .mockRejectedValueOnce(new Error("offline"))
      .mockResolvedValueOnce({ items: [row("a")], next_cursor: null });
    const { result } = renderHook(() =>
      usePagedList<Row>({ key: "k", fetchPage }),
    );
    await waitFor(() => expect(result.current.error).toBe(true));
    act(() => result.current.reload());
    expect(result.current.loading).toBe(true);
    await waitFor(() => expect(result.current.items).toHaveLength(1));
    expect(result.current.error).toBe(false);
  });

  it("refresh swaps page one and keeps the pages loaded after it", async () => {
    const fetchPage = pages(
      { items: [row("a"), row("b")], next: "c2" },
      { items: [row("c")], next: null },
      { items: [row("z"), row("a")], next: "c2" },
    );
    const { result } = renderHook(() =>
      usePagedList<Row>({ key: "k", fetchPage }),
    );
    await waitFor(() => expect(result.current.loading).toBe(false));
    act(() => result.current.loadMore());
    await waitFor(() => expect(result.current.items).toHaveLength(3));

    await act(() => result.current.refresh());
    expect(result.current.items.map((r) => r.id)).toEqual(["z", "a", "c"]);
    expect(result.current.loading).toBe(false);
    expect(result.current.hasMore).toBe(false);
  });

  it("refresh keeps what the screen holds of a row when asked to", async () => {
    const fetchPage = pages(
      { items: [row("a", "seen")], next: null },
      { items: [row("a", "new"), row("b", "new")], next: null },
    );
    const { result } = renderHook(() =>
      usePagedList<Row>({
        key: "k",
        fetchPage,
        keep: (fresh, held) => ({ ...fresh, mark: held.mark }),
      }),
    );
    await waitFor(() => expect(result.current.loading).toBe(false));
    await act(() => result.current.refresh());
    expect(result.current.items).toEqual([row("a", "seen"), row("b", "new")]);
  });

  it("a new key starts again from the loading state", async () => {
    const fetchPage = pages(
      { items: [row("a")], next: null },
      { items: [row("x")], next: null },
    );
    const { result, rerender } = renderHook(
      ({ key }) => usePagedList<Row>({ key, fetchPage }),
      { initialProps: { key: "one" } },
    );
    await waitFor(() => expect(result.current.items).toHaveLength(1));
    rerender({ key: "two" });
    expect(result.current.loading).toBe(true);
    await waitFor(() => expect(result.current.items[0]?.id).toBe("x"));
  });
});
