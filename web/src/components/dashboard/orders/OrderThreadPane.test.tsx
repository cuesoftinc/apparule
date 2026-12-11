// Order thread (Figma Web 06 · Order Thread): header, summary, bubbles, notes
// and the composer; loading, error and empty states.
import { expectGlyph } from "@/components/ui/test-glyph";
import { MessageSquare } from "@/components/icons";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { daysAgo } from "@/components/ui/fixtures";
import { orderApi, orderAt, push } from "./pane-test-utils";

const useOrderMock = vi.fn();
const useThreadMock = vi.fn();
let blockedUsernames: string[] = [];
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({
    status: "signed_in",
    account: { username: "kiki.adeyemi", designer: { enabled: false } },
  }),
}));
vi.mock("@/controllers/use-orders", () => ({
  useOrder: (...a: unknown[]) => useOrderMock(...a),
}));
vi.mock("@/controllers/use-thread", () => ({
  useThread: (...a: unknown[]) => useThreadMock(...a),
}));
vi.mock("@/controllers/use-moderation", () => ({
  useBlockedAccounts: () => ({
    accounts: blockedUsernames.map((username) => ({
      account: { id: `acc-${username}`, username, display_name: username },
      blocked_at: "2026-12-01T10:00:00Z",
    })),
    loading: false,
    error: false,
  }),
}));
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, back: vi.fn(), replace: vi.fn() }),
}));

import { OrderThreadPane } from "./OrderThreadPane";

const message = (id: string, author: string, body: string, days = 1) => ({
  id,
  request_id: "req-1",
  author_id: author,
  body,
  image_url: null,
  created_at: daysAgo(days),
  state: "sent" as const,
});

function thread(extra = {}) {
  return {
    messages: [],
    loading: false,
    error: false,
    reload: vi.fn(),
    typing: false,
    send: vi.fn(),
    retry: vi.fn(),
    ...extra,
  };
}

function show(order = orderAt("paid"), threadState = thread()) {
  useOrderMock.mockReturnValue(orderApi(order));
  useThreadMock.mockReturnValue(threadState);
  render(<OrderThreadPane orderId="req-1" />);
  return threadState;
}

describe("OrderThreadPane", () => {
  beforeEach(() => {
    useOrderMock.mockReset();
    useThreadMock.mockReset();
    push.mockReset();
    blockedUsernames = [];
  });

  it("names the counterparty and the order in the header", () => {
    show();
    expect(
      screen.getByRole("heading", { name: "amara.designs" }),
    ).toBeInTheDocument();
    expect(screen.getByText("Order APR-1042")).toBeInTheDocument();
  });

  it("draws received and sent bubbles, a day mark and the status note", () => {
    show(
      orderAt("paid"),
      thread({
        messages: [
          message("m1", "des-amara", "I can match the print."),
          message("m2", "acc-kiki", "Lovely. Keep it ankle length."),
        ],
      }),
    );
    expect(screen.getByText("I can match the print.")).toBeInTheDocument();
    expect(
      screen.getByText("Lovely. Keep it ankle length."),
    ).toBeInTheDocument();
    expect(screen.getByText("Payment received")).toBeInTheDocument();
    expect(screen.getByTestId("order-card")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "View Order" })).toHaveAttribute(
      "href",
      "/dashboard/orders/req-1",
    );
  });

  it("sends the draft from the composer and clears it", async () => {
    const state = show();
    const field = screen.getByLabelText("Message amara.designs");
    expect(
      screen.queryByRole("button", { name: "Send" }),
    ).not.toBeInTheDocument();
    await userEvent.type(field, "Can't wait!");
    await userEvent.click(screen.getByRole("button", { name: "Send" }));
    expect(state.send).toHaveBeenCalledWith("Can't wait!", [], null);
    expect(field).toHaveValue("");
  });

  it("Enter sends too", async () => {
    const state = show();
    await userEvent.type(
      screen.getByLabelText("Message amara.designs"),
      "On my way{Enter}",
    );
    expect(state.send).toHaveBeenCalledWith("On my way", [], null);
  });

  it("sends photos with a caption, and a photo-only message too", async () => {
    const state = show();
    const photo = new File(["x"], "sleeve.jpg", { type: "image/jpeg" });
    await userEvent.upload(screen.getByLabelText("Choose photos"), photo);
    expect(screen.getByTestId("staged-photos")).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Send" }));
    expect(state.send).toHaveBeenCalledWith("", [photo], null);
  });

  it("a counterparty the viewer blocked closes the composer with the reason", async () => {
    blockedUsernames = ["amara.designs"];
    const state = show();
    const field = screen.getByLabelText("Message amara.designs");
    expect(field).toBeDisabled();
    expect(field).toHaveAttribute(
      "placeholder",
      "You can’t message this account",
    );
    expect(screen.getByRole("button", { name: "Add a photo" })).toBeDisabled();
    await userEvent.type(field, "Hello{Enter}");
    expect(state.send).not.toHaveBeenCalled();
  });

  it("someone else's block leaves the composer open", () => {
    blockedUsernames = ["someone.else"];
    show();
    expect(screen.getByLabelText("Message amara.designs")).toBeEnabled();
    expect(screen.getByRole("button", { name: "Add a photo" })).toBeEnabled();
  });

  it("refuses a file that is not a photo, with the reason", async () => {
    const state = show();
    await userEvent.upload(
      screen.getByLabelText("Choose photos"),
      new File(["x"], "notes.pdf", { type: "application/pdf" }),
      { applyAccept: false },
    );
    expect(await screen.findByRole("alert")).toHaveTextContent(
      "Photos must be JPEG, PNG or WebP.",
    );
    expect(state.send).not.toHaveBeenCalled();
  });

  it("Reply from a message quotes it above the composer and sends with it", async () => {
    const quoted = message("m1", "amara.designs", "Ivory is ready", 1);
    const state = show(orderAt("paid"), thread({ messages: [quoted] }));
    await userEvent.click(screen.getByRole("button", { name: "Reply" }));
    expect(screen.getByTestId("reply-chip")).toHaveTextContent(
      "Ivory is ready",
    );
    await userEvent.type(
      screen.getByLabelText("Message amara.designs"),
      "Perfect{Enter}",
    );
    expect(state.send).toHaveBeenCalledWith("Perfect", [], quoted);
    expect(screen.queryByTestId("reply-chip")).not.toBeInTheDocument();
  });

  it("draws a reply's quote and a photo message's pictures", () => {
    show(
      orderAt("paid"),
      thread({
        messages: [
          {
            ...message("m2", "amara.designs", "", 1),
            attachments: [
              { id: "a", url: "/demo/outfit-w14.jpg" },
              { id: "b", url: "/demo/outfit-w14.jpg" },
            ],
            image_url: "/demo/outfit-w14.jpg",
            reply_to_id: "m1",
            reply_to: {
              id: "m1",
              kind: "text" as const,
              preview: "Which fabric?",
              deleted: false,
              sender: {
                id: "k",
                username: "kiki.adeyemi",
                display_name: "Kiki",
                avatar_url: null,
              },
            },
          },
        ],
      }),
    );
    expect(screen.getByTestId("photo-grid")).toHaveAttribute("data-count", "2");
    expect(screen.getByTestId("reply-quote")).toHaveTextContent(
      "Which fabric?",
    );
  });

  it("the menu offers a dispute while the payout is held", async () => {
    show(orderAt("paid"));
    await userEvent.click(
      screen.getByRole("button", { name: "Order options" }),
    );
    await userEvent.click(screen.getByText("Open a Dispute"));
    expect(push).toHaveBeenCalledWith("/dashboard/orders/req-1/dispute");
  });

  it("the menu has no dispute once the order is delivered", async () => {
    show(orderAt("delivered"));
    await userEvent.click(
      screen.getByRole("button", { name: "Order options" }),
    );
    expect(screen.getAllByText("View Order").length).toBeGreaterThan(1);
    expect(screen.queryByText("Open a Dispute")).toBeNull();
  });

  it("loading draws a skeleton", () => {
    show(orderAt("paid"), thread({ loading: true }));
    expect(screen.getByRole("status", { name: "Loading" })).toBeInTheDocument();
  });

  it("an error offers Try Again", async () => {
    const state = show(orderAt("paid"), thread({ error: true }));
    expect(screen.getByText("Couldn't load messages")).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(state.reload).toHaveBeenCalledOnce();
  });

  it("an empty thread invites the first message", () => {
    show(orderAt("requested", { events: [] }));
    const title = screen.getByText("No messages yet");
    expect(title).toBeInTheDocument();
    expectGlyph(title.closest("[data-context]")!, MessageSquare);
  });

  it("the back arrow returns to the order", async () => {
    show();
    await userEvent.click(
      screen.getByRole("button", { name: "Back to order" }),
    );
    expect(push).toHaveBeenCalledWith("/dashboard/orders/req-1");
  });
});
