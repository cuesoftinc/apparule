// FashionCalendar — featured strip, month groups, expand control, organiser
// links, and the no-relationship copy rule.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import {
  FASHION_EVENTS,
  collapsedGroups,
  featuredEvents,
  groupByMonth,
  monthOf,
} from "@/data/fashion-events";
import { FashionCalendar } from "./FashionCalendar";

const TODAY = new Date(2026, 11, 4);
const START = monthOf(TODAY);
const allGroups = groupByMonth(FASHION_EVENTS, START);
const previewGroups = collapsedGroups(allGroups);
const preview = previewGroups.flatMap((group) => group.events);
const LINK_NAME = /^(Organiser Site|Organiser Profile|Event Page)/;

beforeEach(() => {
  window.HTMLElement.prototype.scrollIntoView = vi.fn();
});

describe("FashionCalendar", () => {
  it("renders the section heading and lead", () => {
    render(<FashionCalendar today={TODAY} />);
    expect(
      screen.getByRole("heading", { name: "Fashion Weeks and Runways" }),
    ).toBeInTheDocument();
    expect(screen.getByText("Runway Calendar")).toBeInTheDocument();
    expect(
      screen.getByText(/each with a link to its organiser/),
    ).toBeInTheDocument();
  });

  it("renders the featured strip from the data file", () => {
    render(<FashionCalendar today={TODAY} />);
    const cards = screen.getAllByTestId("featured-event");
    expect(cards).toHaveLength(featuredEvents().length);
    expect(
      screen.getByRole("heading", { name: "Featured Events" }),
    ).toBeInTheDocument();
    for (const event of featuredEvents()) {
      expect(
        within(screen.getByTestId("featured-strip")).getByRole("heading", {
          name: event.name,
        }),
      ).toBeInTheDocument();
    }
  });

  it("groups the collapsed calendar by month with event counts", () => {
    render(<FashionCalendar today={TODAY} />);
    const groups = screen.getAllByTestId("month-group");
    const expected = previewGroups;
    expect(groups).toHaveLength(expected.length);
    expected.forEach((group, index) => {
      expect(
        within(groups[index]).getByRole("heading", { name: group.name }),
      ).toBeInTheDocument();
      const count = `${group.events.length} ${group.events.length === 1 ? "Event" : "Events"}`;
      expect(within(groups[index]).getByText(count)).toBeInTheDocument();
    });
    expect(screen.getAllByTestId("calendar-event")).toHaveLength(
      preview.length,
    );
  });

  it("shows Dec, Mar, Apr and May collapsed and nine months expanded on 4 Dec 2026", async () => {
    const user = userEvent.setup();
    render(<FashionCalendar today={TODAY} />);
    const names = () =>
      screen
        .getAllByTestId("month-group")
        .map((g) => within(g).getByRole("heading").textContent);
    expect(names()).toEqual(["December", "March", "April", "May"]);
    await user.click(screen.getByRole("button", { name: "Show All Events" }));
    expect(names()).toEqual([
      "December",
      "March",
      "April",
      "May",
      "June",
      "August",
      "September",
      "October",
      "November",
    ]);
  });

  it("starts the calendar at the injected month", () => {
    render(<FashionCalendar today={new Date(2026, 5, 15)} />);
    expect(
      screen
        .getAllByTestId("month-group")
        .map((g) => within(g).getByRole("heading").textContent),
    ).toEqual(["June", "August", "September", "October"]);
  });

  it("expands to every event and collapses again", async () => {
    const user = userEvent.setup();
    render(<FashionCalendar today={TODAY} />);
    const toggle = screen.getByRole("button", { name: "Show All Events" });
    expect(toggle).toHaveAttribute("aria-expanded", "false");
    expect(toggle).toHaveAttribute("aria-controls", "fashion-months");

    await user.click(toggle);
    const open = screen.getByRole("button", { name: "Show Fewer Events" });
    expect(open).toHaveAttribute("aria-expanded", "true");
    expect(screen.getAllByTestId("calendar-event")).toHaveLength(
      FASHION_EVENTS.length,
    );
    expect(screen.getAllByTestId("month-group")).toHaveLength(allGroups.length);

    await user.click(open);
    expect(screen.getAllByTestId("calendar-event")).toHaveLength(
      preview.length,
    );
  });

  it("opens every organiser page in a new tab with rel noreferrer", async () => {
    const user = userEvent.setup();
    render(<FashionCalendar today={TODAY} />);
    await user.click(screen.getByRole("button", { name: "Show All Events" }));
    const links = screen.getAllByRole("link", { name: LINK_NAME });
    // one link per featured card plus one per calendar row
    expect(links).toHaveLength(featuredEvents().length + FASHION_EVENTS.length);
    for (const link of links) {
      expect(link).toHaveAttribute("target", "_blank");
      expect(link.getAttribute("rel")).toContain("noreferrer");
      expect(link.getAttribute("href")).toMatch(/^https:\/\//);
    }
    const urls = new Set(FASHION_EVENTS.map((e) => e.linkUrl));
    for (const link of links) {
      expect(urls.has(link.getAttribute("href") ?? "")).toBe(true);
    }
  });

  it("names each link by its event and link kind", async () => {
    const user = userEvent.setup();
    render(<FashionCalendar today={TODAY} />);
    expect(
      screen.getAllByRole("link", {
        name: "Organiser Site, Lagos Fashion Week (opens in a new tab)",
      }),
    ).toHaveLength(1);
    await user.click(screen.getByRole("button", { name: "Show All Events" }));
    expect(
      screen.getAllByRole("link", {
        name: "Organiser Site, Lagos Fashion Week (opens in a new tab)",
      }),
    ).toHaveLength(2);
    expect(
      screen.getAllByRole("link", {
        name: "Event Page, Egbaliganza (Lisabi Festival grand finale) (opens in a new tab)",
      }),
    ).toHaveLength(1);
  });

  it("shows each event's date line verbatim and nothing else", async () => {
    const user = userEvent.setup();
    const { container } = render(<FashionCalendar today={TODAY} />);
    await user.click(screen.getByRole("button", { name: "Show All Events" }));
    const text = container.textContent ?? "";
    for (const event of FASHION_EVENTS) {
      expect(text, event.name).toContain(event.dateLine);
    }
    const lines = container.querySelectorAll("p");
    const dateLines = [...lines].filter((p) =>
      /^(Next edition|Latest edition|Typically) /.test(
        (p.textContent ?? "").split(" · ").pop() ?? "",
      ),
    );
    expect(dateLines).toHaveLength(
      FASHION_EVENTS.length + featuredEvents().length,
    );
    expect(text).not.toMatch(/upcoming/i);
  });

  it("lists no trade fairs or awards nights", async () => {
    const user = userEvent.setup();
    const { container } = render(<FashionCalendar today={TODAY} />);
    await user.click(screen.getByRole("button", { name: "Show All Events" }));
    expect(container.textContent ?? "").not.toMatch(
      /source textile|nigeriatex|canex|trade fair|awards/i,
    );
  });

  it("states the typical-month and latest-edition rule", () => {
    render(<FashionCalendar today={TODAY} />);
    expect(
      screen.getAllByText(/each link opens the event's own page/).length,
    ).toBeGreaterThanOrEqual(1);
    expect(
      screen.getAllByText("Typical Months, Latest Editions").length,
    ).toBeGreaterThanOrEqual(1);
  });

  it("never implies a relationship with an organiser", async () => {
    const user = userEvent.setup();
    const { container } = render(<FashionCalendar today={TODAY} />);
    await user.click(screen.getByRole("button", { name: "Show All Events" }));
    expect(container.textContent ?? "").not.toMatch(
      /partner|official|endorse|sponsor|collaborat/i,
    );
    expect(container.querySelectorAll("img, svg image")).toHaveLength(0);
  });

  it("enables month chips only for months that have events", () => {
    render(<FashionCalendar today={TODAY} />);
    const nav = screen.getByRole("navigation", { name: "Jump to month" });
    const chips = within(nav).getAllByRole("button");
    expect(chips).toHaveLength(12);
    expect(chips.map((chip) => chip.textContent)).toEqual([
      "Dec",
      "Jan",
      "Feb",
      "Mar",
      "Apr",
      "May",
      "Jun",
      "Jul",
      "Aug",
      "Sep",
      "Oct",
      "Nov",
    ]);
    const withEvents = new Set<string>(["Dec", "Mar", "Apr", "May"]);
    for (const chip of chips) {
      expect(chip.hasAttribute("disabled")).toBe(
        !withEvents.has(chip.textContent ?? ""),
      );
    }
    expect(chips[0]).toHaveAttribute("aria-pressed", "true");
  });

  it("scrolls to a month and marks its chip selected", async () => {
    const user = userEvent.setup();
    render(<FashionCalendar today={TODAY} />);
    const nav = screen.getByRole("navigation", { name: "Jump to month" });
    await user.click(within(nav).getByRole("button", { name: "May" }));
    expect(within(nav).getByRole("button", { name: "May" })).toHaveAttribute(
      "aria-pressed",
      "true",
    );
    expect(window.HTMLElement.prototype.scrollIntoView).toHaveBeenCalled();
  });
});
