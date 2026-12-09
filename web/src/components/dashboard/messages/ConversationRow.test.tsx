// Conversation Row: kinds, tags, unread, selected, where it links.
import { describe, expect, it } from "vitest";
import { render, screen } from "@testing-library/react";
import type { InboxItem } from "@/models";
import { ConversationRow, inboxHref } from "./ConversationRow";

const NOW = new Date("2026-12-06T12:00:00Z");
const at = (minutes: number) =>
  new Date(NOW.getTime() - minutes * 60_000).toISOString();

const person = (name: string) => ({
  id: `acc-${name}`,
  username: name,
  display_name: name,
  avatar_url: null,
});

const direct: InboxItem = {
  kind: "direct",
  id: "conv-1",
  title: "Nneka Obi",
  participants: [person("nneka")],
  last_message: { preview: "Love the colour!", at: at(2) },
  unread: 1,
  muted: false,
};

describe("ConversationRow", () => {
  it("an unread row reads strong, with the age and the unread dot", () => {
    render(<ConversationRow item={direct} now={NOW} />);
    const link = screen.getByRole("link");
    expect(link).toHaveAttribute("href", "/dashboard/messages/conv-1");
    expect(link).toHaveAttribute("data-unread");
    expect(screen.getByText("Love the colour!")).toHaveClass("font-semibold");
    expect(screen.getByText("2m")).toBeInTheDocument();
    expect(screen.getByTestId("unread-dot")).toBeInTheDocument();
    expect(screen.getByText("Unread")).toHaveClass("sr-only");
  });

  it("a read row is muted and has no dot", () => {
    render(<ConversationRow item={{ ...direct, unread: 0 }} now={NOW} />);
    expect(screen.getByText("Love the colour!")).toHaveClass("text-text-2");
    expect(screen.queryByTestId("unread-dot")).toBeNull();
  });

  it("a group stacks two photos and previews the sender", () => {
    render(
      <ConversationRow
        now={NOW}
        item={{
          ...direct,
          kind: "group",
          id: "conv-2",
          title: "Atelier Fans",
          participants: [person("chidi"), person("kola")],
          last_message: {
            preview: "Chidi: I can bring the fabric",
            at: at(14),
          },
        }}
      />,
    );
    expect(screen.getAllByTestId("face")).toHaveLength(2);
    expect(
      screen.getByText("Chidi: I can bring the fabric"),
    ).toBeInTheDocument();
    expect(screen.getByText("14m")).toBeInTheDocument();
  });

  it("an order row carries the Order tag and opens the order", () => {
    const order: InboxItem = {
      kind: "order",
      id: "req-apr-1042",
      title: "Amara Designs",
      unread: 0,
      muted: false,
      last_message: { preview: "In progress · ₦40,000", at: at(60) },
      order: {
        request_id: "req-apr-1042",
        order_number: "APR-1042",
        thumb_url: "/demo/outfit-w01.jpg",
        status: "in_progress",
      },
    };
    render(<ConversationRow item={order} now={NOW} />);
    expect(screen.getByText("Order")).toBeInTheDocument();
    expect(screen.getByRole("link")).toHaveAttribute(
      "href",
      "/dashboard/messages/req-apr-1042",
    );
    expect(inboxHref(order)).toBe("/dashboard/messages/req-apr-1042");
  });

  it("a request row carries the Request tag", () => {
    render(<ConversationRow item={direct} request now={NOW} />);
    expect(screen.getByText("Request")).toBeInTheDocument();
  });

  it("the selected row is the current page and takes the accent tint", () => {
    render(<ConversationRow item={direct} selected now={NOW} />);
    const link = screen.getByRole("link");
    expect(link).toHaveAttribute("aria-current", "page");
    expect(link).toHaveClass("bg-accent-tint");
  });
});
