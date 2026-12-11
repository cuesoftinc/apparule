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

describe("photos and quotes", () => {
  const photos = [
    { id: "a1", url: "/api/mock/v1/media/a1" },
    { id: "a2", url: "/api/mock/v1/media/a2" },
    { id: "a3", url: "/api/mock/v1/media/a3" },
  ];

  it("an image message shows its photos and the caption", () => {
    render(
      <ChatBubble
        entry={entry({
          message: {
            kind: "image",
            body: "the fabric",
            image_url: photos[0]!.url,
            attachments: photos,
          },
        })}
        {...noop}
      />,
    );
    expect(screen.getByTestId("photo-grid")).toHaveAttribute("data-count", "3");
    expect(screen.getAllByRole("button", { name: /Open photo/ })).toHaveLength(
      3,
    );
    expect(screen.getByText("the fabric")).toBeInTheDocument();
  });

  it("a photo opens full screen, steps through and closes", async () => {
    render(
      <ChatBubble
        entry={entry({
          message: {
            kind: "image",
            attachments: photos,
            image_url: photos[0]!.url,
          },
        })}
        {...noop}
      />,
    );
    await userEvent.click(
      screen.getByRole("button", { name: "Open photo 2 of 3" }),
    );
    expect(screen.getByTestId("lightbox-photo")).toHaveAttribute(
      "src",
      photos[1]!.url,
    );
    expect(screen.getByTestId("lightbox-count")).toHaveTextContent("2 of 3");
    await userEvent.click(screen.getByRole("button", { name: "Next photo" }));
    expect(screen.getByTestId("lightbox-photo")).toHaveAttribute(
      "src",
      photos[2]!.url,
    );
    await userEvent.click(screen.getByRole("button", { name: "Close" }));
    expect(screen.queryByTestId("lightbox-photo")).toBeNull();
  });

  it("a single legacy image still shows and opens", async () => {
    render(
      <ChatBubble
        entry={entry({ message: { kind: "image", image_url: "/x.jpg" } })}
        {...noop}
      />,
    );
    await userEvent.click(
      screen.getByRole("button", { name: "Open photo 1 of 1" }),
    );
    expect(screen.getByTestId("lightbox-photo")).toHaveAttribute(
      "src",
      "/x.jpg",
    );
  });

  it("the server's quote shows its author and words, and a tap jumps to the original", async () => {
    const onJumpTo = vi.fn();
    render(
      <ChatBubble
        entry={entry({
          mine: true,
          message: {
            body: "Yes",
            reply_to_id: "m0",
            reply_to: {
              id: "m0",
              kind: "text",
              preview: "Is it ivory?",
              deleted: false,
              sender: { ...base.sender!, display_name: "Nneka Obi" },
            },
          },
        })}
        {...noop}
        onJumpTo={onJumpTo}
      />,
    );
    const quote = screen.getByTestId("reply-quote");
    expect(quote).toHaveTextContent("Nneka Obi");
    expect(quote).toHaveTextContent("Is it ivory?");
    await userEvent.click(quote);
    expect(onJumpTo).toHaveBeenCalledWith("m0");
  });

  it("a quote of a deleted message shows no words", () => {
    render(
      <ChatBubble
        entry={entry({
          message: {
            body: "Yes",
            reply_to_id: "m0",
            reply_to: { id: "m0", kind: "text", preview: "", deleted: true },
          },
        })}
        {...noop}
      />,
    );
    expect(screen.getByTestId("reply-quote")).toHaveTextContent(
      "Message deleted",
    );
  });
});

describe("ChatBubble swipe to reply", () => {
  const drag = async (el: HTMLElement, dx: number, dy = 0) => {
    await userEvent.pointer([
      {
        keys: "[MouseLeft>]",
        target: el,
        coords: { clientX: 200, clientY: 100 },
      },
      { coords: { clientX: 200 + dx / 2, clientY: 100 + dy / 2 } },
      { coords: { clientX: 200 + dx, clientY: 100 + dy } },
      { keys: "[/MouseLeft]" },
    ]);
  };
  const bubble = () => screen.getByText("Can you make it in ivory?");

  it("a received bubble dragged toward the end past the threshold replies", async () => {
    const onReply = vi.fn();
    const e = entry();
    render(<ChatBubble entry={e} {...noop} onReply={onReply} />);
    await drag(bubble(), 90);
    expect(onReply).toHaveBeenCalledTimes(1);
    expect(onReply).toHaveBeenCalledWith(e);
  });

  it("a sent bubble replies when dragged toward the start", async () => {
    const onReply = vi.fn();
    render(
      <ChatBubble entry={entry({ mine: true })} {...noop} onReply={onReply} />,
    );
    await drag(bubble(), -90);
    expect(onReply).toHaveBeenCalledTimes(1);
  });

  it("a short drag, the wrong way or a vertical scroll does not reply", async () => {
    const onReply = vi.fn();
    render(<ChatBubble entry={entry()} {...noop} onReply={onReply} />);
    await drag(bubble(), 30);
    await drag(bubble(), -90);
    await drag(bubble(), 20, 120);
    expect(onReply).not.toHaveBeenCalled();
  });

  it("a deleted or unsent message cannot be swiped, and a bubble without a reply handler has no control", async () => {
    const onReply = vi.fn();
    const { rerender } = render(
      <ChatBubble
        entry={entry({ state: "failed", mine: true })}
        {...noop}
        onReply={onReply}
      />,
    );
    await drag(bubble(), -90);
    expect(onReply).not.toHaveBeenCalled();
    expect(screen.queryByRole("button", { name: "Reply" })).toBeNull();
    rerender(<ChatBubble entry={entry()} {...noop} />);
    expect(screen.queryByRole("button", { name: "Reply" })).toBeNull();
  });

  it("the Reply control is a real button the keyboard reaches", async () => {
    const onReply = vi.fn();
    render(<ChatBubble entry={entry()} {...noop} onReply={onReply} />);
    await userEvent.tab();
    const reply = screen.getByRole("button", { name: "Reply" });
    expect(reply).toHaveFocus();
    await userEvent.keyboard("{Enter}");
    expect(onReply).toHaveBeenCalledTimes(1);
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
