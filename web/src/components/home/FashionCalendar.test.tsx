// FashionCalendar — featured strip, month groups, expand control, organiser
// links, and the no-relationship copy rule.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import {
  FASHION_EVENTS,
  featuredEvents,
  groupByMonth,
  isPreviewEvent,
} from "@/data/fashion-events";
import { FashionCalendar } from "./FashionCalendar";

const preview = FASHION_EVENTS.filter(isPreviewEvent);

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
          name: event.name,
        }),
      ).toBeInTheDocument();
    }
  });

  it("groups the collapsed calendar by month with event counts", () => {
    render(<FashionCalendar />);
    const groups = screen.getAllByTestId("month-group");
    const expected = groupByMonth(preview);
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

    await user.click(open);
    expect(screen.getAllByTestId("calendar-event")).toHaveLength(
      preview.length,
    );
  });

  it("opens every organiser page in a new tab with rel noreferrer", async () => {
    const user = userEvent.setup();
    render(<FashionCalendar />);
    await user.click(screen.getByRole("button", { name: "Show All Events" }));
    const links = screen.getAllByRole("link", { name: /Organiser Site/ });
    // one link per featured card plus one per calendar row
    expect(links).toHaveLength(featuredEvents().length + FASHION_EVENTS.length);
    for (const link of links) {
      expect(link).toHaveAttribute("target", "_blank");
      expect(link.getAttribute("rel")).toContain("noreferrer");
      expect(link.getAttribute("href")).toMatch(/^https:\/\//);
    }
    const urls = new Set(FASHION_EVENTS.map((e) => e.organiserUrl));
    for (const link of links) {
      expect(urls.has(link.getAttribute("href") ?? "")).toBe(true);
    }
  });

  it("names each link by its event", () => {
    render(<FashionCalendar />);
    expect(
      screen.getAllByRole("link", {
        name: "Organiser Site, Lagos Fashion Week (opens in a new tab)",
      }).length,
    ).toBeGreaterThanOrEqual(2);
  });

  it("states the typical-month and latest-edition rule", () => {
    render(<FashionCalendar />);
    expect(
      screen.getAllByText(/each link opens the organiser's own site/).length,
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
    const withEvents = new Set<number>(
      groupByMonth(preview).map((g) => g.month),
    );
    chips.forEach((chip, index) => {
      expect(chip.hasAttribute("disabled")).toBe(!withEvents.has(index + 1));
    });
    const first = groupByMonth(preview)[0].month;
    expect(chips[first - 1]).toHaveAttribute("aria-pressed", "true");
  });

  it("scrolls to a month and marks its chip selected", async () => {
    const user = userEvent.setup();
    render(<FashionCalendar />);
    const nav = screen.getByRole("navigation", { name: "Jump to month" });
    await user.click(within(nav).getByRole("button", { name: "Oct" }));
    expect(within(nav).getByRole("button", { name: "Oct" })).toHaveAttribute(
      "aria-pressed",
      "true",
    );
    expect(window.HTMLElement.prototype.scrollIntoView).toHaveBeenCalled();
  });
});
