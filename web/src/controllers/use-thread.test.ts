// Thread controller — MI-17/MI-18: optimistic send, failed-state rollback,
// typing pulse holding back the scripted counterparty reply.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, renderHook, waitFor } from "@testing-library/react";

const messages = vi.fn();
const sendMessage = vi.fn();
const uploadPhotos = vi.fn();
vi.mock("@/models/repositories/messages-repo", () => ({
  messagesRepo: { uploadPhotos: (...a: unknown[]) => uploadPhotos(...a) },
}));
vi.mock("@/models/repositories/orders-repo", () => ({
  ordersRepo: {
    messages: (...a: unknown[]) => messages(...a),
    sendMessage: (...a: unknown[]) => sendMessage(...a),
  },
}));

import { ApiError } from "@/lib/api";
import { useThread } from "./use-thread";

const msg = (id: string, author: string, at = Date.now()) => ({
  id,
  request_id: "req-1",
  author_id: author,
  body: `body-${id}`,
  image_url: null,
  created_at: new Date(at).toISOString(),
});

beforeEach(() => {
  messages.mockReset();
  sendMessage.mockReset();
  uploadPhotos.mockReset();
});

describe("useThread", () => {
  it("a 429 on a send reaches the screen and leaves the bubble failed", async () => {
    messages.mockResolvedValue({ items: [], next_cursor: null });
    sendMessage.mockRejectedValue(
      new ApiError("rate_limited", "Too many", 429, undefined, undefined, 12),
    );
    const refused = vi.fn();
    const { result } = renderHook(() =>
      useThread("req-1", "acc-kiki", refused),
    );
    await waitFor(() => expect(result.current.loading).toBe(false));
    await act(() => result.current.send("hello"));
    expect(refused).toHaveBeenCalledWith(
      expect.objectContaining({ status: 429 }),
    );
    expect(result.current.messages.at(-1)?.state).toBe("failed");
  });

  it("loads history and appends optimistic sends", async () => {
    const history = msg("m1", "des-a", Date.now() - 60_000);
    messages.mockResolvedValue({ items: [history], next_cursor: null });
    sendMessage.mockImplementation(
      async (_id: string, input: { body: string }) => {
        const sent = { ...msg("m2", "acc-kiki"), body: input.body };
        messages.mockResolvedValue({
          items: [history, sent],
          next_cursor: null,
        });
        return sent;
      },
    );
    const { result } = renderHook(() => useThread("req-1", "acc-kiki"));
    await waitFor(() => expect(result.current.loading).toBe(false));
    await act(() => result.current.send("hello"));
    expect(result.current.messages.map((m) => m.id)).toContain("m2");
    expect(result.current.typing).toBe(false);
  });

  it("uploads photos through the order's tickets, then sends them with the reply", async () => {
    const history = msg("m1", "des-a", Date.now() - 60_000);
    messages.mockResolvedValue({ items: [history], next_cursor: null });
    uploadPhotos.mockResolvedValue(["p1", "p2"]);
    sendMessage.mockImplementation(async () => ({
      ...msg("m2", "acc-kiki"),
      body: "",
      attachments: [
        { id: "p1", url: "https://x/1" },
        { id: "p2", url: "https://x/2" },
      ],
      reply_to_id: "m1",
    }));
    const { result } = renderHook(() => useThread("req-1", "acc-kiki"));
    await waitFor(() => expect(result.current.loading).toBe(false));
    const files = [
      new File(["a"], "a.jpg", { type: "image/jpeg" }),
      new File(["b"], "b.jpg", { type: "image/jpeg" }),
    ];
    await act(() => result.current.send("", files, history));
    expect(uploadPhotos).toHaveBeenCalledWith(
      "req-1",
      files,
      expect.any(Function),
      "requests",
    );
    expect(sendMessage).toHaveBeenCalledWith("req-1", {
      body: "",
      mediaIds: ["p1", "p2"],
      replyToId: "m1",
    });
    expect(result.current.messages.at(-1)).toMatchObject({
      id: "m2",
      state: "sent",
    });
  });

  it("a failed photo send keeps its photos and its reply for the retry", async () => {
    const history = msg("m1", "des-a", Date.now() - 60_000);
    messages.mockResolvedValue({ items: [history], next_cursor: null });
    uploadPhotos.mockRejectedValueOnce(new Error("offline"));
    uploadPhotos.mockResolvedValue(["p1"]);
    sendMessage.mockResolvedValue({ ...msg("m2", "acc-kiki"), body: "" });
    const { result } = renderHook(() => useThread("req-1", "acc-kiki"));
    await waitFor(() => expect(result.current.loading).toBe(false));
    const file = new File(["a"], "a.jpg", { type: "image/jpeg" });
    await act(() => result.current.send("", [file], history));
    const failed = result.current.messages.at(-1)!;
    expect(failed.state).toBe("failed");
    expect(failed.reply_to?.id).toBe("m1");
    await act(() => result.current.retry(failed));
    expect(uploadPhotos).toHaveBeenCalledTimes(2);
    expect(sendMessage).toHaveBeenCalledWith("req-1", {
      body: "",
      mediaIds: ["p1"],
      replyToId: "m1",
    });
  });

  it("holds the scripted reply behind the typing pulse (MI-17)", async () => {
    vi.useFakeTimers();
    try {
      messages.mockResolvedValue({ items: [], next_cursor: null });
      const sentAt = Date.now();
      sendMessage.mockImplementation(async () => {
        const sent = msg("m-sent", "acc-kiki", sentAt);
        messages.mockResolvedValue({
          items: [sent, msg("m-reply", "des-a", sentAt + 1)],
          next_cursor: null,
        });
        return sent;
      });
      const { result } = renderHook(() => useThread("req-1", "acc-kiki"));
      await act(async () => {
        await vi.runOnlyPendingTimersAsync();
      });
      // False positive: `vi.waitFor` is vitest's util, not Testing Library's;
      // the act() wraps the send() state updates, which is required.
      // eslint-disable-next-line testing-library/no-unnecessary-act
      await act(async () => {
        const sendPromise = result.current.send("hi");
        await vi.waitFor(() => expect(sendMessage).toHaveBeenCalled());
        await sendPromise;
      });
      expect(result.current.typing).toBe(true);
      expect(result.current.messages.map((m) => m.id)).not.toContain("m-reply");
      await act(async () => {
        await vi.advanceTimersByTimeAsync(1700);
      });
      expect(result.current.typing).toBe(false);
      expect(result.current.messages.map((m) => m.id)).toContain("m-reply");
    } finally {
      vi.useRealTimers();
    }
  });

  it("marks failed sends and retries them (MI-18)", async () => {
    messages.mockResolvedValue({ items: [], next_cursor: null });
    sendMessage.mockRejectedValueOnce(new Error("boom"));
    const { result } = renderHook(() => useThread("req-1", "acc-kiki"));
    await waitFor(() => expect(result.current.loading).toBe(false));
    await act(() => result.current.send("will fail"));
    const failed = result.current.messages.find((m) => m.state === "failed");
    expect(failed).toBeTruthy();
    sendMessage.mockImplementation(async (_id: string, body: string) => {
      const sent = { ...msg("m-ok", "acc-kiki"), body };
      messages.mockResolvedValue({ items: [sent], next_cursor: null });
      return sent;
    });
    await act(() => result.current.retry(failed!));
    expect(result.current.messages.some((m) => m.state === "failed")).toBe(
      false,
    );
    expect(result.current.messages.map((m) => m.id)).toContain("m-ok");
  });
});

describe("useThread paging", () => {
  it("reads the next page after the last message, with no duplicate, and retries a failed one", async () => {
    messages
      .mockResolvedValueOnce({
        items: [msg("m1", "des-a"), msg("m2", "acc-kiki")],
        next_cursor: "c2",
      })
      .mockRejectedValueOnce(new Error("offline"))
      .mockResolvedValueOnce({
        items: [msg("m2", "acc-kiki"), msg("m3", "des-a")],
        next_cursor: null,
      });
    const { result } = renderHook(() => useThread("req-1", "acc-kiki"));
    await waitFor(() => expect(result.current.loading).toBe(false));
    expect(result.current.more.hasMore).toBe(true);

    act(() => result.current.more.loadMore());
    await waitFor(() => expect(result.current.more.loadMoreFailed).toBe(true));
    act(() => result.current.more.loadMore());
    await waitFor(() => expect(result.current.messages).toHaveLength(3));
    expect(messages).toHaveBeenLastCalledWith("req-1", "c2");
    expect(result.current.messages.map((m) => m.id)).toEqual([
      "m1",
      "m2",
      "m3",
    ]);
    expect(result.current.more.hasMore).toBe(false);
  });
});
