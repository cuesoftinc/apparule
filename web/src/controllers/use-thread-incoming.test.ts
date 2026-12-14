// A message the other party sends shows in the open order thread without a reload.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, renderHook, waitFor } from "@testing-library/react";
import type { RealtimeFrame } from "@/lib/realtime";

const messages = vi.fn();
let onFrame: (frame: RealtimeFrame) => void = () => undefined;
vi.mock("@/models/repositories/messages-repo", () => ({
  messagesRepo: { uploadPhotos: vi.fn() },
}));
vi.mock("@/models/repositories/orders-repo", () => ({
  ordersRepo: {
    messages: (...a: unknown[]) => messages(...a),
    sendMessage: vi.fn(),
  },
}));
vi.mock("./use-realtime", () => ({
  pollEvery: (_connected: boolean, ownMs: number) => ownMs,
  useRealtimeConnected: () => true,
  useRealtimeFrames: (handler: (frame: RealtimeFrame) => void) => {
    onFrame = handler;
  },
}));

import { useThread } from "./use-thread";

const msg = (id: string, author: string) => ({
  id,
  request_id: "req-1",
  author_id: author,
  body: `body-${id}`,
  image_url: null,
  created_at: new Date().toISOString(),
});

beforeEach(() => messages.mockReset());

describe("useThread incoming messages", () => {
  it("a socket ping for the order adds the new message, once", async () => {
    messages.mockResolvedValue({
      items: [msg("m1", "cust")],
      next_cursor: null,
    });
    const { result } = renderHook(() => useThread("req-1", "des-a"));
    await waitFor(() => expect(result.current.loading).toBe(false));
    expect(result.current.messages.map((m) => m.id)).toEqual(["m1"]);

    messages.mockResolvedValue({
      items: [msg("m1", "cust"), msg("m2", "cust")],
      next_cursor: null,
    });
    await act(async () =>
      onFrame({
        t: "inbox.updated",
        conversation_id: "req-1",
        message_id: "m2",
      }),
    );
    await waitFor(() =>
      expect(result.current.messages.map((m) => m.id)).toEqual(["m1", "m2"]),
    );

    await act(async () =>
      onFrame({
        t: "inbox.updated",
        conversation_id: "req-1",
        message_id: "m2",
      }),
    );
    await waitFor(() => expect(messages).toHaveBeenCalledTimes(3));
    expect(result.current.messages).toHaveLength(2);
  });

  it("ignores a ping for another conversation", async () => {
    messages.mockResolvedValue({
      items: [msg("m1", "cust")],
      next_cursor: null,
    });
    const { result } = renderHook(() => useThread("req-1", "des-a"));
    await waitFor(() => expect(result.current.loading).toBe(false));
    await act(async () =>
      onFrame({
        t: "inbox.updated",
        conversation_id: "other",
        message_id: "x",
      }),
    );
    expect(messages).toHaveBeenCalledTimes(1);
  });
});
