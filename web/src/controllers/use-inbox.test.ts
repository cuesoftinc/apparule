// Inbox controller: a folder at a time, failures, unread counts, refresh events,
// late answers for a folder no longer shown, and whether Requests holds anything.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, renderHook, waitFor } from "@testing-library/react";
import type { InboxItem } from "@/models";

const repo = vi.hoisted(() => ({ inbox: vi.fn(), unread: vi.fn() }));
vi.mock("@/models/repositories/messages-repo", () => ({ messagesRepo: repo }));

import { INBOX_REFRESH_EVENT, useInbox } from "./use-inbox";

const row = (id: string): InboxItem => ({
  kind: "direct",
  id,
  title: id,
  unread: 0,
  muted: false,
});

beforeEach(() => {
  repo.inbox
    .mockReset()
    .mockResolvedValue({ items: [row("a")], next_cursor: null });
  repo.unread.mockReset().mockResolvedValue({ primary: 1, requests: 2 });
});

describe("useInbox", () => {
  it("loads the folder and the unread counts", async () => {
    const { result } = renderHook(() => useInbox("primary"));
    expect(result.current.loading).toBe(true);
    await waitFor(() => expect(result.current.loading).toBe(false));
    expect(result.current.items.map((i) => i.id)).toEqual(["a"]);
    expect(result.current.unread).toEqual({ primary: 1, requests: 2 });
    expect(repo.inbox).toHaveBeenCalledWith("primary");
  });

  it("switching folder loads the other one", async () => {
    const { result, rerender } = renderHook(({ f }) => useInbox(f), {
      initialProps: { f: "primary" as "primary" | "requests" },
    });
    await waitFor(() => expect(result.current.loading).toBe(false));
    repo.inbox.mockResolvedValue({
      items: [row("r1"), row("r2")],
      next_cursor: null,
    });
    rerender({ f: "requests" });
    expect(result.current.loading).toBe(true);
    await waitFor(() => expect(result.current.items).toHaveLength(2));
    expect(repo.inbox).toHaveBeenLastCalledWith("requests");
  });

  it("a failed first load is an error, and reload recovers", async () => {
    repo.inbox.mockRejectedValueOnce(new Error("down"));
    const { result } = renderHook(() => useInbox("primary"));
    await waitFor(() => expect(result.current.error).toBe(true));
    await act(() => result.current.reload());
    await waitFor(() => expect(result.current.error).toBe(false));
    expect(result.current.items).toHaveLength(1);
  });

  it("a later failure keeps the list", async () => {
    const { result } = renderHook(() => useInbox("primary"));
    await waitFor(() => expect(result.current.loading).toBe(false));
    repo.inbox.mockRejectedValue(new Error("down"));
    await act(async () => {
      window.dispatchEvent(new Event(INBOX_REFRESH_EVENT));
    });
    await waitFor(() => expect(repo.inbox).toHaveBeenCalledTimes(2));
    expect(result.current.error).toBe(false);
    expect(result.current.items).toHaveLength(1);
  });

  it("a refresh event reloads at once", async () => {
    const { result } = renderHook(() => useInbox("primary"));
    await waitFor(() => expect(result.current.loading).toBe(false));
    repo.inbox.mockResolvedValue({
      items: [row("a"), row("b")],
      next_cursor: null,
    });
    await act(async () => {
      window.dispatchEvent(new Event(INBOX_REFRESH_EVENT));
    });
    await waitFor(() => expect(result.current.items).toHaveLength(2));
  });

  it("loadMore appends the next page", async () => {
    repo.inbox
      .mockResolvedValueOnce({ items: [row("a")], next_cursor: "n1" })
      .mockResolvedValue({ items: [row("b")], next_cursor: null });
    const { result } = renderHook(() => useInbox("primary"));
    await waitFor(() => expect(result.current.hasMore).toBe(true));
    await act(() => result.current.loadMore());
    expect(result.current.items.map((i) => i.id)).toEqual(["a", "b"]);
    expect(result.current.hasMore).toBe(false);
    expect(repo.inbox).toHaveBeenLastCalledWith("primary", "n1");
  });

  it("a refresh reads page one again and keeps the pages loaded after it", async () => {
    repo.inbox
      .mockResolvedValueOnce({ items: [row("a"), row("b")], next_cursor: "n1" })
      .mockResolvedValueOnce({ items: [row("c")], next_cursor: null });
    const { result } = renderHook(() => useInbox("primary"));
    await waitFor(() => expect(result.current.hasMore).toBe(true));
    await act(() => result.current.loadMore());
    expect(result.current.items.map((i) => i.id)).toEqual(["a", "b", "c"]);

    repo.inbox.mockResolvedValue({
      items: [row("b"), row("a")],
      next_cursor: "n1",
    });
    await act(async () => {
      window.dispatchEvent(new Event(INBOX_REFRESH_EVENT));
    });
    await waitFor(() =>
      expect(result.current.items.map((i) => i.id)).toEqual(["b", "a", "c"]),
    );
    expect(result.current.hasMore).toBe(false);
  });

  it("a failed next page is flagged and loadMore retries it", async () => {
    repo.inbox
      .mockResolvedValueOnce({ items: [row("a")], next_cursor: "n1" })
      .mockRejectedValueOnce(new Error("down"))
      .mockResolvedValue({ items: [row("b")], next_cursor: null });
    const { result } = renderHook(() => useInbox("primary"));
    await waitFor(() => expect(result.current.hasMore).toBe(true));
    await act(() => result.current.loadMore());
    expect(result.current.loadMoreFailed).toBe(true);
    await act(() => result.current.loadMore());
    expect(result.current.loadMoreFailed).toBe(false);
    expect(result.current.items.map((i) => i.id)).toEqual(["a", "b"]);
  });

  it("an answer for the folder left behind never replaces the one shown", async () => {
    let lateRequests: (v: unknown) => void = () => undefined;
    const { result, rerender } = renderHook(({ f }) => useInbox(f), {
      initialProps: { f: "requests" as "primary" | "requests" },
    });
    await waitFor(() => expect(result.current.loading).toBe(false));
    // a refresh of Requests is still on its way when Primary is chosen
    repo.inbox.mockImplementationOnce(
      () => new Promise((resolve) => (lateRequests = resolve)),
    );
    await act(async () => {
      window.dispatchEvent(new Event(INBOX_REFRESH_EVENT));
    });
    repo.inbox.mockResolvedValue({ items: [row("p1")], next_cursor: null });
    rerender({ f: "primary" });
    await waitFor(() => expect(result.current.loading).toBe(false));
    await act(async () => {
      lateRequests({ items: [row("r1")], next_cursor: null });
    });
    expect(result.current.loading).toBe(false);
    expect(result.current.items.map((i) => i.id)).toEqual(["p1"]);
  });

  it("an empty Primary asks whether Requests holds anything, read or not", async () => {
    repo.unread.mockResolvedValue({ primary: 0, requests: 0 });
    repo.inbox.mockImplementation((folder: string) =>
      Promise.resolve({
        items: folder === "requests" ? [row("read-request")] : [],
        next_cursor: null,
      }),
    );
    const { result } = renderHook(() => useInbox("primary"));
    await waitFor(() => expect(result.current.hasRequests).toBe(true));
    expect(repo.inbox).toHaveBeenCalledWith("requests");
  });

  it("Requests is known empty only once it has been read as empty", async () => {
    repo.inbox.mockImplementation((folder: string) =>
      folder === "requests"
        ? Promise.reject(new Error("down"))
        : Promise.resolve({ items: [], next_cursor: null }),
    );
    const { result } = renderHook(() => useInbox("primary"));
    await waitFor(() => expect(repo.inbox).toHaveBeenCalledWith("requests"));
    expect(result.current.hasRequests).toBeNull();
    repo.inbox.mockResolvedValue({ items: [], next_cursor: null });
    await act(async () => {
      window.dispatchEvent(new Event(INBOX_REFRESH_EVENT));
    });
    await waitFor(() => expect(result.current.hasRequests).toBe(false));
  });

  it("an empty Primary stays loading until Requests has answered", async () => {
    let answerRequests: (v: unknown) => void = () => undefined;
    repo.inbox.mockImplementation((folder: string) =>
      folder === "requests"
        ? new Promise((resolve) => (answerRequests = resolve))
        : Promise.resolve({ items: [], next_cursor: null }),
    );
    const { result } = renderHook(() => useInbox("primary"));
    await waitFor(() => expect(repo.inbox).toHaveBeenCalledWith("requests"));
    // Primary has answered empty, Requests has not: nothing is drawn yet
    expect(result.current.loading).toBe(true);
    expect(result.current.hasRequests).toBeNull();
    await act(async () => {
      answerRequests({ items: [], next_cursor: null });
    });
    expect(result.current.loading).toBe(false);
    expect(result.current.hasRequests).toBe(false);
  });

  it("a Primary with conversations does not ask about Requests", async () => {
    const { result } = renderHook(() => useInbox("primary"));
    await waitFor(() => expect(result.current.loading).toBe(false));
    expect(repo.inbox).not.toHaveBeenCalledWith("requests");
  });
});
