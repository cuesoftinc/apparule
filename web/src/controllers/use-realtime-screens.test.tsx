// The screens that listen to the socket: a ping rereads, typing shows and
// clears, our own typing is throttled, and a polling screen slows down while
// the socket is up.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { act, renderHook, waitFor } from "@testing-library/react";
import type { RealtimeFrame } from "@/lib/realtime";

const socket = vi.hoisted(() => ({
  connected: false,
  handlers: new Set<(f: RealtimeFrame) => void>(),
  send: vi.fn(),
  rooms: [] as string[],
}));
vi.mock("./use-realtime", async (importActual) => {
  const actual = await importActual<typeof import("./use-realtime")>();
  const { useEffect } = await import("react");
  return {
    ...actual,
    useRealtimeConnected: () => socket.connected,
    useRealtimeFrames: (h: (f: RealtimeFrame) => void) => {
      useEffect(() => {
        socket.handlers.add(h);
        return () => void socket.handlers.delete(h);
      });
    },
    useLiveRoom: (id: string | null) => {
      if (id) socket.rooms.push(id);
    },
  };
});
vi.mock("@/lib/realtime", () => ({
  realtime: {
    send: (f: unknown) => socket.send(f),
    connected: () => socket.connected,
  },
}));

const messages = vi.hoisted(() => ({
  inbox: vi.fn(),
  unread: vi.fn(),
  get: vi.fn(),
  messages: vi.fn(),
  markRead: vi.fn(),
}));
vi.mock("@/models/repositories/messages-repo", () => ({
  messagesRepo: messages,
}));

import { useInbox, INBOX_POLL_MS } from "./use-inbox";
import { THREAD_POLL_MS, useConversation } from "./use-conversation";

const emit = (f: RealtimeFrame) =>
  act(() => {
    for (const h of [...socket.handlers]) h(f);
  });

beforeEach(() => {
  socket.connected = false;
  socket.handlers.clear();
  socket.send.mockReset().mockReturnValue(true);
  messages.inbox
    .mockReset()
    .mockResolvedValue({ items: [], next_cursor: null });
  messages.unread.mockReset().mockResolvedValue({ primary: 0, requests: 0 });
  messages.get.mockReset().mockResolvedValue({
    id: "c1",
    kind: "direct",
    locked: false,
    members: [],
  });
  messages.messages
    .mockReset()
    .mockResolvedValue({ items: [], next_cursor: null });
  messages.markRead.mockReset().mockResolvedValue(undefined);
});
afterEach(() => vi.useRealTimers());

describe("useInbox with the socket", () => {
  it("rereads on an inbox ping", async () => {
    const { result } = renderHook(() => useInbox("primary"));
    await waitFor(() => expect(result.current.loading).toBe(false));
    const before = messages.inbox.mock.calls.length;
    emit({ t: "inbox.updated", conversation_id: "c", message_id: "m" });
    await waitFor(() =>
      expect(messages.inbox.mock.calls.length).toBeGreaterThan(before),
    );
  });

  it("polls every 15 s while the socket is down and slows down while it is up", async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    messages.inbox.mockResolvedValue({
      items: [{ kind: "direct", id: "a", title: "a", unread: 0, muted: false }],
      next_cursor: null,
    });
    const { result, rerender } = renderHook(() => useInbox("primary"));
    await act(() => vi.advanceTimersByTimeAsync(0));
    expect(result.current.loading).toBe(false);
    let calls = messages.inbox.mock.calls.length;
    await act(() => vi.advanceTimersByTimeAsync(INBOX_POLL_MS));
    expect(messages.inbox.mock.calls.length).toBeGreaterThan(calls);
    socket.connected = true;
    rerender();
    await act(() => vi.advanceTimersByTimeAsync(0));
    calls = messages.inbox.mock.calls.length;
    await act(() => vi.advanceTimersByTimeAsync(INBOX_POLL_MS * 2));
    expect(messages.inbox.mock.calls.length).toBe(calls);
  });
});

describe("useConversation with the socket", () => {
  it("rereads on a ping for this conversation only", async () => {
    const { result } = renderHook(() => useConversation("c1", "kiki"));
    await waitFor(() => expect(result.current.loading).toBe(false));
    const before = messages.messages.mock.calls.length;
    emit({ t: "inbox.updated", conversation_id: "other", message_id: "m" });
    expect(messages.messages.mock.calls.length).toBe(before);
    emit({ t: "inbox.updated", conversation_id: "c1", message_id: "m" });
    await waitFor(() =>
      expect(messages.messages.mock.calls.length).toBeGreaterThan(before),
    );
  });

  it("shows typing from the socket and clears it when the sender goes quiet", async () => {
    const { result } = renderHook(() => useConversation("c1", "kiki"));
    await waitFor(() => expect(result.current.loading).toBe(false));
    expect(result.current.typing).toBe(false);
    vi.useFakeTimers({ shouldAdvanceTime: true });
    emit({ t: "typing", conversation_id: "c1", account_id: "nneka" });
    expect(result.current.typing).toBe(true);
    emit({ t: "typing", conversation_id: "elsewhere", account_id: "zed" });
    await act(() => vi.advanceTimersByTimeAsync(6_000));
    expect(result.current.typing).toBe(false);
  });

  it("sends our typing frame at most every three seconds", async () => {
    const { result } = renderHook(() => useConversation("c1", "kiki"));
    await waitFor(() => expect(result.current.loading).toBe(false));
    vi.useFakeTimers({ shouldAdvanceTime: true });
    vi.setSystemTime(new Date("2026-12-09T10:00:00Z"));
    act(() => {
      result.current.notifyTyping();
      result.current.notifyTyping();
    });
    expect(socket.send).toHaveBeenCalledTimes(1);
    expect(socket.send).toHaveBeenCalledWith({
      t: "typing",
      conversation_id: "c1",
    });
    vi.setSystemTime(new Date("2026-12-09T10:00:03.500Z"));
    act(() => result.current.notifyTyping());
    expect(socket.send).toHaveBeenCalledTimes(2);
  });

  it("keeps polling at five seconds while the socket is down", async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    renderHook(() => useConversation("c1", "kiki"));
    await act(() => vi.advanceTimersByTimeAsync(0));
    const calls = messages.messages.mock.calls.length;
    await act(() => vi.advanceTimersByTimeAsync(THREAD_POLL_MS));
    expect(messages.messages.mock.calls.length).toBeGreaterThan(calls);
  });
});
