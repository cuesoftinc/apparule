// FashionCalendar — the C46 picture slideshow: pinned stage with scroll-driven
// pictures and walker, the layout spec (walker feet line, ground shadow,
// per-event grade, caption and counter positions), the Reduce Motion gallery
// with no walker, and the date-only copy rule.
import { existsSync, readdirSync } from "node:fs";
import { join } from "node:path";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { act, render, screen, within } from "@testing-library/react";
import { hydrateRoot } from "react-dom/client";
import { renderToString } from "react-dom/server";
import {
  FASHION_EVENTS,
  WALKER_GRADES,
  dateLine,
  eventLocation,
  eventSlug,
  slideshowEvents,
  walkerGrade,
} from "@/data/fashion-events";
import { FashionCalendar } from "./FashionCalendar";

const TODAY = "2026-12-04";
const ORDER = slideshowEvents(TODAY);
const STAGE_PX = 1000;
const NAV_PX = 64;
const PUBLIC_DIR = join(process.cwd(), "public", "landing", "fashion-weeks");
// Walker clip geometry (walker.json): 1080x1920 canvas, feet at y 1830, subject 1699 px tall.
const FEET = 1830 / 1920;
const SUBJECT = 1699 / 1920;

// jsdom writes "1.00" as "1" in style.filter.
function plain(filter: string | null): string {
  return (filter ?? "").replace(/\d+\.\d+/g, (n) => String(Number(n)));
}

function classesOf(node: Element): string[] {
  return (node.getAttribute("class") ?? "").split(/\s+/);
}

// "top-[14.76%]" -> 14.76 for the given variant prefix ("" or "lg:").
function percent(node: Element, prefix: string, property: string): number {
  const token = classesOf(node).find((c) =>
    new RegExp(`^${prefix}${property}-\\[[\\d.]+%\\]$`).test(c),
  );
  expect(token, `${prefix}${property}`).toBeDefined();
  return parseFloat(token!.match(/\[([\d.]+)%\]/)![1]);
}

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

  it("ships nothing else beside the pictures, the clips and the poster", () => {
    const expected = new Set<string>([
      "walker.webm",
      "walker.mov",
      "walker-poster.webp",
    ]);
    for (const event of FASHION_EVENTS) {
      const slug = eventSlug(event.name);
      expected.add(`${slug}.webp`);
      expected.add(`${slug}-1280.webp`);
    }
    expect(new Set(readdirSync(PUBLIC_DIR))).toEqual(expected);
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
    expect(currentTime).toBeCloseTo(0, 5);

    // halfway between slides 5 and 6 both pictures hold half, text is gone
    scrolled = 5.5 * STAGE_PX;
    scroll();
    expect(Number(pictures()[5])).toBeCloseTo(0.5, 5);
    expect(Number(pictures()[6])).toBeCloseTo(0.5, 5);
    expect(texts()[5]).toBe("0");
    expect(texts()[6]).toBe("0");

    // the walker keeps walking through the cross-fade and never fades out
    expect(currentTime).toBeCloseTo(0.5 * 5, 5);
    const walker = screen.getByTestId("fashion-walker");
    expect(walker.style.opacity).toBe("");
    scrolled = 5.25 * STAGE_PX;
    scroll();
    expect(currentTime).toBeCloseTo(0.25 * 5, 5);
    scrolled = 5.9 * STAGE_PX;
    scroll();
    expect(currentTime).toBeCloseTo(0.9 * 5, 5);

    // the picture only scales, 3 to 10 percent, never moves
    const transform = (node: HTMLElement) => node.style.transform;
    for (const at of [4.4, 5, 5.6]) {
      scrolled = at * STAGE_PX;
      scroll();
      const node = container.querySelectorAll<HTMLElement>(
        '[data-testid="fashion-picture"]',
      )[5];
      const match = /^scale\(([\d.]+)\)$/.exec(transform(node));
      expect(match, `scale at ${at}`).not.toBeNull();
      const scale = Number(match![1]);
      expect(scale).toBeGreaterThanOrEqual(1.03);
      expect(scale).toBeLessThanOrEqual(1.1);
    }

    // the counter rounds to the nearest slide and the grade follows it
    scrolled = 5.25 * STAGE_PX;
    scroll();
    const grade = () =>
      container.querySelector("video")!.getAttribute("data-grade");
    expect(screen.getByTestId("fashion-progress")).toHaveTextContent("06 / 26");
    expect(grade()).toBe(walkerGrade(ORDER[5].name));
    scrolled = 5.75 * STAGE_PX;
    scroll();
    expect(screen.getByTestId("fashion-progress")).toHaveTextContent("07 / 26");
    expect(grade()).toBe(walkerGrade(ORDER[6].name));
    expect(container.querySelector("video")!.style.filter).toBe(plain(grade()));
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

describe("FashionCalendar layout spec", () => {
  beforeEach(() => setReducedMotion(false));

  it("stands the walker on the runway centre line, feet at 88% and 68% tall from lg, 90% and 60% on phones and tablets", () => {
    render(<FashionCalendar today={TODAY} />);
    const box = screen.getByTestId("fashion-walker");
    const classes = classesOf(box);
    expect(classes).toEqual(
      expect.arrayContaining([
        "absolute",
        "left-1/2",
        "-translate-x-1/2",
        "aspect-[9/16]",
      ]),
    );
    const phoneTop = percent(box, "", "top");
    const phoneHeight = percent(box, "", "h");
    expect(phoneTop + FEET * phoneHeight).toBeCloseTo(90, 0);
    expect(SUBJECT * phoneHeight).toBeCloseTo(60, 0);
    const deskTop = percent(box, "lg:", "top");
    const deskHeight = percent(box, "lg:", "h");
    expect(deskTop + FEET * deskHeight).toBeCloseTo(88, 0);
    expect(SUBJECT * deskHeight).toBeCloseTo(68, 0);
    expect(box.closest('[data-testid="fashion-stage"]')).not.toBeNull();
  });

  it("puts a soft elliptical ground shadow on the feet line, about 38% opaque", () => {
    render(<FashionCalendar today={TODAY} />);
    const box = screen.getByTestId("fashion-walker");
    const shadow = screen.getByTestId("fashion-shadow");
    expect(shadow.parentElement).toBe(box);
    const classes = classesOf(shadow);
    expect(classes).toContain("blur-[6px]");
    expect(classes).toContain("-translate-y-1/2");
    expect(classes).toContain(
      "bg-[radial-gradient(closest-side,rgb(0_0_0/0.38),transparent)]",
    );
    expect(percent(shadow, "", "top")).toBeCloseTo(FEET * 100, 1);
    expect(percent(shadow, "", "w")).toBeGreaterThan(30);
    expect(percent(shadow, "", "h")).toBeLessThan(8);
  });

  it("grades the walker per event with one filter list", () => {
    const { container } = render(<FashionCalendar today={TODAY} />);
    const video = container.querySelector("video")!;
    expect(video.getAttribute("data-grade")).toBe(
      WALKER_GRADES[eventSlug(ORDER[0].name)],
    );
    expect(video.style.filter).toBe(plain(video.getAttribute("data-grade")));
    expect(classesOf(video)).toContain("transition-[filter]");
  });

  it("sets the caption bottom left from lg and at the bottom on phones", () => {
    render(<FashionCalendar today={TODAY} />);
    const captions = screen.getAllByTestId("fashion-caption");
    expect(captions).toHaveLength(26);
    const classes = classesOf(captions[0]);
    expect(classes).toEqual(
      expect.arrayContaining([
        "bottom-5",
        "inset-x-5",
        "lg:bottom-10",
        "lg:left-12",
      ]),
    );
    expect(classes).not.toContain("top-5");
    const name = within(captions[0]).getByRole("heading", { level: 3 });
    expect(name.nextElementSibling?.tagName).toBe("P");
    expect(name.nextElementSibling?.children).toHaveLength(2);
  });

  it("sets the counter bottom right from lg and top left on phones, pill opposite, bar beside the counter", () => {
    render(<FashionCalendar today={TODAY} />);
    const meta = screen.getByTestId("fashion-meta");
    expect(classesOf(meta)).toEqual(
      expect.arrayContaining([
        "top-5",
        "inset-x-5",
        "justify-between",
        "lg:bottom-10",
        "lg:right-12",
        "lg:top-auto",
        "lg:justify-end",
      ]),
    );
    const counter = screen.getByTestId("fashion-progress");
    const pill = within(meta).getByText("Illustration");
    expect(
      counter.compareDocumentPosition(pill) & Node.DOCUMENT_POSITION_FOLLOWING,
    ).toBeTruthy();
    const bar = screen.getByTestId("fashion-bar");
    expect(bar.parentElement).toBe(counter.parentElement);
    expect(classesOf(bar)).toContain("h-px");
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

  it("puts the counter top left and the pill top right on each card, with no walker", () => {
    const { container } = render(<FashionCalendar today={TODAY} />);
    const metas = screen.getAllByTestId("fashion-meta");
    expect(metas).toHaveLength(26);
    for (const meta of metas) {
      expect(classesOf(meta)).toEqual(
        expect.arrayContaining(["top-5", "inset-x-5", "justify-between"]),
      );
      const [left, right] = [...meta.children];
      expect(left.textContent).toMatch(/^\d{2} \/ 26$/);
      expect(right.textContent).toBe("Illustration");
    }
    expect(screen.queryByTestId("fashion-walker")).not.toBeInTheDocument();
    expect(screen.queryByTestId("fashion-shadow")).not.toBeInTheDocument();
    expect(screen.queryByTestId("fashion-bar")).not.toBeInTheDocument();
    expect(
      [...container.querySelectorAll("img")].filter((img) =>
        (img.getAttribute("src") ?? "").includes("walker"),
      ),
    ).toHaveLength(0);
  });

  it("shows a still picture and the dates per event, no walker", () => {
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
        slide.queryAllByRole("presentation", { hidden: true }),
      ).toHaveLength(0);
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
