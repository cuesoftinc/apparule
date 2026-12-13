import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { ApiError } from "@/lib/api";
import type { TicketTier } from "@/models/entities/ticketing";
import { event, kola, zainab } from "./fixtures";

vi.mock("next/image", () => ({
  default: (props: { alt: string }) => <span aria-label={props.alt} />,
}));
const tiers = vi.fn();
const checkout = vi.fn();
const verify = vi.fn();
const mine = vi.fn();
vi.mock("@/models/repositories/ticketing-repo", () => ({
  ticketsRepo: {
    tiers: (...a: unknown[]) => tiers(...a),
    checkout: (...a: unknown[]) => checkout(...a),
    verifyPayment: (...a: unknown[]) => verify(...a),
    mine: (...a: unknown[]) => mine(...a),
  },
}));
const update = vi.fn();
const remove = vi.fn();
vi.mock("@/models/repositories/live-repo", () => ({
  eventsRepo: {
    update: (...a: unknown[]) => update(...a),
    remove: (...a: unknown[]) => remove(...a),
  },
}));
const push = vi.fn();
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, back: vi.fn(), replace: vi.fn() }),
}));

import { HostTools, InviteNotice, LineUp, TicketPanel } from "./EventExtras";

const tier = (patch: Partial<TicketTier> = {}): TicketTier => ({
  id: "t1",
  event_id: "evt-1",
  name: "General",
  price_minor: 1500,
  currency: "GBP",
  quantity: 10,
  sold: 4,
  remaining: 6,
  ...patch,
});

const order = (status: "pending" | "paid", quantity = 1, patch = {}) => ({
  id: "o1",
  status,
  quantity,
  amount_minor: 1500 * quantity,
  currency: "GBP",
  reference: "tkt_test_1",
  tier: tier(),
  ...patch,
});

beforeEach(() => {
  mine.mockReset().mockResolvedValue({ items: [], next_cursor: null });
  tiers.mockReset().mockResolvedValue({
    items: [
      tier(),
      tier({ id: "t2", name: "Front Row", price_minor: 4500, remaining: 0 }),
    ],
  });
  checkout.mockReset();
  verify.mockReset();
  update.mockReset();
  remove.mockReset();
  push.mockReset();
});

describe("TicketPanel", () => {
  it("shows the tiers and the total, with no test-mode note", async () => {
    const user = userEvent.setup();
    render(<TicketPanel event={event()} />);
    expect(screen.queryByTestId("test-mode-note")).toBeNull();
    expect(screen.getByTestId("ticket-panel-skeleton")).toBeInTheDocument();
    const rows = await screen.findAllByTestId("ticket-tier");
    expect(rows).toHaveLength(2);
    expect(rows[0]).toHaveTextContent("General");
    expect(rows[0]).toHaveTextContent("6 left");
    expect(rows[1]).toBeDisabled();
    expect(rows[1]).toHaveTextContent("Sold out");
    expect(screen.getByTestId("ticket-total")).toHaveTextContent("£15");
    await user.click(screen.getByRole("button", { name: "More tickets" }));
    expect(screen.getByTestId("ticket-quantity")).toHaveTextContent("2");
    expect(screen.getByTestId("ticket-total")).toHaveTextContent("£30");
    await user.click(screen.getByRole("button", { name: "Fewer tickets" }));
    expect(
      screen.getByRole("button", { name: "Fewer tickets" }),
    ).toBeDisabled();
  });

  it("stops the quantity at what is left", async () => {
    const user = userEvent.setup();
    tiers.mockResolvedValue({ items: [tier({ remaining: 2 })] });
    render(<TicketPanel event={event()} />);
    await screen.findAllByTestId("ticket-tier");
    await user.click(screen.getByRole("button", { name: "More tickets" }));
    expect(screen.getByRole("button", { name: "More tickets" })).toBeDisabled();
  });

  it("still says so after a reload when the viewer already holds tickets", async () => {
    mine.mockResolvedValue({
      items: [
        { ticket: { id: "k1", code: "APR-AAA111" }, event: { id: "evt-1" } },
        { ticket: { id: "k9", code: "APR-ZZZ999" }, event: { id: "other" } },
      ],
      next_cursor: null,
    });
    render(<TicketPanel event={event()} />);
    const held = await screen.findByTestId("held-tickets");
    expect(held).toHaveTextContent("You have a ticket");
    expect(within(held).getAllByTestId("ticket-code")).toHaveLength(1);
    expect(held).toHaveTextContent("APR-AAA111");
    expect(await screen.findAllByTestId("ticket-tier")).not.toHaveLength(0);
  });

  it("buys through the checkout, reads the outcome, and shows the codes", async () => {
    const user = userEvent.setup();
    checkout.mockResolvedValue({
      order: order("pending", 2),
      checkout: { provider: "paystack", url: null },
    });
    verify.mockResolvedValue({
      order: order("paid", 2),
      tickets: [
        { id: "k1", code: "APR-AAA111" },
        { id: "k2", code: "APR-BBB222" },
      ],
    });
    render(<TicketPanel event={event()} />);
    await screen.findAllByTestId("ticket-tier");
    await user.click(screen.getByRole("button", { name: "More tickets" }));
    await user.click(screen.getByRole("button", { name: "Buy Tickets" }));
    await waitFor(() =>
      expect(checkout).toHaveBeenCalledWith("evt-1", "t1", 2),
    );
    expect(verify).toHaveBeenCalledWith("o1", "tkt_test_1");
    const codes = await screen.findAllByTestId("ticket-code");
    expect(codes.map((c) => c.textContent)).toEqual([
      "APR-AAA111",
      "APR-BBB222",
    ]);
    expect(screen.getByRole("link", { name: "My Tickets" })).toHaveAttribute(
      "href",
      "/dashboard/tickets",
    );
  });

  it("reads the outcome again while the payment is still pending", async () => {
    const user = userEvent.setup();
    checkout.mockResolvedValue({
      order: order("pending"),
      checkout: { provider: "paystack", url: null },
    });
    verify
      .mockResolvedValueOnce({ order: order("pending"), tickets: [] })
      .mockResolvedValueOnce({
        order: order("paid"),
        tickets: [{ id: "k1", code: "APR-LATE01" }],
      });
    render(<TicketPanel event={event()} />);
    await screen.findAllByTestId("ticket-tier");
    await user.click(screen.getByRole("button", { name: "Buy Tickets" }));
    expect(
      await screen.findByTestId("ticket-code", {}, { timeout: 3000 }),
    ).toHaveTextContent("APR-LATE01");
    expect(verify).toHaveBeenCalledTimes(2);
  });

  it("a free tier confirms at once with no wait", async () => {
    const user = userEvent.setup();
    tiers.mockResolvedValue({
      items: [tier({ price_minor: 0, name: "Community" })],
    });
    checkout.mockResolvedValue({
      order: order("paid", 1, { amount_minor: 0 }),
      checkout: { provider: "free", url: null },
    });
    verify.mockResolvedValue({
      order: order("paid", 1, { amount_minor: 0 }),
      tickets: [{ id: "k1", code: "APR-FREE01" }],
    });
    render(<TicketPanel event={event()} />);
    await screen.findAllByTestId("ticket-tier");
    expect(screen.getByTestId("ticket-total")).toHaveTextContent("Free");
    await user.click(screen.getByRole("button", { name: "Get Tickets" }));
    expect(await screen.findByTestId("ticket-code")).toHaveTextContent(
      "APR-FREE01",
    );
  });

  it("says so when the tickets sold out under the buyer", async () => {
    const user = userEvent.setup();
    checkout.mockRejectedValue(new ApiError("sold_out", "x", 409));
    render(<TicketPanel event={event()} />);
    await screen.findAllByTestId("ticket-tier");
    await user.click(screen.getByRole("button", { name: "Buy Tickets" }));
    expect(await screen.findByText("Not enough tickets left")).toBeVisible();
    expect(screen.getByRole("button", { name: "Buy Tickets" })).toBeEnabled();
  });
});

describe("LineUp and InviteNotice", () => {
  it("lists the accepted designers and links each to their profile", () => {
    render(<LineUp event={event({ lineup: [zainab, kola] })} />);
    const links = within(screen.getByTestId("lineup")).getAllByRole("link");
    expect(links.map((l) => l.getAttribute("href"))).toEqual([
      "/dashboard/atelier.zainab",
      "/dashboard/kola.studio",
    ]);
  });

  it("draws nothing for an empty line-up", () => {
    const { container } = render(<LineUp event={event({ lineup: [] })} />);
    expect(container).toBeEmptyDOMElement();
  });

  it("offers a pending invite its inbox, and tells an accepted one they are in", () => {
    const { rerender } = render(
      <InviteNotice
        event={event({ my_invite: { id: "i1", state: "pending" } })}
      />,
    );
    expect(screen.getByRole("link", { name: "Answer Invite" })).toHaveAttribute(
      "href",
      "/dashboard/events/invites",
    );
    rerender(
      <InviteNotice
        event={event({ my_invite: { id: "i1", state: "accepted" } })}
      />,
    );
    expect(screen.getByText("You're in the line-up")).toBeVisible();
    expect(screen.queryByRole("link", { name: "Answer Invite" })).toBeNull();
    rerender(
      <InviteNotice
        event={event({ my_invite: { id: "i1", state: "declined" } })}
      />,
    );
    expect(screen.queryByTestId("invite-notice")).toBeNull();
  });
});

describe("HostTools", () => {
  it("a draft offers Publish and Delete Draft, with the draft note", async () => {
    const user = userEvent.setup();
    const onChange = vi.fn();
    update.mockResolvedValue(event({ status: "published" }));
    render(
      <HostTools
        event={event({ status: "draft", is_host: true })}
        onChange={onChange}
      />,
    );
    expect(
      screen.getByText("Only you can see this event until you publish it."),
    ).toBeVisible();
    expect(screen.queryByRole("button", { name: "Cancel Event" })).toBeNull();
    await user.click(screen.getByRole("button", { name: "Publish" }));
    await waitFor(() =>
      expect(update).toHaveBeenCalledWith("evt-1", { status: "published" }),
    );
    expect(onChange).toHaveBeenCalled();
  });

  it("deletes a draft and goes back to My Events", async () => {
    const user = userEvent.setup();
    remove.mockResolvedValue(undefined);
    render(<HostTools event={event({ status: "draft", is_host: true })} />);
    await user.click(screen.getByRole("button", { name: "Delete Draft" }));
    await waitFor(() =>
      expect(push).toHaveBeenCalledWith("/dashboard/events/mine"),
    );
  });

  it("cancelling a published event asks first", async () => {
    const user = userEvent.setup();
    update.mockResolvedValue(event({ status: "cancelled" }));
    render(<HostTools event={event({ is_host: true })} />);
    expect(screen.getByRole("link", { name: "Edit" })).toHaveAttribute(
      "href",
      "/dashboard/events/evt-1/edit",
    );
    expect(
      screen.getByRole("link", { name: "Invite Designers" }),
    ).toHaveAttribute("href", "/dashboard/events/evt-1/invites");
    await user.click(screen.getByRole("button", { name: "Cancel Event" }));
    expect(update).not.toHaveBeenCalled();
    const dialog = screen.getByRole("dialog", { name: "Cancel This Event?" });
    await user.click(
      within(dialog).getByRole("button", { name: "Cancel Event" }),
    );
    await waitFor(() =>
      expect(update).toHaveBeenCalledWith("evt-1", { status: "cancelled" }),
    );
  });

  it("a cancelled event keeps only Tickets", () => {
    render(<HostTools event={event({ is_host: true, status: "cancelled" })} />);
    expect(screen.queryByRole("link", { name: "Edit" })).toBeNull();
    expect(screen.queryByRole("button", { name: "Cancel Event" })).toBeNull();
    expect(screen.getByRole("link", { name: "Tickets" })).toBeVisible();
  });
});
