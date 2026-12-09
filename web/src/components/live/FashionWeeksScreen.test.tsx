import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { ApiError } from "@/lib/api";
import { aspectOf, columnsOf } from "@/components/ui/test-layout";
import { event, stream, week } from "./fixtures";

const list = vi.fn();
const get = vi.fn();
vi.mock("@/models/repositories/live-repo", () => ({
  fashionWeeksRepo: {
    list: (...a: unknown[]) => list(...a),
    get: (...a: unknown[]) => get(...a),
  },
}));

const push = vi.fn();
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, back: vi.fn(), replace: vi.fn() }),
}));

import { FashionWeeksScreen } from "./FashionWeeksScreen";

const weeks = () => [
  week(),
  week({
    id: "fw-2",
    slug: "edo-carnival",
    name: "Edo Carnival",
    city: "Benin City",
    runway_count: 2,
    event_count: 6,
  }),
  week({
    id: "fw-3",
    slug: "accra-fashion-week",
    name: "Accra Fashion Week",
    city: "Accra",
    country: "Ghana",
  }),
];

const full = () =>
  week({
    runways: [
      stream({
        id: "r1",
        status: "scheduled",
        scheduled_at: "2099-12-12T18:00:00Z",
        title: "Opening Runway",
      }),
    ],
    events: [event({ id: "e1", title: "Lagos Designers Pop-Up" })],
  });

beforeEach(() => {
  list.mockReset().mockResolvedValue({ items: weeks() });
  get.mockReset().mockResolvedValue(full());
  HTMLElement.prototype.scrollIntoView = vi.fn();
});

describe("FashionWeeksScreen", () => {
  it("shows the week's picture strip under its card, and none for a week without", async () => {
    get.mockResolvedValue({
      ...full(),
      pictures: [
        {
          kind: "runway",
          url: "/landing/fashion-weeks/lagos-fashion-week.webp",
        },
        { kind: "pit", url: "/landing/fashion-weeks/edo-carnival.webp" },
      ],
    });
    render(<FashionWeeksScreen />);
    const pane = await screen.findByTestId("fashion-week");
    const strip = await within(pane).findByTestId("week-picture-strip");
    expect(
      within(strip)
        .getAllByRole("button")
        .map((b) => b.getAttribute("aria-label")),
    ).toEqual(["The Runway", "Photographers’ Pit"]);
    const card = within(pane).getByTestId("fashion-week-card");
    expect(
      card.compareDocumentPosition(strip) & Node.DOCUMENT_POSITION_FOLLOWING,
    ).toBeTruthy();
  });

  it("draws no strip for a week with no pictures", async () => {
    render(<FashionWeeksScreen />);
    const pane = await screen.findByTestId("fashion-week");
    await within(pane).findByTestId("live-tile");
    expect(within(pane).queryByTestId("week-picture-strip")).toBeNull();
  });

  it("lists the weeks as cards and opens the first with its runways and events", async () => {
    render(<FashionWeeksScreen />);
    const cards = await screen.findAllByTestId("fashion-week-card");
    expect(cards.length).toBeGreaterThanOrEqual(3);
    expect(cards[0]).toHaveAttribute(
      "href",
      "/dashboard/fashion-weeks/africa-fashion-week-nigeria",
    );
    expect(
      screen.getByText("Dates come from each organiser’s public calendar."),
    ).toBeInTheDocument();
    const pane = await screen.findByTestId("fashion-week");
    expect(await within(pane).findByTestId("live-tile")).toHaveTextContent(
      "Sat 12 Dec · 7 PM",
    );
    expect(within(pane).getByTestId("event-row")).toHaveTextContent(
      "Lagos Designers Pop-Up",
    );
    expect(get).toHaveBeenCalledWith("africa-fashion-week-nigeria");
  });

  it("one event keeps the whole width; two or more go two across", async () => {
    render(<FashionWeeksScreen />);
    const pane = await screen.findByTestId("fashion-week");
    const one = await within(pane).findByRole("list", { name: "Events" });
    expect(await within(one).findAllByTestId("event-row")).toHaveLength(1);
    expect(one.className).not.toMatch(/grid-cols-2/);
  });

  it("a country chip narrows the list", async () => {
    const user = userEvent.setup();
    render(<FashionWeeksScreen />);
    await screen.findAllByTestId("fashion-week-card");
    await user.click(screen.getByRole("button", { name: "Ghana" }));
    const list = screen.getByRole("list", { name: "Fashion weeks" });
    expect(within(list).getAllByTestId("fashion-week-card")).toHaveLength(1);
    expect(list).toHaveTextContent("Accra Fashion Week");
  });

  it("offers one chip per country the weeks are in, none fixed", async () => {
    list.mockResolvedValue({
      items: [
        week({ id: "fw-k", slug: "nairobi-fw", country: "Kenya" }),
        week({ id: "fw-f", slug: "paris-fw", country: "France" }),
      ],
    });
    render(<FashionWeeksScreen />);
    await screen.findAllByTestId("fashion-week-card");
    const chips = screen.getByRole("group", { name: "Filter fashion weeks" });
    expect(
      within(chips)
        .getAllByRole("button")
        .map((b) => b.textContent),
    ).toEqual(["All", "Upcoming", "France", "Kenya"]);
  });

  it("the address picks the open week and marks its card", async () => {
    render(<FashionWeeksScreen selectedSlug="edo-carnival" />);
    await waitFor(() => expect(get).toHaveBeenCalledWith("edo-carnival"));
    const list = await screen.findByRole("list", { name: "Fashion weeks" });
    expect(
      within(list)
        .getAllByTestId("fashion-week-card")
        .find((c) => c.getAttribute("aria-current") === "true"),
    ).toHaveTextContent("Edo Carnival");
  });

  it("the Events chip scrolls to the events and says it is on; See All keeps the week", async () => {
    const user = userEvent.setup();
    render(<FashionWeeksScreen />);
    const pane = await screen.findByTestId("fashion-week");
    await within(pane).findByTestId("event-row");
    await user.click(within(pane).getByRole("button", { name: "Events" }));
    expect(
      within(pane).getByRole("button", { name: "Events" }),
    ).toHaveAttribute("aria-pressed", "true");
    expect(HTMLElement.prototype.scrollIntoView).toHaveBeenCalled();
    expect(within(pane).getByRole("link", { name: /See All/ })).toHaveAttribute(
      "href",
      "/dashboard/events?week=africa-fashion-week-nigeria",
    );
  });

  it("View Shows jumps to the runways", async () => {
    const user = userEvent.setup();
    render(<FashionWeeksScreen />);
    const pane = await screen.findByTestId("fashion-week");
    await within(pane).findByTestId("live-tile");
    await user.click(within(pane).getByRole("button", { name: /View Shows/ }));
    expect(HTMLElement.prototype.scrollIntoView).toHaveBeenCalled();
  });

  it("a week with nothing yet says so under its card", async () => {
    get.mockResolvedValue(week({ runways: [], events: [] }));
    render(<FashionWeeksScreen />);
    expect(
      await screen.findByText("No runways or events yet"),
    ).toBeInTheDocument();
    expect(screen.getByTestId("fashion-week")).toBeInTheDocument();
  });

  it("loads as a skeleton column with the chips off", async () => {
    list.mockReturnValue(new Promise(() => undefined));
    render(<FashionWeeksScreen />);
    expect(screen.getByTestId("fashion-weeks-skeleton")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Upcoming" })).toHaveAttribute(
      "aria-disabled",
      "true",
    );
    // No country is listed before the weeks are read.
    expect(screen.queryByRole("button", { name: "Nigeria" })).toBeNull();
  });

  it("an empty hub says so and offers events", async () => {
    list.mockResolvedValue({ items: [] });
    render(<FashionWeeksScreen />);
    expect(
      await screen.findByText("No fashion weeks listed yet"),
    ).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Browse Events" })).toHaveAttribute(
      "href",
      "/dashboard/events",
    );
  });

  it("a failed hub offers Try Again", async () => {
    const user = userEvent.setup();
    list.mockRejectedValueOnce(new ApiError("internal", "x", 500));
    render(<FashionWeeksScreen />);
    expect(
      await screen.findByText("Couldn't load fashion weeks"),
    ).toBeInTheDocument();
    await user.click(screen.getByRole("button", { name: "Try Again" }));
    expect(
      (await screen.findAllByTestId("fashion-week-card")).length,
    ).toBeGreaterThan(0);
  });

  it("a failed week draws its own error beside the list", async () => {
    get.mockRejectedValue(new ApiError("internal", "x", 500));
    render(<FashionWeeksScreen />);
    expect(
      await screen.findByText("Couldn't load this fashion week"),
    ).toBeInTheDocument();
    expect(screen.getAllByTestId("fashion-week-card").length).toBeGreaterThan(
      0,
    );
  });
});

describe("FashionWeeksScreen skeleton matches the loaded page (R35)", () => {
  it("the list, the cover shape and the pane's tile grid are the loaded ones", async () => {
    list.mockReturnValue(new Promise(() => undefined));
    const loading = render(<FashionWeeksScreen />);
    const skeletonList = screen.getByTestId("fashion-weeks-skeleton");
    const skeletonCover = aspectOf(
      skeletonList.querySelector('[data-testid="fashion-week-card-skeleton"]')!
        .firstElementChild,
    );
    const skeletonTiles = screen
      .getByTestId("fashion-week-skeleton")
      .querySelector('[data-testid="tile-grid-skeleton"] [role="list"]');
    const skeletonItems = skeletonList.querySelectorAll("li").length;
    const skeletonColumns = columnsOf(skeletonList);
    const skeletonTileColumns = columnsOf(skeletonTiles);
    const skeletonTileAspect = aspectOf(
      skeletonTiles!.querySelector('[role="listitem"]')!.firstElementChild,
    );
    loading.unmount();

    list.mockReset().mockResolvedValue({ items: weeks() });
    render(<FashionWeeksScreen />);
    const cards = await screen.findAllByTestId("fashion-week-card");
    const loadedList = cards[0]!.closest("ul");
    const pane = await screen.findByTestId("fashion-week");
    const tile = await within(pane).findByTestId("live-tile");

    expect(skeletonColumns.length).toBeGreaterThan(0);
    expect(skeletonColumns).toEqual(columnsOf(loadedList));
    expect(skeletonCover).toBe("aspect-[129.667/172]");
    expect(aspectOf(cards[0]!.querySelector("span"))).toBe(skeletonCover);
    expect(skeletonItems).toBeGreaterThanOrEqual(2);
    expect(skeletonTileColumns).toEqual(
      columnsOf(tile.closest('[role="list"]')),
    );
    expect(skeletonTileAspect).toBe(aspectOf(tile));
  });
});
