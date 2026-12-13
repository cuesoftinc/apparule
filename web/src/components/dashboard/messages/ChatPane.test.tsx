// Chat pane: every state of DM3 and what the footer is for each kind of chat.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { ApiError } from "@/lib/api";
import { stubIntersection } from "@/components/ui/test-intersection";
import type { ChatMessage, Conversation } from "@/models";
import type { ChatEntry } from "@/controllers/use-conversation";

const push = vi.fn();
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, back: vi.fn(), replace: vi.fn() }),
}));
const me = vi.hoisted(() => ({
  account: { id: "kiki", username: "kiki.adeyemi" } as Record<string, unknown>,
}));
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({ status: "signed_in", account: me.account }),
}));
const askReview = vi.hoisted(() => vi.fn());
vi.mock("@/models/repositories/moderation-repo", () => ({
  moderationRepo: { askRestrictionReview: askReview },
}));
const showToast = vi.fn();
vi.mock("../toast-context", () => ({
  useToasts: () => ({ showToast }),
  useOptionalToasts: () => ({ showToast }),
}));
const block = vi.fn().mockResolvedValue(undefined);
vi.mock("@/controllers/use-moderation", () => ({
  useReport: () => ({ submitting: false, fileReport: vi.fn() }),
  useBlock: () => ({ working: false, block }),
}));
vi.mock("@/controllers/use-shared-post", () => ({
  useSharedPost: () => ({ post: null, loading: false }),
}));
const useConversationMock = vi.fn();
vi.mock("@/controllers/use-conversation", () => ({
  useConversation: (...a: unknown[]) => useConversationMock(...a),
}));

import { hiddenConversations } from "@/lib/hidden-conversations";
import { ChatPane } from "./ChatPane";

const acc = (id: string, name: string) => ({
  id,
  username: id,
  display_name: name,
  avatar_url: null,
});
const nneka = acc("nneka", "Nneka Obi");

const conv = (over: Partial<Conversation> = {}): Conversation => ({
  id: "c1",
  kind: "direct",
  title: "Nneka Obi",
  locked: false,
  members: [
    { account: acc("kiki", "Kiki Adeyemi"), role: "member", state: "active" },
    { account: nneka, role: "member", state: "active" },
  ],
  ...over,
});

const msg = (
  id: string,
  body: string,
  mine: boolean,
  over: Partial<ChatMessage> = {},
): ChatEntry => ({
  mine,
  state: "sent",
  message: {
    id,
    conversation_id: "c1",
    kind: "text",
    body,
    created_at: new Date().toISOString(),
    deleted: false,
    sender: mine ? acc("kiki", "Kiki Adeyemi") : nneka,
    ...over,
  },
});

const controller = (over: Record<string, unknown> = {}) => ({
  conversation: conv(),
  entries: [
    msg("1", "Can you make it in ivory?", false),
    msg("2", "Yes, in five days.", true),
  ],
  loading: false,
  failed: false,
  stale: false,
  typing: false,
  reactions: {},
  hasEarlier: false,
  reload: vi.fn(),
  loadEarlier: vi.fn(),
  send: vi.fn().mockResolvedValue("sent"),
  retry: vi.fn().mockResolvedValue("sent"),
  removeMessage: vi.fn().mockResolvedValue(undefined),
  react: vi.fn(),
  accept: vi.fn().mockResolvedValue(undefined),
  decline: vi.fn().mockResolvedValue(undefined),
  setMuted: vi.fn().mockResolvedValue(undefined),
  addMembers: vi.fn(),
  removeMember: vi.fn().mockResolvedValue(undefined),
  ...over,
});

const show = (over: Record<string, unknown> = {}) => {
  const c = controller(over);
  useConversationMock.mockReturnValue(c);
  render(<ChatPane id="c1" />);
  return c;
};

beforeEach(() => {
  me.account = { id: "kiki", username: "kiki.adeyemi" };
  askReview.mockReset();
  useConversationMock.mockReset();
  push.mockReset();
  showToast.mockReset();
});

describe("ChatPane earlier messages", () => {
  afterEach(() => vi.unstubAllGlobals());

  it("loads the earlier page as the top of the thread scrolls in", async () => {
    const watch = stubIntersection();
    const c = show({ hasEarlier: true, earlier: "idle" });
    await watch.enter();
    expect(c.loadEarlier).toHaveBeenCalledTimes(1);
  });

  it("a failed earlier page shows Try Again, which asks again", async () => {
    stubIntersection();
    const c = show({ hasEarlier: true, earlier: "failed" });
    await userEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(c.loadEarlier).toHaveBeenCalledTimes(1);
  });

  it("shows nothing above the first message of a short thread", () => {
    stubIntersection();
    show({ hasEarlier: false });
    expect(screen.queryByTestId("chat-earlier")).toBeNull();
  });
});

describe("ChatPane", () => {
  it("default: header with status, the thread, the composer", () => {
    show();
    expect(
      screen.getByRole("heading", { name: "Nneka Obi" }),
    ).toBeInTheDocument();
    expect(screen.getByText("Active now")).toBeInTheDocument();
    expect(screen.getByText("Can you make it in ivory?")).toBeInTheDocument();
    expect(screen.getByText("Today")).toBeInTheDocument();
    expect(screen.getByRole("textbox", { name: "Message" })).toBeEnabled();
  });

  it("a restricted account reads but cannot write, and can ask for a review", async () => {
    me.account = {
      id: "kiki",
      username: "kiki.adeyemi",
      messaging_restricted_until: "2999-01-01T00:00:00Z",
    };
    askReview.mockResolvedValue(undefined);
    show();
    expect(screen.getByTestId("messaging-restricted")).toBeInTheDocument();
    expect(screen.getByTestId("restricted-composer")).toHaveAttribute(
      "data-locked",
    );
    expect(
      screen.getByRole("textbox", { name: "Messaging is restricted" }),
    ).toBeDisabled();
    expect(screen.queryByRole("textbox", { name: "Message" })).toBeNull();
    await userEvent.click(
      screen.getByRole("button", { name: "Ask for Review" }),
    );
    expect(askReview).toHaveBeenCalledTimes(1);
    await vi.waitFor(() =>
      expect(showToast).toHaveBeenCalledWith(
        expect.objectContaining({
          message: "We will take another look and tell you what we decide.",
        }),
      ),
    );
  });

  it("sends from the composer", async () => {
    const c = show();
    await userEvent.type(
      screen.getByRole("textbox", { name: "Message" }),
      "On my way{Enter}",
    );
    expect(c.send).toHaveBeenCalledWith("On my way", undefined, []);
  });

  it("Error with nothing saved asks to try again", async () => {
    const c = show({ failed: true, conversation: null, entries: [] });
    expect(screen.getByText("Couldn’t load this chat")).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(c.reload).toHaveBeenCalledOnce();
  });

  it("a 429 on a send toasts the slow-down line and anything else stays quiet", () => {
    show();
    const refused = useConversationMock.mock.calls.at(-1)![2] as (
      e: unknown,
    ) => void;
    showToast.mockClear();
    refused(new Error("offline"));
    expect(showToast).not.toHaveBeenCalled();
    refused(new ApiError("rate_limited", "Too many", 429));
    expect(showToast).toHaveBeenCalledWith({
      kind: "error",
      message: "You’re sending messages too fast. Wait a moment and try again.",
    });
  });

  it("a chat the API cannot find says so and leads back to Messages", async () => {
    show({ failed: true, gone: true, conversation: null, entries: [] });
    expect(screen.getByText("This chat isn’t available")).toBeInTheDocument();
    expect(screen.queryByText("Couldn’t load this chat")).toBeNull();
    await userEvent.click(
      screen.getByRole("button", { name: "Back to Messages" }),
    );
    expect(push).toHaveBeenCalledWith("/dashboard/messages");
  });

  it("a failed refresh keeps the saved messages under a banner", async () => {
    const c = show({ stale: true });
    expect(screen.getByText("Couldn’t load new messages")).toBeInTheDocument();
    expect(
      screen.getByText("Showing the messages we saved."),
    ).toBeInTheDocument();
    expect(screen.getByText("Can you make it in ivory?")).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(c.reload).toHaveBeenCalledOnce();
  });

  it("a failed send shows Not sent. Tap to retry and retries", async () => {
    const failed: ChatEntry = { ...msg("k1", "Hello", true), state: "failed" };
    const c = show({ entries: [failed] });
    await userEvent.click(screen.getByRole("button", { name: /Not sent/ }));
    expect(c.retry).toHaveBeenCalledWith("k1");
  });

  it("typing shows the dots", () => {
    show({ typing: true });
    expect(screen.getByTestId("typing-bubble")).toBeInTheDocument();
  });

  it("a request shows the Request bar, status and no composer, then Accept answers", async () => {
    const c = show({
      conversation: conv({ request: { from: nneka, state: "pending" } }),
      entries: [msg("1", "Is the Ankara suit available in my size?", false)],
    });
    expect(screen.getByText("Message request")).toBeInTheDocument();
    expect(
      screen.getByText("You do not follow each other"),
    ).toBeInTheDocument();
    expect(screen.queryByRole("textbox")).toBeNull();
    await userEvent.click(screen.getByRole("button", { name: "Accept" }));
    expect(c.accept).toHaveBeenCalledOnce();
  });

  it("Decline answers and leaves the chat", async () => {
    const c = show({
      conversation: conv({ request: { from: nneka, state: "pending" } }),
    });
    await userEvent.click(screen.getByRole("button", { name: "Decline" }));
    expect(c.decline).toHaveBeenCalledOnce();
    await vi.waitFor(() =>
      expect(push).toHaveBeenCalledWith("/dashboard/messages"),
    );
  });

  it("a request you sent says Request sent and Waiting for them to accept", () => {
    show({ conversation: conv({ request_sent: true }) });
    expect(screen.getByText("Request sent")).toBeInTheDocument();
    expect(screen.getByTestId("waiting-pill")).toHaveTextContent(
      "Waiting for them to accept",
    );
  });

  it("a group you left locks the composer with its reason", () => {
    show({
      conversation: conv({
        kind: "group",
        title: "Atelier Fans",
        locked: true,
      }),
    });
    const field = screen.getByRole("textbox");
    expect(field).toBeDisabled();
    expect(field).toHaveAttribute(
      "placeholder",
      "You’re no longer in this group",
    );
  });

  it("a chat you cannot write to says so", () => {
    show({ conversation: conv({ locked: true }) });
    expect(screen.getByRole("textbox")).toHaveAttribute(
      "placeholder",
      "You can’t message this account",
    );
  });

  it("a group header counts its members and opens Group Info, replacing the thread below the wide breakpoint", async () => {
    show({
      conversation: conv({
        kind: "group",
        title: "Atelier Fans",
        members: [
          {
            account: acc("kiki", "Kiki Adeyemi"),
            role: "member",
            state: "active",
          },
          {
            account: acc("kola", "Kola Studio"),
            role: "owner",
            state: "active",
          },
          {
            account: acc("chidi", "Chidi Okafor"),
            role: "member",
            state: "active",
          },
        ],
      }),
    });
    expect(screen.getByText("3 members")).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Group info" }));
    expect(
      screen.getByRole("region", { name: "Group info" }),
    ).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Back to chat" }));
    expect(screen.queryByRole("region", { name: "Group info" })).toBeNull();
  });

  it("Back returns to the inbox", async () => {
    show();
    await userEvent.click(screen.getByRole("button", { name: "Back" }));
    expect(push).toHaveBeenCalledWith("/dashboard/messages");
  });

  it("the options on a bubble open the actions and Reply fills the composer chip", async () => {
    const c = show();
    await userEvent.click(
      screen.getAllByRole("button", { name: "Message options" })[0]!,
    );
    // The menu's Reply is the last: each bubble also carries its own Reply control.
    await userEvent.click(
      screen.getAllByRole("button", { name: "Reply" }).at(-1)!,
    );
    expect(screen.getByTestId("reply-chip")).toHaveTextContent(
      "Replying to Nneka Obi",
    );
    await userEvent.type(
      screen.getByRole("textbox", { name: "Message" }),
      "Yes{Enter}",
    );
    expect(c.send).toHaveBeenCalledWith("Yes", "1", []);
  });

  it("each bubble has a Reply control that quotes it, for the keyboard", async () => {
    const c = show();
    const first = screen.getAllByRole("button", { name: "Reply" })[0]!;
    first.focus();
    await userEvent.keyboard("{Enter}");
    expect(screen.getByTestId("reply-chip")).toBeInTheDocument();
    await userEvent.type(
      screen.getByRole("textbox", { name: "Message" }),
      "Yes{Enter}",
    );
    expect(c.send).toHaveBeenCalledWith("Yes", "1", []);
  });

  it("Delete for Everyone on your own message calls the controller", async () => {
    const c = show();
    await userEvent.click(
      screen.getAllByRole("button", { name: "Message options" })[1]!,
    );
    await userEvent.click(
      screen.getByRole("button", { name: "Delete for Everyone" }),
    );
    expect(c.removeMessage).toHaveBeenCalledWith("2");
  });

  it("Report on a received message opens the Report dialog", async () => {
    show();
    await userEvent.click(
      screen.getAllByRole("button", { name: "Message options" })[0]!,
    );
    await userEvent.click(screen.getByRole("button", { name: "Report" }));
    expect(screen.getByTestId("report-dialog")).toHaveTextContent(
      "Report Message",
    );
  });

  it("the header menu offers View Profile, Report and Block, and Block opens the confirm", async () => {
    show();
    await userEvent.click(screen.getByRole("button", { name: "More options" }));
    expect(
      screen.getByRole("menuitem", { name: "View Profile" }),
    ).toHaveAttribute("href", "/dashboard/nneka");
    await userEvent.click(screen.getByRole("menuitem", { name: "Block" }));
    expect(screen.getByTestId("block-dialog")).toHaveTextContent(
      "Block Nneka Obi?",
    );
  });

  it("a direct Block from the header tells staff it came from this conversation", async () => {
    block.mockClear();
    show();
    await userEvent.click(screen.getByRole("button", { name: "More options" }));
    await userEvent.click(screen.getByRole("menuitem", { name: "Block" }));
    await userEvent.click(
      screen.getByRole("button", { name: "Block Nneka Obi" }),
    );
    expect(block).toHaveBeenCalledWith("nneka", {
      kind: "conversation",
      id: "c1",
    });
  });

  it("Report in the header menu reports the conversation", async () => {
    show();
    await userEvent.click(screen.getByRole("button", { name: "More options" }));
    await userEvent.click(screen.getByRole("menuitem", { name: "Report" }));
    expect(screen.getByTestId("report-dialog")).toHaveTextContent(
      "Report Conversation",
    );
  });

  it("Delete Conversation in the header menu hides a direct chat for the session", async () => {
    window.sessionStorage.clear();
    push.mockClear();
    show();
    await userEvent.click(screen.getByRole("button", { name: "More options" }));
    await userEvent.click(
      screen.getByRole("menuitem", { name: "Delete Conversation" }),
    );
    expect(hiddenConversations().has("c1")).toBe(true);
    expect(push).toHaveBeenCalledWith("/dashboard/messages");
  });

  it("chosen photos and the reply target go to send", async () => {
    const c = show();
    const file = new File([new Uint8Array(8)], "fabric.jpg", {
      type: "image/jpeg",
    });
    await userEvent.upload(screen.getByLabelText("Choose photos"), file);
    await userEvent.click(screen.getByRole("button", { name: "Send" }));
    expect(c.send).toHaveBeenCalledWith("", undefined, [file]);
  });

  it("a tap on the quote scrolls to the original", async () => {
    const scroll = vi.fn();
    HTMLElement.prototype.scrollIntoView = scroll;
    show({
      entries: [
        msg("1", "Can you make it in ivory?", false),
        msg("2", "Yes, in five days.", true, { reply_to_id: "1" }),
      ],
    });
    await userEvent.click(screen.getByTestId("reply-quote"));
    expect(scroll).toHaveBeenCalledOnce();
    expect(scroll.mock.contexts[0]).toHaveAttribute("id", "message-1");
  });
});
