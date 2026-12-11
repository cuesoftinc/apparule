// Mock messaging — api.md §2.8 and D70 to D72 as the web mock serves them.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { MockApiError } from "./http";
import {
  acceptRequest,
  addMembers,
  conversationView,
  createConversation,
  declineRequest,
  deleteMessage,
  inbox,
  listMessages,
  markRead,
  patchConversation,
  recipients,
  redactLinks,
  removeMember,
  sendMessage,
  setReaction,
  unreadCounts,
} from "./messages-store";
import { resetStore } from "./store";
import type { MockStore } from "./store";

const VIEWER = "kiki.adeyemi";
let store: MockStore;

beforeEach(() => {
  store = resetStore();
});

const fail = (fn: () => unknown): MockApiError => {
  try {
    fn();
  } catch (e) {
    if (e instanceof MockApiError) return e;
    throw e;
  }
  throw new Error("expected a MockApiError");
};

describe("inbox", () => {
  it("Primary lists chats, groups and order threads newest first", () => {
    const rows = inbox(store, VIEWER, "primary");
    const kinds = rows.map((r) => r.kind);
    expect(kinds).toContain("direct");
    expect(kinds).toContain("group");
    expect(kinds).toContain("order");
    const times = rows.map((r) => new Date(r.last_message!.at).getTime());
    expect(times).toEqual([...times].sort((a, b) => b - a));
    expect(rows.map((r) => r.title)).toContain("Nneka Obi");
  });

  it("an order row carries the order card and the thread id is the request id", () => {
    const order = inbox(store, VIEWER, "primary").find(
      (r) => r.kind === "order" && r.order?.price,
    )!;
    expect(order.id).toBe(order.order!.request_id);
    expect(order.order!.order_number).toMatch(/^APR-/);
    expect(order.last_message!.preview).toMatch(/^[A-Z][a-z ]+ · [₦£$€]/);
  });

  it("Requests lists only requested conversations and never an order row", () => {
    const rows = inbox(store, VIEWER, "requests");
    expect(rows.map((r) => r.title).sort()).toEqual([
      "Femi Adeyemi",
      "Tolu Adeyemi",
    ]);
    expect(rows.every((r) => r.kind === "direct")).toBe(true);
  });

  it("a group preview leads with the sender's first name", () => {
    const fans = inbox(store, VIEWER, "primary").find(
      (r) => r.title === "Atelier Fans",
    )!;
    expect(fans.last_message!.preview).toBe("Chidi: I can bring the fabric");
  });

  it("unread counts rows with something unread, per folder", () => {
    expect(unreadCounts(store, VIEWER)).toEqual({ primary: 2, requests: 1 });
    markRead(store, "conv-nneka", VIEWER);
    expect(unreadCounts(store, VIEWER).primary).toBe(1);
  });
});

describe("messages", () => {
  it("before pages older newest first, with a cursor to the next page", () => {
    const page = listMessages(store, "conv-nneka", VIEWER, { limit: 2 });
    expect(page.items.map((m) => m.kind)).toEqual(["story_reply", "text"]);
    expect(page.next_cursor).toBe(page.items.at(-1)!.id);
    const older = listMessages(store, "conv-nneka", VIEWER, {
      limit: 2,
      before: page.next_cursor!,
    });
    expect(older.items).toHaveLength(1);
    expect(older.next_cursor).toBeNull();
  });

  it("after catches up oldest first", () => {
    const all = listMessages(store, "conv-nneka", VIEWER, { limit: 50 });
    const first = all.items.at(-1)!;
    const caught = listMessages(store, "conv-nneka", VIEWER, {
      limit: 50,
      after: first.id,
    });
    expect(caught.items.map((m) => m.kind)).toEqual(["text", "story_reply"]);
  });

  it("sending appends the message and a scripted reply lands after the typing pulse", () => {
    vi.useFakeTimers();
    try {
      const sent = sendMessage(store, "conv-nneka", VIEWER, {
        kind: "text",
        body: "Great, thank you",
      });
      expect(sent.sender?.username).toBe(VIEWER);
      expect(conversationView(store, "conv-nneka", VIEWER).typing).toBeTruthy();
      const now = () =>
        listMessages(store, "conv-nneka", VIEWER, { limit: 50 }).items;
      expect(now()[0]!.body).toBe("Great, thank you");
      vi.advanceTimersByTime(2000);
      expect(now()[0]!.sender?.username).toBe("nnekaobi");
      expect(
        conversationView(store, "conv-nneka", VIEWER).typing,
      ).toBeUndefined();
    } finally {
      vi.useRealTimers();
    }
  });

  it("a message is 1 to 1000 characters", () => {
    expect(
      fail(() =>
        sendMessage(store, "conv-nneka", VIEWER, { kind: "text", body: "  " }),
      ).code,
    ).toBe("validation_failed");
    expect(
      fail(() =>
        sendMessage(store, "conv-nneka", VIEWER, {
          kind: "text",
          body: "x".repeat(1001),
        }),
      ).status,
    ).toBe(422);
  });

  it("delete for everyone leaves a tombstone, only for the sender", () => {
    const own = listMessages(store, "conv-nneka", VIEWER, {
      limit: 50,
    }).items.find((m) => m.sender?.username === VIEWER)!;
    deleteMessage(store, "conv-nneka", own.id, VIEWER);
    const after = listMessages(store, "conv-nneka", VIEWER, {
      limit: 50,
    }).items.find((m) => m.id === own.id)!;
    expect(after).toMatchObject({ deleted: true, body: null });
    const theirs = listMessages(store, "conv-nneka", VIEWER, {
      limit: 50,
    }).items.find((m) => m.sender?.username === "nnekaobi")!;
    expect(
      fail(() => deleteMessage(store, "conv-nneka", theirs.id, VIEWER)).code,
    ).toBe("not_found");
  });

  it("a reaction is kept as my_reaction until it is taken back", () => {
    const first = listMessages(store, "conv-nneka", VIEWER, { limit: 50 })
      .items[0]!;
    setReaction(store, "conv-nneka", first.id, VIEWER, "🔥");
    const read = () =>
      listMessages(store, "conv-nneka", VIEWER, { limit: 50 }).items.find(
        (m) => m.id === first.id,
      )!;
    expect(read().my_reaction).toBe("🔥");
    setReaction(store, "conv-nneka", first.id, VIEWER, null);
    expect(read().my_reaction).toBeUndefined();
    expect(
      fail(() => setReaction(store, "conv-nneka", "nope", VIEWER, "🔥")).code,
    ).toBe("not_found");
  });

  it("another account has no access to the conversation", () => {
    expect(
      fail(() => conversationView(store, "conv-nneka", "amara.designs")).status,
    ).toBe(404);
  });
});

describe("requests (D71)", () => {
  it("a link in a request reads [link removed] until accepted", () => {
    expect(redactLinks("see https://pay.example.com/x or a@b.com")).toBe(
      "see [link removed] or [link removed]",
    );
    expect(redactLinks("Do you ship to London?")).toBe(
      "Do you ship to London?",
    );
  });

  it("the conversation carries the request and is not locked", () => {
    const conv = conversationView(store, "conv-request-tolu", VIEWER);
    expect(conv.request).toMatchObject({
      state: "pending",
      from: { username: "toluadeyemi" },
    });
    expect(conv.locked).toBe(false);
  });

  it("accept moves it to Primary", () => {
    acceptRequest(store, "conv-request-tolu", VIEWER);
    expect(
      inbox(store, VIEWER, "primary").some((r) => r.id === "conv-request-tolu"),
    ).toBe(true);
    expect(
      inbox(store, VIEWER, "requests").some(
        (r) => r.id === "conv-request-tolu",
      ),
    ).toBe(false);
    expect(
      conversationView(store, "conv-request-tolu", VIEWER).request,
    ).toBeUndefined();
  });

  it("decline hides it", () => {
    declineRequest(store, "conv-request-femi", VIEWER);
    expect(
      inbox(store, VIEWER, "requests").some(
        (r) => r.id === "conv-request-femi",
      ),
    ).toBe(false);
  });

  it("answering something that is not a request is a 404", () => {
    expect(fail(() => acceptRequest(store, "conv-nneka", VIEWER)).status).toBe(
      404,
    );
  });

  it("a reply by the recipient accepts", () => {
    sendMessage(store, "conv-request-tolu", VIEWER, {
      kind: "text",
      body: "Yes, it is.",
    });
    expect(
      conversationView(store, "conv-request-tolu", VIEWER).request,
    ).toBeUndefined();
  });

  it("the sender's chat holds one message until accepted", () => {
    const conv = conversationView(store, "conv-sent-ada", VIEWER);
    expect(conv.request_sent).toBe(true);
    expect(
      fail(() =>
        sendMessage(store, "conv-sent-ada", VIEWER, {
          kind: "text",
          body: "Hello?",
        }),
      ).code,
    ).toBe("request_pending");
  });

  it("writing to someone you already have a chat with reuses it", () => {
    const { conversation, created } = createConversation(store, VIEWER, {
      members: ["acc-toluadeyemi"],
      message: { kind: "text", body: "Hi Tolu" },
    });
    expect(created).toBe(false);
    expect(conversation.id).toBe("conv-request-tolu");
  });
});

describe("conversations and groups", () => {
  it("a direct chat is idempotent by pair", () => {
    const first = createConversation(store, VIEWER, {
      members: ["acc-nnekaobi"],
    });
    expect(first.created).toBe(false);
    expect(first.conversation.id).toBe("conv-nneka");
  });

  it("two or more others make a group the viewer owns", () => {
    const { conversation, created } = createConversation(store, VIEWER, {
      members: ["acc-emekaeze", "acc-femiadeyemi"],
      title: "Fittings",
    });
    expect(created).toBe(true);
    expect(conversation).toMatchObject({ kind: "group", title: "Fittings" });
    expect(
      conversation.members.find((m) => m.account.username === VIEWER)?.role,
    ).toBe("owner");
  });

  it("a group past 32 people is conversation_full", () => {
    const many = Array.from({ length: 32 }, (_, i) => `acc-u${i}`);
    expect(
      fail(() => createConversation(store, VIEWER, { members: many })).code,
    ).toBe("conversation_full");
  });

  it("an unknown account is messaging_unavailable", () => {
    expect(
      fail(() => createConversation(store, VIEWER, { members: ["acc-nobody"] }))
        .code,
    ).toBe("messaging_unavailable");
  });

  it("only the owner renames, anyone mutes", () => {
    expect(
      fail(() =>
        patchConversation(store, "conv-atelier-fans", VIEWER, { title: "X" }),
      ).status,
    ).toBe(403);
    const muted = patchConversation(store, "conv-atelier-fans", VIEWER, {
      muted_until: "2099-01-01T00:00:00.000Z",
    });
    expect(muted.muted_until).toBeTruthy();
    expect(
      patchConversation(store, "conv-atelier-fans", VIEWER, {
        muted_until: null,
      }).muted_until,
    ).toBeNull();
  });

  it("leaving locks the group and keeps the history", () => {
    removeMember(store, "conv-atelier-fans", VIEWER, "acc-kiki");
    const conv = conversationView(store, "conv-atelier-fans", VIEWER);
    expect(conv.locked).toBe(true);
    expect(
      fail(() =>
        sendMessage(store, "conv-atelier-fans", VIEWER, {
          kind: "text",
          body: "hi",
        }),
      ).code,
    ).toBe("messaging_unavailable");
    expect(
      listMessages(store, "conv-atelier-fans", VIEWER, { limit: 50 }).items[0]!
        .body,
    ).toBe("You left the group");
  });

  it("a non-owner cannot add or remove people", () => {
    expect(
      fail(() =>
        addMembers(store, "conv-atelier-fans", VIEWER, ["acc-emekaeze"]),
      ).status,
    ).toBe(403);
  });

  it("the owner adds and removes", () => {
    const { conversation } = createConversation(store, VIEWER, {
      members: ["acc-emekaeze", "acc-femiadeyemi"],
      title: "Fittings",
    });
    const added = addMembers(store, conversation.id, VIEWER, [
      "acc-tundebello",
    ]);
    expect(added.members.filter((m) => m.state === "active")).toHaveLength(4);
    removeMember(store, conversation.id, VIEWER, "acc-tundebello");
    const after = conversationView(store, conversation.id, VIEWER);
    expect(after.members.filter((m) => m.state === "active")).toHaveLength(3);
  });
});

describe("recipients", () => {
  it("an empty search lists the people you follow", () => {
    const names = recipients(store, VIEWER, "").map(
      (r) => r.account.display_name,
    );
    expect(names).toContain("Tunde Bello");
    expect(names).not.toContain("Tolu Adeyemi");
  });

  it("a name search reaches people you do not follow", () => {
    const hits = recipients(store, VIEWER, "tolu");
    expect(hits).toHaveLength(1);
    expect(hits[0]!.you_follow).toBe(false);
  });
});

describe("photos and quoted replies", () => {
  const upload = () => store.uploadMedia("aGk=", "image/jpeg").id;

  it("an image message carries its photos in order and the first as image_url", () => {
    const ids = [upload(), upload(), upload()];
    const sent = sendMessage(store, "conv-nneka", VIEWER, {
      kind: "image",
      media_ids: ids,
      body: "the fabric",
    });
    expect(sent.kind).toBe("image");
    expect(sent.attachments?.map((a) => a.id)).toEqual(ids);
    expect(sent.image_url).toBe(`/api/mock/v1/media/${ids[0]}`);
    const read = listMessages(store, "conv-nneka", VIEWER, { limit: 50 });
    expect(read.items.find((m) => m.id === sent.id)?.attachments).toHaveLength(
      3,
    );
  });

  it("refuses no photos, eleven photos, a repeated photo and a photo that was never uploaded", () => {
    const one = upload();
    for (const media_ids of [
      [],
      Array.from({ length: 11 }, upload),
      [one, one],
    ]) {
      expect(
        fail(() =>
          sendMessage(store, "conv-nneka", VIEWER, {
            kind: "image",
            media_ids,
          }),
        ).status,
      ).toBe(422);
    }
    expect(
      fail(() =>
        sendMessage(store, "conv-nneka", VIEWER, {
          kind: "image",
          media_ids: ["med-missing"],
        }),
      ).status,
    ).toBe(404);
  });

  it("deleting an image message erases its photos", () => {
    const sent = sendMessage(store, "conv-nneka", VIEWER, {
      kind: "image",
      media_ids: [upload()],
    });
    deleteMessage(store, "conv-nneka", sent.id, VIEWER);
    const gone = listMessages(store, "conv-nneka", VIEWER, {
      limit: 50,
    }).items.find((m) => m.id === sent.id);
    expect(gone?.attachments).toBeUndefined();
    expect(gone?.image_url).toBeUndefined();
  });

  it("a reply carries a quote of the original, a photo reads as Photo, and a stranger's message is refused", () => {
    const photo = sendMessage(store, "conv-nneka", VIEWER, {
      kind: "image",
      media_ids: [upload()],
    });
    const reply = sendMessage(store, "conv-nneka", VIEWER, {
      kind: "text",
      body: "what do you think",
      reply_to_id: photo.id,
    });
    expect(reply.reply_to).toMatchObject({
      id: photo.id,
      kind: "image",
      preview: "Photo",
      deleted: false,
    });
    deleteMessage(store, "conv-nneka", photo.id, VIEWER);
    const after = listMessages(store, "conv-nneka", VIEWER, {
      limit: 50,
    }).items.find((m) => m.id === reply.id);
    expect(after?.reply_to).toMatchObject({ deleted: true, preview: "" });
    expect(
      fail(() =>
        sendMessage(store, "conv-nneka", VIEWER, {
          kind: "text",
          body: "x",
          reply_to_id: "msg-elsewhere",
        }),
      ).status,
    ).toBe(422);
  });
});
