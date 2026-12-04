// FashionCalendar — featured strip, month groups, expand control, organiser
// links, and the no-relationship copy rule.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import {
  FASHION_EVENTS,
  PREVIEW_MONTH_COUNT,
  eventTitle,
  featuredEvents,
  groupByMonth,
} from "@/data/fashion-events";
import { FashionCalendar } from "./FashionCalendar";

const allGroups = groupByMonth(FASHION_EVENTS);
const previewGroups = allGroups.slice(0, PREVIEW_MONTH_COUNT);
const preview = previewGroups.flatMap((group) => group.events);

beforeEach(() => {
  window.HTMLElement.prototype.scrollIntoView = vi.fn();
});

describe("FashionCalendar", () => {
  it("renders the section heading and lead", () => {
    render(<FashionCalendar />);
    expect(
      screen.getByRole("heading", { name: "Fashion Weeks and Runways" }),
    ).toBeInTheDocument();
    expect(screen.getByText("Runway Calendar")).toBeInTheDocument();
    expect(
      screen.getByText(/each with a link to its organiser/),
    ).toBeInTheDocument();
  });

  it("renders the featured strip from the data file", () => {
    render(<FashionCalendar />);
    const cards = screen.getAllByTestId("featured-event");
    expect(cards).toHaveLength(featuredEvents().length);
    expect(
      screen.getByRole("heading", { name: "Featured Events" }),
    ).toBeInTheDocument();
    for (const event of featuredEvents()) {
      expect(
        within(screen.getByTestId("featured-strip")).getByRole("heading", {
          name: eventTitle(event),
        }),
      ).toBeInTheDocument();
    }
  });

  it("groups the collapsed calendar by month with event counts", () => {
    render(<FashionCalendar />);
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

  it("expands to every event and collapses again", async () => {
    const user = userEvent.setup();
    render(<FashionCalendar />);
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
    render(<FashionCalendar />);
    await user.click(screen.getByRole("button", { name: "Show All Events" }));
    const links = screen.getAllByRole("link", {
      name: /^Organiser (Site|Profile)/,
    });
    // one link per featured card plus one per calendar row
    expect(links).toHaveLength(featuredEvents().length + FASHION_EVENTS.length);
    for (const link of links) {
      expect(link).toHaveAttribute("target", "_blank");
      expect(link.getAttribute("rel")).toContain("noreferrer");
      expect(link.getAttribute("href")).toMatch(/^https:\/\//);
    }
    const urls = new Set(FASHION_EVENTS.map((e) => e.url));
    for (const link of links) {
      expect(urls.has(link.getAttribute("href") ?? "")).toBe(true);
    }
  });

  it("names each link by its event and link kind", async () => {
    const user = userEvent.setup();
    render(<FashionCalendar />);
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
        name: "Organiser Profile, African Fashion Week Ottawa (opens in a new tab)",
      }),
    ).toHaveLength(1);
  });

  it("shows a date label only for events with a latest edition", async () => {
    const user = userEvent.setup();
    const { container } = render(<FashionCalendar />);
    await user.click(screen.getByRole("button", { name: "Show All Events" }));
    const text = container.textContent ?? "";
    const dated = FASHION_EVENTS.filter((e) => e.latest !== "");
    const typical = FASHION_EVENTS.filter((e) => e.latest === "");
    for (const event of dated) {
      expect(text, event.name).toContain(`Latest edition ${event.latest}`);
    }
    expect(text.match(/Latest edition/g)).toHaveLength(
      dated.length + dated.filter((e) => featuredEvents().includes(e)).length,
    );
    for (const event of typical) {
      expect(text, event.name).toContain("Typically");
    }
  });

  it("lists no trade fairs", async () => {
    const user = userEvent.setup();
    const { container } = render(<FashionCalendar />);
    await user.click(screen.getByRole("button", { name: "Show All Events" }));
    expect(container.textContent ?? "").not.toMatch(
      /source textile|nigeriatex|trade fair/i,
    );
  });

  it("states the typical-month and latest-edition rule", () => {
    render(<FashionCalendar />);
    expect(
      screen.getAllByText(/each link opens the organiser's own page/).length,
    ).toBeGreaterThanOrEqual(1);
    expect(
      screen.getAllByText("Typical Months, Latest Editions").length,
    ).toBeGreaterThanOrEqual(1);
  });

  it("never implies a relationship with an organiser", async () => {
    const user = userEvent.setup();
    const { container } = render(<FashionCalendar />);
    await user.click(screen.getByRole("button", { name: "Show All Events" }));
    expect(container.textContent ?? "").not.toMatch(
      /partner|official|endorse|sponsor|collaborat/i,
    );
    expect(container.querySelectorAll("img, svg image")).toHaveLength(0);
  });

  it("enables month chips only for months that have events", () => {
    render(<FashionCalendar />);
    const nav = screen.getByRole("navigation", { name: "Jump to month" });
    const chips = within(nav).getAllByRole("button");
    expect(chips).toHaveLength(12);
    const withEvents = new Set<number>(previewGroups.map((g) => g.month));
    chips.forEach((chip, index) => {
      expect(chip.hasAttribute("disabled")).toBe(!withEvents.has(index + 1));
    });
    const first = previewGroups[0].month;
    expect(chips[first - 1]).toHaveAttribute("aria-pressed", "true");
  });

  it("scrolls to a month and marks its chip selected", async () => {
    const user = userEvent.setup();
    render(<FashionCalendar />);
    const nav = screen.getByRole("navigation", { name: "Jump to month" });
    await user.click(within(nav).getByRole("button", { name: "Jun" }));
    expect(within(nav).getByRole("button", { name: "Jun" })).toHaveAttribute(
      "aria-pressed",
      "true",
    );
    expect(window.HTMLElement.prototype.scrollIntoView).toHaveBeenCalled();
  });
});
