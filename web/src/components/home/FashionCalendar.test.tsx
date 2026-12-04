// FashionCalendar — the C46 picture slideshow: pinned stage with scroll-driven
// pictures and walker, the Reduce Motion gallery, and the date-only copy rule.
import { existsSync } from "node:fs";
import { join } from "node:path";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { act, render, screen, within } from "@testing-library/react";
import { hydrateRoot } from "react-dom/client";
import { renderToString } from "react-dom/server";
import {
  FASHION_EVENTS,
  dateLine,
  eventLocation,
  eventSlug,
  slideshowEvents,
} from "@/data/fashion-events";
import { FashionCalendar } from "./FashionCalendar";

const TODAY = "2026-12-04";
const ORDER = slideshowEvents(TODAY);
const STAGE_PX = 1000;
const NAV_PX = 64;
const PUBLIC_DIR = join(process.cwd(), "public", "landing", "fashion-weeks");

function setReducedMotion(reduced: boolean): void {
  window.matchMedia = ((query: string) => ({
    matches: reduced && query.includes("prefers-reduced-motion"),
    media: query,
    onchange: null,
    addListener: () => {},
    removeListener: () => {},
    addEventListener: () => {},
    removeEventListener: () => {},
    dispatchEvent: () => false,
  })) as unknown as typeof window.matchMedia;
}

afterEach(() => {
  vi.unstubAllGlobals();
  setReducedMotion(false);
});

describe("FashionCalendar copy", () => {
  beforeEach(() => setReducedMotion(false));

  it("keeps the section anchor and a hidden heading as its only title", () => {
    const { container } = render(<FashionCalendar today={TODAY} />);
    const section = container.querySelector("#fashion-weeks");
    expect(section).not.toBeNull();
    const heading = screen.getByRole("heading", {
      level: 2,
      name: "Fashion Weeks and Runways",
    });
    expect(heading).toHaveClass("sr-only");
    expect(section).toHaveAttribute("aria-labelledby", heading.id);
  });

  it("renders every event's name, city and dates as real text", () => {
    render(<FashionCalendar today={TODAY} />);
    expect(ORDER).toHaveLength(26);
    const slides = screen.getAllByTestId("fashion-slide");
    expect(slides).toHaveLength(26);
    ORDER.forEach((event, index) => {
      const slide = within(slides[index]);
      expect(
        slide.getByRole("heading", { level: 3, name: event.name }),
      ).toBeInTheDocument();
      expect(slide.getByText(eventLocation(event))).toBeInTheDocument();
      expect(slide.getByText(dateLine(event, TODAY))).toBeInTheDocument();
    });
  });

  it("carries no other copy, links or list controls", () => {
    const { container } = render(<FashionCalendar today={TODAY} />);
    expect(screen.queryAllByRole("link")).toHaveLength(0);
    expect(screen.queryAllByRole("button")).toHaveLength(0);
    expect(
      screen.queryByText(
        /runway calendar|featured|month by month|typical months|show all|organiser/i,
      ),
    ).not.toBeInTheDocument();
    const allowed = new Set<string>([
      "Fashion Weeks and Runways",
      "Illustration",
    ]);
    for (const event of ORDER) {
      allowed.add(event.name);
      allowed.add(eventLocation(event));
      allowed.add(dateLine(event, TODAY));
    }
    const leaves = [...container.querySelectorAll("h2, h3, p, span")].filter(
      (node) => node.children.length === 0,
    );
    for (const node of leaves) {
      const text = node.textContent ?? "";
      if (/^\d{2} \/ 26$/.test(text)) continue;
      expect(allowed.has(text), text).toBe(true);
    }
  });

  it("labels each picture as an illustration of its event", () => {
    render(<FashionCalendar today={TODAY} />);
    for (const event of ORDER) {
      const picture = screen.getByAltText(`Illustration for ${event.name}`);
      const slug = eventSlug(event.name);
      expect(picture.getAttribute("src")).toBe(
        `/landing/fashion-weeks/${slug}-1280.webp`,
      );
      expect(picture.getAttribute("srcset")).toBe(
        `/landing/fashion-weeks/${slug}-1280.webp 1280w, /landing/fashion-weeks/${slug}.webp 2048w`,
      );
    }
    expect(screen.getAllByText("Illustration")).toHaveLength(1);
  });

  it("loads the first two pictures eagerly and the rest lazily", () => {
    render(<FashionCalendar today={TODAY} />);
    ORDER.forEach((event, index) => {
      expect(
        screen.getByAltText(`Illustration for ${event.name}`),
        event.name,
      ).toHaveAttribute("loading", index < 2 ? "eager" : "lazy");
    });
  });

  it("ships every picture, the walker clips and the poster", () => {
    for (const event of FASHION_EVENTS) {
      const slug = eventSlug(event.name);
      expect(existsSync(join(PUBLIC_DIR, `${slug}.webp`)), slug).toBe(true);
      expect(existsSync(join(PUBLIC_DIR, `${slug}-1280.webp`)), slug).toBe(
        true,
      );
    }
    for (const file of ["walker.webm", "walker.mov", "walker-poster.webp"]) {
      expect(existsSync(join(PUBLIC_DIR, file)), file).toBe(true);
    }
  });
});

describe("FashionCalendar pinned slideshow", () => {
  beforeEach(() => setReducedMotion(false));

  it("pins a stage inside a track about 26 stage heights tall", () => {
    render(<FashionCalendar today={TODAY} />);
    expect(screen.getByTestId("fashion-stage")).toHaveClass("sticky");
    expect(screen.getByTestId("fashion-track").style.height).toMatch(/2600svh/);
    expect(screen.queryByTestId("fashion-gallery")).not.toBeInTheDocument();
    expect(screen.getByTestId("fashion-progress")).toHaveTextContent("01 / 26");
  });

  it("offers the HEVC clip to Safari first, then WebM, behind the poster", () => {
    const { container } = render(<FashionCalendar today={TODAY} />);
    const video = container.querySelector("video")!;
    expect(video).toHaveAttribute(
      "poster",
      "/landing/fashion-weeks/walker-poster.webp",
    );
    expect(video.muted).toBe(true);
    expect(video).not.toHaveAttribute("autoplay");
    const sources = [...video.querySelectorAll("source")];
    expect(sources.map((s) => s.getAttribute("src"))).toEqual([
      "/landing/fashion-weeks/walker.mov",
      "/landing/fashion-weeks/walker.webm",
    ]);
    expect(sources[0].getAttribute("type")).toContain("hvc1");
  });

  it("scrubs pictures, text, progress and the walker with scroll", () => {
    const queue: FrameRequestCallback[] = [];
    vi.stubGlobal("requestAnimationFrame", (cb: FrameRequestCallback) => {
      queue.push(cb);
      return queue.length;
    });
    const scroll = () =>
      act(() => {
        window.dispatchEvent(new Event("scroll"));
        queue.splice(0).forEach((cb) => cb(0));
      });
    vi.stubGlobal("cancelAnimationFrame", () => {});
    const heights = new Map<string, number>([
      ["fashion-track", 26 * STAGE_PX],
      ["fashion-stage", STAGE_PX],
    ]);
    vi.spyOn(HTMLElement.prototype, "offsetHeight", "get").mockImplementation(
      function (this: HTMLElement) {
        return heights.get(this.dataset.testid ?? "") ?? 0;
      },
    );
    let scrolled = 0;
    vi.spyOn(HTMLElement.prototype, "getBoundingClientRect").mockImplementation(
      function (this: HTMLElement) {
        const top =
          this.dataset.testid === "fashion-track" ? NAV_PX - scrolled : 0;
        return {
          top,
          bottom: top,
          left: 0,
          right: 0,
          width: 0,
          height: 0,
          x: 0,
          y: top,
          toJSON: () => ({}),
        };
      },
    );

    const { container } = render(<FashionCalendar today={TODAY} />);
    const video = container.querySelector("video")!;
    Object.defineProperty(video, "duration", { value: 5, configurable: true });
    let currentTime = 0;
    Object.defineProperty(video, "currentTime", {
      get: () => currentTime,
      set: (value: number) => {
        currentTime = value;
      },
      configurable: true,
    });
    const pictures = () =>
      [
        ...container.querySelectorAll<HTMLElement>(
          '[data-testid="fashion-picture"]',
        ),
      ].map((node) => node.style.opacity);
    const texts = () =>
      screen
        .getAllByRole("heading", { level: 3 })
        .map((node) => (node.parentElement as HTMLElement).style.opacity);

    // slide 5 is the centred picture when 5 of the 25 scroll units are done
    scrolled = 5 * STAGE_PX;
    scroll();
    expect(pictures()[5]).toBe("1");
    expect(pictures()[0]).toBe("0");
    expect(pictures()[6]).toBe("0");
    expect(texts()[5]).toBe("1");
    expect(screen.getByTestId("fashion-progress")).toHaveTextContent("06 / 26");
    expect(currentTime).toBeCloseTo(2.5, 5);

    // halfway between slides 5 and 6 both pictures hold half, text is gone
    scrolled = 5.5 * STAGE_PX;
    scroll();
    expect(Number(pictures()[5])).toBeCloseTo(0.5, 5);
    expect(Number(pictures()[6])).toBeCloseTo(0.5, 5);
    expect(texts()[5]).toBe("0");
    expect(texts()[6]).toBe("0");

    // the walker clip moves with scroll
    scrolled = 5.25 * STAGE_PX;
    scroll();
    expect(currentTime).toBeCloseTo(0.75 * 5, 5);

    // the counter rounds to the nearest slide
    scrolled = 5.75 * STAGE_PX;
    scroll();
    expect(screen.getByTestId("fashion-progress")).toHaveTextContent("07 / 26");
    scrolled = 5.25 * STAGE_PX;
    scroll();

    // only slides near the active one keep a picture in the page
    const hidden = [
      ...container.querySelectorAll<HTMLElement>(
        '[data-testid="fashion-picture"]',
      ),
    ].filter((node) => node.classList.contains("hidden")).length;
    expect(hidden).toBe(26 - 5);
  });
});

describe("FashionCalendar Reduce Motion", () => {
  beforeEach(() => setReducedMotion(true));

  it("renders a swipeable gallery with no pinning or scrubbing", () => {
    const { container } = render(<FashionCalendar today={TODAY} />);
    const gallery = screen.getByRole("region", {
      name: "Fashion weeks gallery",
    });
    expect(gallery).toHaveAttribute("tabindex", "0");
    expect(gallery).toHaveClass("overflow-x-auto", "snap-x");
    expect(screen.queryByTestId("fashion-stage")).not.toBeInTheDocument();
    expect(screen.queryByTestId("fashion-track")).not.toBeInTheDocument();
    expect(container.querySelector("video")).toBeNull();
  });

  it("shows a still picture, the walker poster and the dates per event", () => {
    render(<FashionCalendar today={TODAY} />);
    const slides = screen.getAllByTestId("fashion-slide");
    expect(slides).toHaveLength(26);
    ORDER.forEach((event, index) => {
      const slide = within(slides[index]);
      expect(
        slide.getByRole("heading", { level: 3, name: event.name }),
      ).toBeInTheDocument();
      expect(slide.getByText(eventLocation(event))).toBeInTheDocument();
      expect(slide.getByText(dateLine(event, TODAY))).toBeInTheDocument();
      expect(slide.getByText("Illustration")).toBeInTheDocument();
      expect(
        slide.getByAltText(`Illustration for ${event.name}`),
      ).toBeInTheDocument();
      expect(
        slide.getByText(`${String(index + 1).padStart(2, "0")} / 26`),
      ).toBeInTheDocument();
      expect(
        slide
          .getAllByRole("presentation", { hidden: true })
          .some(
            (img) =>
              img.getAttribute("src") ===
              "/landing/fashion-weeks/walker-poster.webp",
          ),
      ).toBe(true);
    });
  });
});

describe("FashionCalendar server render", () => {
  it("renders the gallery on the server and hydrates into the slideshow without a mismatch", async () => {
    setReducedMotion(false);
    const errors = vi.spyOn(console, "error").mockImplementation(() => {});
    const view = renderToString(<FashionCalendar today={TODAY} />);
    const container = document.createElement("div");
    container.innerHTML = view;
    document.body.append(container);
    expect(container.querySelectorAll("li")).toHaveLength(26);
    expect(container.querySelector("video")).toBeNull();
    for (const event of ORDER) {
      expect(container.textContent).toContain(event.name);
      expect(container.textContent).toContain(dateLine(event, TODAY));
    }

    await act(async () => {
      hydrateRoot(container, <FashionCalendar today={TODAY} />);
    });

    expect(container.querySelector("video")).not.toBeNull();
    expect(container.querySelectorAll("li")).toHaveLength(26);
    expect(errors).not.toHaveBeenCalled();
    errors.mockRestore();
    container.remove();
  });
});
