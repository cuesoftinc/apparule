import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { ToastProvider } from "@/components/dashboard/toast-context";
import { aspectOf, columnsOf } from "@/components/ui/test-layout";
import type {
  EventInvite,
  MyEventInvite,
  MyTicket,
  TicketTier,
} from "@/models/entities/ticketing";
import { event, kola, zainab } from "./fixtures";

vi.mock("next/image", () => ({
  default: (props: { alt: string }) => <span aria-label={props.alt} />,
}));
const eventGet = vi.fn();
vi.mock("@/models/repositories/live-repo", () => ({
  eventsRepo: { get: (...a: unknown[]) => eventGet(...a) },
}));
const tiers = vi.fn();
const addTier = vi.fn();
const updateTier = vi.fn();
const removeTier = vi.fn();
const sales = vi.fn();
const mineTickets = vi.fn();
const forEvent = vi.fn();
const invite = vi.fn();
const withdraw = vi.fn();
const mineInvites = vi.fn();
const accept = vi.fn();
const decline = vi.fn();
vi.mock("@/models/repositories/ticketing-repo", () => ({
  ticketsRepo: {
    tiers: (...a: unknown[]) => tiers(...a),
    addTier: (...a: unknown[]) => addTier(...a),
    updateTier: (...a: unknown[]) => updateTier(...a),
    removeTier: (...a: unknown[]) => removeTier(...a),
    sales: (...a: unknown[]) => sales(...a),
    mine: (...a: unknown[]) => mineTickets(...a),
  },
  invitesRepo: {
    forEvent: (...a: unknown[]) => forEvent(...a),
    invite: (...a: unknown[]) => invite(...a),
    withdraw: (...a: unknown[]) => withdraw(...a),
    mine: (...a: unknown[]) => mineInvites(...a),
    accept: (...a: unknown[]) => accept(...a),
    decline: (...a: unknown[]) => decline(...a),
  },
}));
const search = vi.fn();
vi.mock("@/models/repositories/designer-repo", () => ({
  designerRepo: { search: (...a: unknown[]) => search(...a) },
}));
const account = vi.hoisted(() => ({ current: {} as Record<string, unknown> }));
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({ status: "signed_in", account: account.current }),
}));
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push: vi.fn(), back: vi.fn(), replace: vi.fn() }),
}));
vi.mock("@/controllers/use-viewer-currency", () => ({
  useViewerCurrency: () => null,
}));
vi.mock("@/lib/copy-text", () => ({
  copyText: vi.fn().mockResolvedValue(undefined),
}));

import { HostInvitesScreen } from "./HostInvitesScreen";
import { InviteInboxScreen } from "./InviteInboxScreen";
import { MyTicketsScreen } from "./MyTicketsScreen";
import { TicketManageScreen } from "./TicketManageScreen";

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

const renderWithToasts = (ui: React.ReactElement) =>
  render(<ToastProvider>{ui}</ToastProvider>);

beforeEach(() => {
  account.current = {
    username: "amara.designs",
    designer: { enabled: true },
    roles: [],
    age_band: "18_plus",
  };
  eventGet.mockReset().mockResolvedValue(event({ is_host: true }));
  for (const fn of [
    tiers,
    addTier,
    updateTier,
    removeTier,
    sales,
    mineTickets,
    forEvent,
    invite,
    withdraw,
    mineInvites,
    accept,
    decline,
    search,
  ]) {
    fn.mockReset();
  }
  tiers.mockResolvedValue({
    items: [tier(), tier({ id: "t2", name: "Free", price_minor: 0, sold: 0 })],
  });
  sales.mockResolvedValue({
    sold: 4,
    gross_minor: 6000,
    currency: "GBP",
    by_tier: [],
  });
});

describe("TicketManageScreen", () => {
  it("shows the Test Mode note, the sales summary and every tier", async () => {
    render(<TicketManageScreen eventId="evt-1" />);
    const rows = await screen.findAllByTestId("tier-row");
    expect(rows).toHaveLength(2);
    expect(rows[0]).toHaveTextContent("General");
    expect(rows[0]).toHaveTextContent("£15 · 4 of 10 sold");
    expect(rows[1]).toHaveTextContent("Free · 0 of 10 sold");
    expect(screen.getByTestId("test-mode-note")).toBeVisible();
    const summary = await screen.findByTestId("sales-summary");
    expect(summary).toHaveTextContent("Tickets Sold");
    expect(summary).toHaveTextContent("4");
    expect(summary).toHaveTextContent("£60");
    expect(
      screen.getByRole("button", { name: "Remove General" }),
    ).toBeDisabled();
    expect(screen.getByRole("button", { name: "Remove Free" })).toBeEnabled();
  });

  it("names each field the tier form gets wrong and sends nothing", async () => {
    const user = userEvent.setup();
    render(<TicketManageScreen eventId="evt-1" />);
    await screen.findAllByTestId("tier-row");
    await user.click(screen.getAllByRole("button", { name: "Add Tier" })[0]!);
    const dialog = screen.getByRole("dialog", { name: "Add Tier" });
    await user.click(within(dialog).getByRole("button", { name: "Add Tier" }));
    expect(within(dialog).getByText("Name this tier")).toBeVisible();
    expect(
      within(dialog).getByText("Enter a price, or 0 for free"),
    ).toBeVisible();
    expect(within(dialog).getByText("Enter how many tickets")).toBeVisible();
    expect(addTier).not.toHaveBeenCalled();
  });

  it("adds a tier with its price in minor units", async () => {
    const user = userEvent.setup();
    addTier.mockResolvedValue(
      tier({
        id: "t3",
        name: "Front Row",
        price_minor: 4550,
        quantity: 20,
        sold: 0,
        remaining: 20,
      }),
    );
    render(<TicketManageScreen eventId="evt-1" />);
    await screen.findAllByTestId("tier-row");
    await user.click(screen.getAllByRole("button", { name: "Add Tier" })[0]!);
    const dialog = screen.getByRole("dialog", { name: "Add Tier" });
    await user.type(within(dialog).getByLabelText("Tier Name"), "Front Row");
    await user.type(within(dialog).getByLabelText("Price"), "45.50");
    await user.type(within(dialog).getByLabelText("Quantity"), "20");
    await user.click(within(dialog).getByRole("button", { name: "Add Tier" }));
    await waitFor(() =>
      expect(addTier).toHaveBeenCalledWith("evt-1", {
        name: "Front Row",
        price_minor: 4550,
        currency: "GBP",
        quantity: 20,
      }),
    );
    expect(await screen.findAllByTestId("tier-row")).toHaveLength(3);
  });

  it("the currency is chosen in a dialog, never a native select", async () => {
    const user = userEvent.setup();
    const { container } = render(<TicketManageScreen eventId="evt-1" />);
    await screen.findAllByTestId("tier-row");
    await user.click(screen.getAllByRole("button", { name: "Add Tier" })[0]!);
    await user.click(screen.getByRole("button", { name: /^Currency:/ }));
    expect(screen.getByRole("radiogroup", { name: "Currency" })).toBeVisible();
    expect(container.querySelectorAll("select, datalist")).toHaveLength(0);
    expect(document.querySelectorAll("select, datalist")).toHaveLength(0);
  });

  it("a tier that sold keeps its price fixed in the form", async () => {
    const user = userEvent.setup();
    render(<TicketManageScreen eventId="evt-1" />);
    await screen.findAllByTestId("tier-row");
    await user.click(screen.getByRole("button", { name: "Edit General" }));
    const dialog = screen.getByRole("dialog", { name: "Edit Tier" });
    expect(within(dialog).getByLabelText("Price")).toBeDisabled();
    expect(within(dialog).getByLabelText("Price")).toHaveValue("15");
    expect(within(dialog).getByLabelText("Quantity")).toHaveValue("10");
  });

  it("only the host sees it", async () => {
    eventGet.mockResolvedValue(event({ is_host: false }));
    render(<TicketManageScreen eventId="evt-1" />);
    expect(
      await screen.findByText("Only the host manages tickets"),
    ).toBeVisible();
  });

  it("loads as rows the height of the loaded rows", async () => {
    let resolve: (v: unknown) => void = () => undefined;
    tiers.mockReturnValue(new Promise((r) => (resolve = r)));
    render(<TicketManageScreen eventId="evt-1" />);
    const skeleton = screen.getByTestId("tiers-skeleton");
    expect(skeleton.querySelectorAll("li")).toHaveLength(3);
    expect(skeleton.querySelector("li")!.className).toContain("h-[68px]");
    resolve({ items: [tier()] });
    const row = await screen.findByTestId("tier-row");
    expect(row.className).toContain("h-[68px]");
  });
});

const invitee = (username: string, name: string) => ({
  id: `acc-${username}`,
  username,
  display_name: name,
  avatar_url: null,
  is_designer: true,
});
const sent = (patch: Partial<EventInvite> = {}): EventInvite => ({
  id: "inv-1",
  event_id: "evt-1",
  state: "pending",
  message: "",
  invitee: invitee("tunde.o", "Tunde Studio"),
  created_at: "2026-12-05T10:00:00Z",
  responded_at: null,
  ...patch,
});
const summary = (username: string, name: string) => ({
  username,
  display_name: name,
  avatar_url: null,
  verified: false,
  is_designer: true,
  meta: null,
  viewer_follows: false,
});

describe("HostInvitesScreen", () => {
  beforeEach(() => {
    forEvent.mockResolvedValue({ items: [sent()], next_cursor: null });
    search.mockResolvedValue({
      items: [
        summary("tunde.o", "Tunde Studio"),
        summary("maisonbisi", "Maison Bisi"),
      ],
      next_cursor: null,
    });
  });

  it("searches designers, picks one, adds a message and sends the invite", async () => {
    const user = userEvent.setup();
    invite.mockResolvedValue(
      sent({
        id: "inv-2",
        invitee: invitee("maisonbisi", "Maison Bisi"),
        message: "Join us",
      }),
    );
    render(<HostInvitesScreen eventId="evt-1" />);
    const candidates = await screen.findAllByTestId("invite-candidate");
    expect(candidates).toHaveLength(2);
    expect(candidates[0]).toBeDisabled();
    expect(candidates[0]).toHaveTextContent("Invited");
    await user.click(candidates[1]!);
    expect(candidates[1]).toBeChecked();
    await user.type(screen.getByLabelText("Message (Optional)"), "Join us");
    await user.click(
      screen.getByRole("button", { name: "Invite Maison Bisi" }),
    );
    await waitFor(() =>
      expect(invite).toHaveBeenCalledWith("evt-1", "maisonbisi", "Join us"),
    );
    const rows = await screen.findAllByTestId("invite-row");
    expect(rows[0]).toHaveTextContent("Maison Bisi");
  });

  it("sends nothing until a designer is picked", async () => {
    render(<HostInvitesScreen eventId="evt-1" />);
    await screen.findAllByTestId("invite-candidate");
    expect(screen.getByRole("button", { name: "Send Invite" })).toBeDisabled();
  });

  it("lists sent invites with their state and withdraws a pending one", async () => {
    const user = userEvent.setup();
    withdraw.mockResolvedValue(undefined);
    forEvent.mockResolvedValue({
      items: [
        sent(),
        sent({
          id: "inv-3",
          state: "accepted",
          invitee: invitee("eniola.stitches", "Eniola"),
        }),
      ],
      next_cursor: null,
    });
    render(<HostInvitesScreen eventId="evt-1" />);
    const rows = await screen.findAllByTestId("invite-row");
    expect(rows[0]).toHaveTextContent("Waiting");
    expect(rows[1]).toHaveTextContent("Accepted");
    expect(within(rows[1]!).queryByRole("button")).toBeNull();
    await user.click(
      screen.getByRole("button", { name: "Withdraw invite to Tunde Studio" }),
    );
    await waitFor(() => expect(withdraw).toHaveBeenCalledWith("inv-1"));
    await waitFor(() =>
      expect(screen.getAllByTestId("invite-row")[0]).toHaveAttribute(
        "data-state",
        "withdrawn",
      ),
    );
  });

  it("says when the designer already has an invite", async () => {
    const user = userEvent.setup();
    const { ApiError } = await import("@/lib/api");
    invite.mockRejectedValue(new ApiError("already_invited", "x", 409));
    render(<HostInvitesScreen eventId="evt-1" />);
    const candidates = await screen.findAllByTestId("invite-candidate");
    await user.click(candidates[1]!);
    await user.click(
      screen.getByRole("button", { name: "Invite Maison Bisi" }),
    );
    expect(
      await screen.findByText("This designer already has an invite"),
    ).toBeVisible();
  });

  it("another account is told only the host invites", async () => {
    eventGet.mockResolvedValue(event({ is_host: false, host: kola }));
    render(<HostInvitesScreen eventId="evt-1" />);
    expect(
      await screen.findByText("Only the host invites designers"),
    ).toBeVisible();
  });
});

const myInvite = (id: string, title: string): MyEventInvite => ({
  id,
  state: "pending",
  message: "Would you show three looks?",
  event: {
    id: `evt-${id}`,
    title,
    starts_at: "2099-12-05T18:00:00Z",
    timezone: "Africa/Lagos",
    cover_url: null,
    host: zainab,
  },
  created_at: "2026-12-05T10:00:00Z",
});

describe("InviteInboxScreen", () => {
  beforeEach(() => {
    mineInvites.mockResolvedValue({
      items: [
        myInvite("a", "Studio Evening"),
        myInvite("b", "Capsule Preview"),
      ],
      next_cursor: null,
    });
  });

  it("asks for pending invites and shows each as a 3:4 card with its message", async () => {
    render(<InviteInboxScreen />);
    const cards = await screen.findAllByTestId("invite");
    expect(mineInvites).toHaveBeenCalledWith("pending");
    expect(cards).toHaveLength(2);
    expect(cards[0]).toHaveTextContent("Studio Evening");
    expect(cards[0]).toHaveTextContent("Atelier Zainab");
    expect(within(cards[0]!).getByTestId("invite-message")).toHaveTextContent(
      "Would you show three looks?",
    );
    expect(aspectOf(cards[0]!)).toBe("aspect-[129.667/172]");
  });

  it("Accept and Decline each answer once and take the invite off the list", async () => {
    const user = userEvent.setup();
    accept.mockResolvedValue({});
    decline.mockResolvedValue({});
    render(<InviteInboxScreen />);
    const cards = await screen.findAllByTestId("invite");
    await user.click(within(cards[0]!).getByRole("button", { name: "Accept" }));
    await waitFor(() => expect(accept).toHaveBeenCalledWith("a"));
    await waitFor(() =>
      expect(screen.getAllByTestId("invite")).toHaveLength(1),
    );
    await user.click(screen.getByRole("button", { name: "Decline" }));
    await waitFor(() => expect(decline).toHaveBeenCalledWith("b"));
    expect(await screen.findByText("No invites waiting")).toBeVisible();
  });

  it("is for designers; a shopper is told so", () => {
    account.current = { designer: { enabled: false } };
    render(<InviteInboxScreen />);
    expect(screen.getByText("Invites are for designers")).toBeVisible();
  });

  it("loads as the same grid of the same tile shape", async () => {
    let resolve: (v: unknown) => void = () => undefined;
    mineInvites.mockReturnValue(new Promise((r) => (resolve = r)));
    render(<InviteInboxScreen />);
    const skeleton = screen.getByTestId("invites-skeleton");
    const skeletonColumns = columnsOf(within(skeleton).getByRole("list"));
    const skeletonAspect = aspectOf(
      within(skeleton).getAllByTestId("invite-skeleton")[0]!,
    );
    resolve({ items: [myInvite("a", "Studio Evening")], next_cursor: null });
    const card = await screen.findByTestId("invite");
    expect(columnsOf(card.closest('[role="list"]'))).toEqual(skeletonColumns);
    expect(aspectOf(card)).toBe(skeletonAspect);
  });
});

const myTicket = (id: string, code: string): MyTicket => ({
  ticket: { id, code },
  order: {
    id: "o1",
    status: "paid",
    quantity: 2,
    amount_minor: 3000,
    currency: "GBP",
    reference: "r",
    tier: tier(),
  },
  event: {
    id: "evt-1",
    title: "Ankara Night Market",
    starts_at: "2099-12-05T18:00:00Z",
    ends_at: "2099-12-05T21:00:00Z",
    timezone: "Africa/Lagos",
    cover_url: null,
    online: false,
    host: kola,
  },
});

describe("MyTicketsScreen", () => {
  it("shows every ticket with its code on a 3:4 card", async () => {
    mineTickets.mockResolvedValue({
      items: [myTicket("k1", "APR-AAA111"), myTicket("k2", "APR-BBB222")],
      next_cursor: null,
    });
    renderWithToasts(<MyTicketsScreen />);
    const cards = await screen.findAllByTestId("my-ticket");
    expect(cards).toHaveLength(2);
    expect(within(cards[0]!).getByTestId("ticket-code")).toHaveTextContent(
      "APR-AAA111",
    );
    expect(cards[0]).toHaveTextContent("Ankara Night Market");
    expect(aspectOf(cards[0]!)).toBe("aspect-[129.667/172]");
    expect(
      screen.getByRole("button", { name: "Copy code APR-BBB222" }),
    ).toBeVisible();
  });

  it("says plainly when there are none", async () => {
    mineTickets.mockResolvedValue({ items: [], next_cursor: null });
    renderWithToasts(<MyTicketsScreen />);
    expect(await screen.findByText("No tickets yet")).toBeVisible();
    expect(screen.getByRole("link", { name: "Browse Events" })).toHaveAttribute(
      "href",
      "/dashboard/events",
    );
  });

  it("loads as the same grid of the same tile shape", async () => {
    let resolve: (v: unknown) => void = () => undefined;
    mineTickets.mockReturnValue(new Promise((r) => (resolve = r)));
    renderWithToasts(<MyTicketsScreen />);
    const skeleton = screen.getByTestId("tickets-skeleton");
    const skeletonColumns = columnsOf(within(skeleton).getByRole("list"));
    const skeletonAspect = aspectOf(
      within(skeleton).getAllByTestId("ticket-skeleton")[0]!,
    );
    resolve({ items: [myTicket("k1", "APR-AAA111")], next_cursor: null });
    const card = await screen.findByTestId("my-ticket");
    expect(columnsOf(card.closest('[role="list"]'))).toEqual(skeletonColumns);
    expect(aspectOf(card)).toBe(skeletonAspect);
  });
});
