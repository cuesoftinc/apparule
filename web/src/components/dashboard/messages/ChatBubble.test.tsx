// Message Bubble: sides, delivery lines, kinds, reactions, actions.
import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { ChatMessage } from "@/models";
import type { ChatEntry } from "@/controllers/use-conversation";

vi.mock("@/controllers/use-shared-post", () => ({
  useSharedPost: (id: string) =>
    id === "gone"
      ? { post: null, loading: false }
      : {
          post: {
            id,
            caption: "Ankara suit — made to measure",
            base_price_cents: 8500,
            currency: "GBP",
            fits_you: true,
            media: [{ url: "/demo/outfit-w01.jpg", alt_text: "Ankara suit" }],
            designer: { display_name: "Atelier Zainab", avatar_url: null },
          },
          loading: false,
        },
}));

import { ChatBubble, DateDivider, TypingBubble } from "./ChatBubble";

const base: ChatMessage = {
  id: "m1",
  conversation_id: "c1",
  kind: "text",
  body: "Can you make it in ivory?",
  created_at: "2026-12-06T10:00:00Z",
  deleted: false,
  sender: {
    id: "acc-n",
    username: "nneka",
    display_name: "Nneka Obi",
    avatar_url: null,
  },
};

type EntryOver = {
  mine?: boolean;
  state?: ChatEntry["state"];
  message?: Partial<ChatMessage>;
};
const entry = (over: EntryOver = {}): ChatEntry => ({
  message: { ...base, ...over.message },
  state: over.state ?? "sent",
  mine: over.mine ?? false,
});

const noop = { onActions: vi.fn(), onRetry: vi.fn() };

describe("ChatBubble", () => {
  it("a received bubble sits left with the sender's photo and no delivery line", () => {
    render(<ChatBubble entry={entry()} {...noop} />);
    const row = screen.getByTestId("message");
    expect(row).toHaveAttribute("data-side", "received");
    expect(screen.getByText("Can you make it in ivory?")).toBeInTheDocument();
    expect(screen.getByTestId("face")).toBeInTheDocument();
    expect(screen.queryByText("Sent")).toBeNull();
  });

  it("a sent bubble sits right and reads Sent", () => {
    render(<ChatBubble entry={entry({ mine: true })} {...noop} />);
    expect(screen.getByTestId("message")).toHaveAttribute("data-side", "sent");
    expect(screen.getByText("Sent")).toBeInTheDocument();
    expect(screen.queryByTestId("face")).toBeNull();
  });

  it("a sending bubble reads Sending… and offers no actions", () => {
    render(
      <ChatBubble entry={entry({ mine: true, state: "sending" })} {...noop} />,
    );
    expect(screen.getByText("Sending…")).toBeInTheDocument();
    expect(
      screen.queryByRole("button", { name: "Message options" }),
    ).toBeNull();
  });

  it("a failed bubble offers Not sent. Tap to retry", async () => {
    const onRetry = vi.fn();
    render(
      <ChatBubble
        entry={entry({ mine: true, state: "failed" })}
        onActions={vi.fn()}
        onRetry={onRetry}
      />,
    );
    await userEvent.click(screen.getByRole("button", { name: /Not sent/ }));
    expect(onRetry).toHaveBeenCalledWith("m1");
  });

  it("the options control opens the actions with the bubble's place", async () => {
    const onActions = vi.fn();
    render(
      <ChatBubble entry={entry()} onActions={onActions} onRetry={vi.fn()} />,
    );
    await userEvent.click(
      screen.getByRole("button", { name: "Message options" }),
    );
    expect(onActions).toHaveBeenCalledOnce();
    expect(onActions.mock.calls[0]![0].message.id).toBe("m1");
  });

  it("the context menu opens the actions too", async () => {
    const onActions = vi.fn();
    render(
      <ChatBubble entry={entry()} onActions={onActions} onRetry={vi.fn()} />,
    );
    await userEvent.pointer({
      keys: "[MouseRight]",
      target: screen.getByText("Can you make it in ivory?"),
    });
    expect(onActions).toHaveBeenCalled();
  });

  it("a deleted message reads as a tombstone with no options", () => {
    render(
      <ChatBubble
        entry={entry({ mine: true, message: { deleted: true, body: null } })}
        {...noop}
      />,
    );
    expect(screen.getByText("This message was deleted")).toBeInTheDocument();
  });

  it("a system line is a centred pill", () => {
    render(
      <ChatBubble
        entry={entry({
          message: {
            kind: "system",
            body: "Nneka joined the group",
            sender: undefined,
          },
        })}
        {...noop}
      />,
    );
    expect(screen.getByTestId("system-line")).toHaveTextContent(
      "Nneka joined the group",
    );
  });

  it("a story reply shows the label, the story and the words", () => {
    render(
      <ChatBubble
        entry={entry({
          message: {
            kind: "story_reply",
            body: "Love the colour!",
            shared_ref: {
              type: "story",
              id: "s1",
              available: true,
              thumb_url: "/demo/outfit-w10.jpg",
            },
          },
        })}
        {...noop}
      />,
    );
    expect(screen.getByText("Replied to a story")).toBeInTheDocument();
    expect(screen.getByAltText("The story")).toBeInTheDocument();
    expect(screen.getByText("Love the colour!")).toBeInTheDocument();
  });

  it("an expired story reads Story no longer available", () => {
    render(
      <ChatBubble
        entry={entry({
          message: {
            kind: "story_reply",
            body: "Nice",
            shared_ref: { type: "story", id: "s1", available: false },
          },
        })}
        {...noop}
      />,
    );
    expect(screen.getByText("Story no longer available")).toBeInTheDocument();
  });

  it("a shared look is a card with the price in its symbol and Fits You", () => {
    render(
      <ChatBubble
        entry={entry({
          message: {
            kind: "shared_post",
            body: "Sent a look",
            shared_ref: { type: "post", id: "p1" },
          },
        })}
        {...noop}
      />,
    );
    const card = screen.getByTestId("shared-look");
    expect(card).toHaveAttribute("href", "/p/p1");
    expect(card).toHaveTextContent("£85");
    expect(card).toHaveTextContent("Fits You");
    expect(card).toHaveTextContent("Atelier Zainab");
  });

  it("a shared look that is gone says so", () => {
    render(
      <ChatBubble
        entry={entry({
          message: {
            kind: "shared_post",
            shared_ref: { type: "post", id: "gone" },
          },
        })}
        {...noop}
      />,
    );
    expect(
      screen.getByText("This look is no longer available"),
    ).toBeInTheDocument();
  });

  it("a reaction shows beneath the bubble", () => {
    render(<ChatBubble entry={entry()} reaction="🔥" {...noop} />);
    expect(screen.getByTestId("reaction")).toHaveTextContent("🔥");
  });

  it("a reply shows the quoted words", () => {
    render(
      <ChatBubble
        entry={entry({
          mine: true,
          message: { body: "Yes", reply_to_id: "m0" },
        })}
        replyTo={{ ...base, id: "m0", body: "Is it ivory?" }}
        {...noop}
      />,
    );
    expect(screen.getByTestId("reply-quote")).toHaveTextContent("Is it ivory?");
  });
});

describe("TypingBubble and DateDivider", () => {
  it("the typing bubble is a labelled status with three dots", () => {
    render(<TypingBubble name="Nneka Obi" />);
    expect(
      screen.getByRole("status", { name: "Nneka Obi is typing" }),
    ).toBeInTheDocument();
  });

  it("the divider shows the day", () => {
    render(<DateDivider label="Today" />);
    expect(screen.getByText("Today")).toBeInTheDocument();
  });
});
