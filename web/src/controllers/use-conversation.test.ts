// Conversation controller: load, optimistic send with rollback and retry,
// request_pending, saved messages on a failed refresh, delete, accept.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, renderHook, waitFor } from "@testing-library/react";
import { ApiError } from "@/lib/api";
import type { ChatMessage, Conversation } from "@/models";

const repo = vi.hoisted(() => ({
  get: vi.fn(),
  messages: vi.fn(),
  send: vi.fn(),
  markRead: vi.fn(),
  deleteMessage: vi.fn(),
  accept: vi.fn(),
  decline: vi.fn(),
  patch: vi.fn(),
  addMembers: vi.fn(),
  removeMember: vi.fn(),
  react: vi.fn(),
  unreact: vi.fn(),
}));
vi.mock("@/models/repositories/messages-repo", () => ({ messagesRepo: repo }));

import { useConversation } from "./use-conversation";

const acc = (id: string) => ({
  id,
  username: id,
  display_name: id,
  avatar_url: null,
});
const conv: Conversation = {
  id: "c1",
  kind: "direct",
  locked: false,
  members: [
    { account: acc("kiki"), role: "member", state: "active" },
    { account: acc("nneka"), role: "member", state: "active" },
  ],
};
const m = (id: string, from: string, body: string): ChatMessage => ({
  id,
  conversation_id: "c1",
  kind: "text",
  body,
  sender: acc(from),
  created_at: "2026-12-06T10:00:00Z",
  deleted: false,
});

let seq = 0;
const cid = () => `c-${++seq}`;
/** One id per mounted hook, never a new one per render. */
const mount = () => {
  const id = cid();
  return renderHook(() => useConversation(id, "kiki"));
};

beforeEach(() => {
  Object.values(repo).forEach((f) => f.mockReset());
  repo.get.mockResolvedValue(conv);
  repo.messages.mockResolvedValue({
    items: [m("2", "kiki", "Yes"), m("1", "nneka", "Hi")],
    next_cursor: null,
  });
  repo.markRead.mockResolvedValue(undefined);
});

describe("useConversation", () => {
  it("loads the conversation and the messages oldest first, and marks them read", async () => {
    repo.messages.mockResolvedValue({
      items: [m("2", "nneka", "Love it"), m("1", "kiki", "Hi")],
      next_cursor: null,
    });
    const { result } = mount();
    expect(result.current.loading).toBe(true);
    await waitFor(() => expect(result.current.loading).toBe(false));
    expect(result.current.entries.map((e) => e.message.id)).toEqual(["1", "2"]);
    expect(result.current.entries.map((e) => e.mine)).toEqual([true, false]);
    expect(repo.markRead).toHaveBeenCalledWith(
      expect.stringMatching(/^c-/),
      "2",
    );
  });

  it("does not mark read a thread whose last message is yours", async () => {
    repo.messages.mockResolvedValue({
      items: [m("2", "kiki", "Yes")],
      next_cursor: null,
    });
    const { result } = mount();
    await waitFor(() => expect(result.current.loading).toBe(false));
    expect(repo.markRead).not.toHaveBeenCalled();
  });

  it("a load that fails with nothing saved is failed", async () => {
    repo.get.mockRejectedValue(new Error("down"));
    const { result } = mount();
    await waitFor(() => expect(result.current.failed).toBe(true));
    expect(result.current.loading).toBe(false);
  });

  it("a refresh that fails keeps the saved messages and marks the thread stale", async () => {
    const { result } = mount();
    await waitFor(() => expect(result.current.loading).toBe(false));
    repo.get.mockRejectedValue(new Error("down"));
    await act(() => result.current.reload());
    expect(result.current.stale).toBe(true);
    expect(result.current.entries).toHaveLength(2);
    expect(result.current.failed).toBe(false);
  });

  it("send shows the bubble at once, then swaps in the saved message with the same key", async () => {
    let resolve!: (v: ChatMessage) => void;
    repo.send.mockReturnValue(new Promise<ChatMessage>((r) => (resolve = r)));
    const { result } = mount();
    await waitFor(() => expect(result.current.loading).toBe(false));
    let sent!: Promise<unknown>;
    act(() => {
      sent = result.current.send("  Great  ");
    });
    const last = () => result.current.entries.at(-1)!;
    expect(last()).toMatchObject({ state: "sending", mine: true });
    expect(last().message.body).toBe("Great");
    await act(async () => {
      resolve(m("3", "kiki", "Great"));
      await sent;
    });
    expect(result.current.entries.map((e) => e.message.id)).toEqual([
      "1",
      "2",
      "3",
    ]);
    expect(result.current.entries.at(-1)!.state).toBe("sent");
    const [, body, key] = repo.send.mock.calls[0]!;
    expect(body).toEqual({ kind: "text", body: "Great" });
    expect(typeof key).toBe("string");
  });

  it("a 429 on a send tells the screen to slow down and keeps the failed bubble", async () => {
    const refused = vi.fn();
    repo.send.mockRejectedValueOnce(
      new ApiError("rate_limited", "Too many", 429, undefined, undefined, 20),
    );
    const id = cid();
    const { result } = renderHook(() => useConversation(id, "kiki", refused));
    await waitFor(() => expect(result.current.loading).toBe(false));
    await act(async () => {
      expect(await result.current.send("Hello")).toBe("failed");
    });
    expect(refused).toHaveBeenCalledWith(
      expect.objectContaining({ status: 429 }),
    );
    expect(result.current.entries.at(-1)!.state).toBe("failed");
  });

  it("a chat the API cannot find is gone, not a failed read", async () => {
    repo.get.mockRejectedValue(new ApiError("not_found", "Gone", 404));
    const { result } = mount();
    await waitFor(() => expect(result.current.failed).toBe(true));
    expect(result.current.gone).toBe(true);
  });

  it("a failed send keeps the bubble as failed, and retry reuses the key", async () => {
    repo.send.mockRejectedValueOnce(new Error("offline"));
    const { result } = mount();
    await waitFor(() => expect(result.current.loading).toBe(false));
    await act(async () => {
      expect(await result.current.send("Hello")).toBe("failed");
    });
    const failed = result.current.entries.at(-1)!;
    expect(failed.state).toBe("failed");
    repo.send.mockResolvedValueOnce(m("9", "kiki", "Hello"));
    await act(async () => {
      expect(await result.current.retry(failed.message.id)).toBe("sent");
    });
    expect(repo.send.mock.calls[1]![2]).toBe(repo.send.mock.calls[0]![2]);
    expect(result.current.entries.at(-1)!.message.id).toBe("9");
  });

  it("request_pending drops the bubble and reports it", async () => {
    repo.send.mockRejectedValueOnce(
      new ApiError("request_pending", "wait", 409),
    );
    const { result } = mount();
    await waitFor(() => expect(result.current.loading).toBe(false));
    await act(async () => {
      expect(await result.current.send("Hello?")).toBe("request_pending");
    });
    expect(result.current.entries).toHaveLength(2);
  });

  it("delete for everyone turns the message into a tombstone", async () => {
    repo.deleteMessage.mockResolvedValue(undefined);
    const { result } = mount();
    await waitFor(() => expect(result.current.loading).toBe(false));
    await act(() => result.current.removeMessage("2"));
    expect(result.current.entries[1]!.message).toMatchObject({
      deleted: true,
      body: null,
    });
  });

  it("a reaction is saved, and the same one again takes it back", async () => {
    repo.react.mockResolvedValue(undefined);
    repo.unreact.mockResolvedValue(undefined);
    const { result } = mount();
    await waitFor(() => expect(result.current.loading).toBe(false));
    act(() => result.current.react("1", "🔥"));
    expect(result.current.reactions).toEqual({ "1": "🔥" });
    expect(repo.react).toHaveBeenCalledWith(expect.any(String), "1", "🔥");
    act(() => result.current.react("1", "🔥"));
    expect(result.current.reactions).toEqual({});
    expect(repo.unreact).toHaveBeenCalledWith(expect.any(String), "1");
  });

  it("a refused reaction is put back", async () => {
    repo.react.mockRejectedValue(new Error("down"));
    const { result } = mount();
    await waitFor(() => expect(result.current.loading).toBe(false));
    act(() => result.current.react("1", "🔥"));
    await waitFor(() => expect(result.current.reactions).toEqual({}));
  });

  it("reads the viewer's saved reactions off the messages", async () => {
    repo.messages.mockResolvedValue({
      items: [{ ...m("1", "nneka", "hello"), my_reaction: "❤️" }],
      next_cursor: null,
    });
    const { result } = mount();
    await waitFor(() => expect(result.current.loading).toBe(false));
    expect(result.current.reactions).toEqual({ "1": "❤️" });
  });

  it("accept stores the conversation without the request", async () => {
    repo.accept.mockResolvedValue({ ...conv, request: undefined });
    const { result } = mount();
    await waitFor(() => expect(result.current.loading).toBe(false));
    await act(() => result.current.accept());
    expect(repo.accept).toHaveBeenCalledOnce();
    expect(result.current.conversation?.request).toBeUndefined();
  });

  it("typing follows the conversation", async () => {
    repo.get.mockResolvedValue({ ...conv, typing: ["nneka"] });
    const { result } = mount();
    await waitFor(() => expect(result.current.loading).toBe(false));
    expect(result.current.typing).toBe(true);
  });

  it("earlier messages are prepended from the before cursor", async () => {
    repo.messages
      .mockResolvedValueOnce({
        items: [m("2", "kiki", "Yes")],
        next_cursor: "2",
      })
      .mockResolvedValue({ items: [m("1", "nneka", "Hi")], next_cursor: null });
    const { result } = mount();
    await waitFor(() => expect(result.current.loading).toBe(false));
    expect(result.current.hasEarlier).toBe(true);
    await act(() => result.current.loadEarlier());
    expect(result.current.entries.map((e) => e.message.id)).toEqual(["1", "2"]);
    expect(result.current.hasEarlier).toBe(false);
  });
});
