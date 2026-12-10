import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { ApiError } from "@/lib/api";
import { ToastProvider } from "@/components/dashboard/toast-context";
import { aspectOf, columnsOf } from "@/components/ui/test-layout";
import { event, eventList } from "./fixtures";

const list = vi.fn();
const get = vi.fn();
const rsvp = vi.fn();
const unrsvp = vi.fn();
const follow = vi.fn();
vi.mock("@/models/repositories/live-repo", () => ({
  eventsRepo: {
    list: (...a: unknown[]) => list(...a),
    get: (...a: unknown[]) => get(...a),
    rsvp: (...a: unknown[]) => rsvp(...a),
    unrsvp: (...a: unknown[]) => unrsvp(...a),
  },
  followRepo: { follow: (...a: unknown[]) => follow(...a), unfollow: vi.fn() },
}));

const account = vi.hoisted(() => ({
  current: { designer: { enabled: false }, roles: [] } as Record<
    string,
    unknown
  >,
}));
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({ status: "signed_in", account: account.current }),
}));

const push = vi.fn();
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, back: vi.fn(), replace: vi.fn() }),
}));

import { EventsScreen } from "./EventsScreen";

const page = (items = eventList()) => ({ items, next_cursor: null });
const renderScreen = (props = {}) =>
  render(
    <ToastProvider>
      <EventsScreen {...props} />
    </ToastProvider>,
  );

beforeEach(() => {
  account.current = { designer: { enabled: false }, roles: [] };
  list.mockReset().mockResolvedValue(page());
  get
    .mockReset()
    .mockImplementation((id: string) =>
      Promise.resolve(eventList().find((e) => e.id === id) ?? event()),
    );
  rsvp.mockReset();
  unrsvp.mockReset();
  follow.mockReset().mockResolvedValue(undefined);
});

describe("EventsScreen", () => {
  it("shows the next event as a card, the rest as rows, and opens the first in the pane", async () => {
    renderScreen();
    const card = await screen.findByTestId("event-card");
    expect(card).toHaveTextContent("Ankara Night Market");
    expect(card).toHaveTextContent("128 going");
    const rows = screen.getAllByTestId("event-row");
    expect(rows).toHaveLength(2);
    expect(rows[0]).toHaveTextContent("Aso Oke Open Studio");
    expect(rows[0]).toHaveTextContent("House of Adé · Ibadan");
    expect(rows[0]).toHaveAttribute("href", "/dashboard/events/evt-2");
    expect(await screen.findByTestId("event-detail")).toHaveAttribute(
      "data-phase",
      "upcoming",
    );
    expect(get).toHaveBeenCalledWith("evt-1");
  });

  it("the open event is the one in the address and its row is marked", async () => {
    renderScreen({ selectedId: "evt-3" });
    await screen.findByTestId("event-card");
    await waitFor(() => expect(get).toHaveBeenCalledWith("evt-3"));
    expect(
      screen
        .getAllByTestId("event-row")
        .find((r) => r.getAttribute("aria-current") === "true"),
    ).toHaveTextContent("Bridal Capsule Preview");
  });

  it("a city chip asks for that city and says which one is on", async () => {
    const user = userEvent.setup();
    renderScreen();
    await screen.findByTestId("event-card");
    list.mockResolvedValue(page([eventList()[2]]));
    await user.click(screen.getByRole("button", { name: "Abuja" }));
    await waitFor(() =>
      expect(list).toHaveBeenLastCalledWith({ city: "Abuja" }),
    );
    expect(await screen.findByTestId("event-card")).toHaveTextContent(
      "Bridal Capsule Preview",
    );
    expect(screen.getByRole("button", { name: "Abuja" })).toHaveAttribute(
      "aria-pressed",
      "true",
    );
  });

  it("This Week asks for the next seven days", async () => {
    const user = userEvent.setup();
    renderScreen();
    await screen.findByTestId("event-card");
    await user.click(screen.getByRole("button", { name: "This Week" }));
    await waitFor(() => {
      const q = list.mock.calls.at(-1)?.[0];
      expect(Date.parse(q.to) - Date.parse(q.from)).toBe(7 * 86_400_000);
    });
  });

  it("a fashion week address narrows to that week and offers its chip", async () => {
    renderScreen({ weekSlug: "afw" });
    await screen.findByTestId("event-card");
    expect(list).toHaveBeenCalledWith({ fashionWeek: "afw" });
    expect(
      screen.getByRole("button", { name: "This Fashion Week" }),
    ).toHaveAttribute("aria-pressed", "true");
  });

  it("an answer on the card moves the count at once and keeps the saved event", async () => {
    const user = userEvent.setup();
    rsvp.mockImplementation(async () => ({
      ...eventList()[0],
      going_count: 129,
      my_rsvp: { state: "going" },
    }));
    renderScreen();
    const card = await screen.findByTestId("event-card");
    await user.click(within(card).getByRole("button", { name: "Going" }));
    expect(card).toHaveTextContent("129 going");
    expect(within(card).getByRole("button", { name: "Going" })).toHaveAttribute(
      "aria-pressed",
      "true",
    );
    expect(rsvp).toHaveBeenCalledWith("evt-1", "going");
    // The pane shows the same answer.
    await waitFor(() =>
      expect(
        within(screen.getByTestId("event-detail")).getByRole("button", {
          name: "Going",
        }),
      ).toHaveAttribute("aria-pressed", "true"),
    );
  });

  it("a failed answer rolls back and says why", async () => {
    const user = userEvent.setup();
    rsvp.mockRejectedValue(new ApiError("event_cancelled", "x", 409));
    renderScreen();
    const card = await screen.findByTestId("event-card");
    await screen.findByTestId("event-detail");
    await user.click(within(card).getByRole("button", { name: "Going" }));
    await waitFor(() => expect(card).toHaveTextContent("128 going"));
    expect(
      await screen.findByText("This event was cancelled"),
    ).toBeInTheDocument();
  });

  it("a second tap on the same answer clears it", async () => {
    const user = userEvent.setup();
    list.mockResolvedValue(
      page([{ ...eventList()[0], my_rsvp: { state: "going" } }]),
    );
    get.mockResolvedValue({ ...eventList()[0], my_rsvp: { state: "going" } });
    unrsvp.mockResolvedValue({ ...eventList()[0] });
    renderScreen();
    const card = await screen.findByTestId("event-card");
    await user.click(within(card).getByRole("button", { name: "Going" }));
    expect(unrsvp).toHaveBeenCalledWith("evt-1");
  });

  it("Follow on the pane follows the host", async () => {
    const user = userEvent.setup();
    renderScreen();
    const pane = await screen.findByTestId("event-detail");
    await user.click(within(pane).getByRole("button", { name: "Follow" }));
    expect(follow).toHaveBeenCalledWith("kola.studio");
    expect(
      await within(pane).findByRole("button", { name: "Following" }),
    ).toBeInTheDocument();
  });

  it("loads as a skeleton column with the chips off", async () => {
    list.mockReturnValue(new Promise(() => undefined));
    renderScreen();
    expect(screen.getByTestId("events")).toHaveAttribute(
      "data-state",
      "loading",
    );
    expect(screen.getByTestId("events-skeleton")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Lagos" })).toHaveAttribute(
      "aria-disabled",
      "true",
    );
    // the phone's header and the wide title row each carry Host
    for (const host of screen.getAllByRole("link", { name: "Host" })) {
      expect(host).toHaveAttribute("href", "/dashboard/events/new");
    }
  });

  it("an empty list says so and offers the fashion weeks", async () => {
    list.mockResolvedValue(page([]));
    renderScreen();
    expect(await screen.findByText("No events yet")).toBeInTheDocument();
    expect(
      screen.getByRole("link", { name: "Browse Fashion Weeks" }),
    ).toHaveAttribute("href", "/dashboard/fashion-weeks");
  });

  it("an error offers Try Again", async () => {
    const user = userEvent.setup();
    list.mockRejectedValueOnce(new ApiError("internal", "x", 500));
    renderScreen();
    expect(await screen.findByText("Couldn't load events")).toBeInTheDocument();
    await user.click(screen.getByRole("button", { name: "Try Again" }));
    expect(await screen.findByTestId("event-card")).toBeInTheDocument();
  });

  it("an event that can't be read draws the pane's own error beside the list", async () => {
    get.mockRejectedValue(new ApiError("internal", "x", 500));
    renderScreen({ selectedId: "evt-2" });
    expect(
      await screen.findByText("Couldn't load this event"),
    ).toBeInTheDocument();
    expect(screen.getByTestId("event-card")).toBeInTheDocument();
  });
});

describe("EventsScreen skeleton matches the loaded page (R35)", () => {
  it("the next event's cover is the loaded cover shape and the rows are as many across", async () => {
    list.mockReturnValue(new Promise(() => undefined));
    const loading = renderScreen();
    const skeleton = screen.getByTestId("events-skeleton");
    const skeletonCover = aspectOf(
      skeleton.querySelector('[data-testid="event-card-skeleton"]')!
        .firstElementChild,
    );
    const skeletonRows = columnsOf(
      skeleton.querySelector('[data-testid="event-row-skeleton"]')!
        .parentElement,
    );
    loading.unmount();

    list.mockReset().mockResolvedValue(page());
    renderScreen();
    const card = await screen.findByTestId("event-card");
    const rows = (await screen.findAllByTestId("event-row"))[0]!;
    expect(skeletonCover).toBe("aspect-[129.667/172]");
    expect(aspectOf(card.querySelector("a"))).toBe(skeletonCover);
    expect(skeletonRows).toEqual(columnsOf(rows.closest("ul")));
  });

  it("a host sees My Events, My Tickets and, as a designer, Invites", async () => {
    account.current = {
      designer: { enabled: true },
      roles: [],
      age_band: "18_plus",
    };
    renderScreen();
    await screen.findByTestId("event-card");
    const nav = screen.getByTestId("your-events");
    const links = within(nav).getAllByRole("link");
    expect(links.map((l) => [l.textContent, l.getAttribute("href")])).toEqual([
      ["My Events", "/dashboard/events/mine"],
      ["My Tickets", "/dashboard/tickets"],
      ["Invites", "/dashboard/events/invites"],
    ]);
  });

  it("a shopper sees only My Tickets", async () => {
    renderScreen();
    await screen.findByTestId("event-card");
    const nav = screen.getByTestId("your-events");
    expect(
      within(nav)
        .getAllByRole("link")
        .map((l) => l.textContent),
    ).toEqual(["My Tickets"]);
  });

  it("an organiser who is not a designer sees My Events but no Invites", async () => {
    account.current = {
      designer: { enabled: false },
      roles: ["organiser"],
      age_band: "18_plus",
    };
    renderScreen();
    await screen.findByTestId("event-card");
    expect(
      within(screen.getByTestId("your-events"))
        .getAllByRole("link")
        .map((l) => l.textContent),
    ).toEqual(["My Events", "My Tickets"]);
  });
});
