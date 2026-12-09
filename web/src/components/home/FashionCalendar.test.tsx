// FashionCalendar — the C46 picture slideshow: the server renders both the
// pinned stage and the Reduce Motion gallery and a media query picks one; the
// stage's scroll-driven motion is transform and opacity only (no layout, so no
// shift); the walker is lit, shadowed and mirrored per event; captions and
// counters sit on scrims that keep white text at 4.5 to 1; the clip is only
// attached once the client confirms motion.
import { existsSync, readdirSync } from "node:fs";
import { join } from "node:path";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { act, render, screen, waitFor, within } from "@testing-library/react";
import { hydrateRoot } from "react-dom/client";
import { renderToString } from "react-dom/server";
import {
  CROSSFADE_SPAN,
  CROSSFADE_START,
  FASHION_EVENTS,
  WALKER_GRADES,
  WALKER_LOOKS,
  dateLine,
  eventLocation,
  eventSlug,
  shadowOpacity,
  shadowShift,
  slideshowEvents,
  walkerAnchor,
  walkerGrade,
  walkerLook,
} from "@/data/fashion-events";
import { FashionCalendar } from "./FashionCalendar";
import { captionScrimStrength } from "@/data/caption-scrim";
import {
  CAPTION_GAP_PX,
  CAPTION_PARALLAX_PX,
  CAPTION_SHOWN,
  CAPTION_MAX_PX,
  CAPTION_MAX_VW,
  CAPTION_ROOM_VAR,
  captionRoom,
  soleReach,
} from "@/data/caption-clearance";
import { WALKER_SOLE_Y } from "@/data/walker-feet";
import {
  CONTACT_FLOOR,
  REFLECTION_MAX,
  SHADOW_BOX,
  SHADOW_CONTACT_BOX,
  SHADOW_OCCLUSION_BOX,
  feetAt,
  plantedAt,
  reflectionMask,
  soleAt,
  soleXAt,
} from "./walker-paint";

const TODAY = "2026-12-04";
const POSTER_URL = /^url\("?\/landing\/fashion-weeks\/walker-poster\.webp"?\)$/;
const ORDER = slideshowEvents(TODAY);
const STAGE_PX = 1000;
const NAV_PX = 84;
const PUBLIC_DIR = join(process.cwd(), "public", "landing", "fashion-weeks");
// Walker clip geometry (walker.json): 1080x1920 canvas, feet at y 1830, subject 1699 px tall.
const SUBJECT = 1699 / 1920;
const BASE_FEET = 88;
const STAGE_SIZES = "max(100vw, calc((100svh - 5.25rem) * 16 / 9))";
const GALLERY_SIZES =
  "(min-width: 1024px) 960px, (min-width: 640px) 480px, 300px";
const WALKER_MOVE =
  "translate3d(calc(var(--walker-x) * 1cqw - 50% + var(--snap-x, 0px)), calc(var(--feet-dy) * 1cqh + var(--snap-y, 0px)), 0)";

const track = () => screen.getByTestId("fashion-track");
const stage = () => screen.getByTestId("fashion-stage");
const frame = () => screen.getByTestId("fashion-gallery-frame");
const pictures = (root: HTMLElement = track()) => [
  ...root.querySelectorAll<HTMLElement>('[data-testid="fashion-picture"]'),
];
const captions = (root: HTMLElement = track()) => [
  ...root.querySelectorAll<HTMLElement>('[data-testid="fashion-caption"]'),
];

// Screen value the component writes for a picture point at `value` percent on a stage `cover` times narrower than its picture.
function screenPoint(value: number, cover: number, min: number, max: number) {
  return Math.min(max, Math.max(min, 50 + (value - 50) * cover));
}
function axis(x: number, cover = 1): string {
  return screenPoint(x, cover, 8, 92).toFixed(2);
}
function feetDy(feetY: number, cover = 1): string {
  return (screenPoint(feetY, cover, 4, 96) - BASE_FEET).toFixed(2);
}
function walkerX(): string {
  return stage().style.getPropertyValue("--walker-x");
}
function walkerDy(): string {
  return stage().style.getPropertyValue("--feet-dy");
}
function poster(): HTMLElement {
  return screen.getByTestId("fashion-walker-poster");
}
function shadowAlpha(): number {
  return Number(screen.getByTestId("fashion-shadow").style.opacity);
}

// jsdom writes "1.00" as "1" in style.filter.
function plain(filter: string | null): string {
  return (filter ?? "").replace(/\d+\.\d+/g, (n) => String(Number(n)));
}

function classesOf(node: Element): string[] {
  return (node.getAttribute("class") ?? "").split(/\s+/);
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

interface Layout {
  stageW?: number;
  stageH?: number;
  captionTop?: number;
  captionLeft?: number;
  captionH?: number;
  walkerW?: number;
  walkerH?: number;
}

// Lays the stage out for jsdom and returns a scroller that runs one frame at `at` slides.
function layout({
  stageW = 0,
  stageH = STAGE_PX,
  captionTop = 0,
  captionLeft = 0,
  captionH = 0,
  walkerW = 0,
  walkerH = 0,
}: Layout = {}) {
  const queue: FrameRequestCallback[] = [];
  const raf = vi.fn((cb: FrameRequestCallback) => {
    queue.push(cb);
    return queue.length;
  });
  vi.stubGlobal("requestAnimationFrame", raf);
  vi.stubGlobal("cancelAnimationFrame", () => {});
  const sized = (values: Record<string, number>) =>
    function (this: HTMLElement) {
      return values[this.dataset.testid ?? ""] ?? 0;
    };
  vi.spyOn(HTMLElement.prototype, "offsetHeight", "get").mockImplementation(
    sized({
      "fashion-track": 26 * stageH,
      "fashion-stage": stageH,
      "fashion-caption": captionH,
      "fashion-walker": walkerH,
    }),
  );
  vi.spyOn(HTMLElement.prototype, "offsetWidth", "get").mockImplementation(
    sized({ "fashion-stage": stageW, "fashion-walker": walkerW }),
  );
  vi.spyOn(HTMLElement.prototype, "offsetTop", "get").mockImplementation(
    sized({ "fashion-caption": captionTop }),
  );
  vi.spyOn(HTMLElement.prototype, "offsetLeft", "get").mockImplementation(
    sized({ "fashion-caption": captionLeft }),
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
  return {
    raf,
    scrollTo(at: number) {
      scrolled = at * stageH;
      act(() => {
        window.dispatchEvent(new Event("scroll"));
        queue.splice(0).forEach((cb) => cb(0));
      });
    },
  };
}

// `corners` is the alpha of the clip's corners: 0 for a clip decoded with alpha, 255 for one decoded without.
function fakeContext(figure: boolean, corners = 0) {
  const ctx = {
    canvas: {},
    globalAlpha: 1,
    globalCompositeOperation: "source-over",
    fillStyle: "",
    clearRect: vi.fn(),
    drawImage: vi.fn(),
    fillRect: vi.fn(),
    createLinearGradient: vi.fn(() => ({ addColorStop: vi.fn() })),
    // the figure probe reads 16 px squares, the corner probe 8 px squares
    getImageData: vi.fn((_x: number, _y: number, w: number) => ({
      data: new Uint8ClampedArray(
        w === 8 ? [9, 9, 9, corners] : figure ? [9, 9, 9, 255] : [0, 0, 0, 0],
      ),
    })),
  };
  ctx.canvas = ctx;
  return ctx;
}

// The numbers of a translate3d(...) value, whatever zeros jsdom writes.
function numbers(transform: string): number[] {
  return (
    transform.replace(/^translate3d/, "").match(/-?\d+(\.\d+)?/g) ?? []
  ).map(Number);
}

function stubLoad() {
  return vi
    .spyOn(HTMLMediaElement.prototype, "load")
    .mockImplementation(() => {});
}

let loadSpy = stubLoad();

beforeEach(() => {
  loadSpy = stubLoad();
  vi.spyOn(HTMLCanvasElement.prototype, "getContext").mockReturnValue(null);
});

afterEach(() => {
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
  setReducedMotion(false);
});

describe("FashionCalendar copy", () => {
  beforeEach(() => setReducedMotion(false));

  it("keeps the section anchor and shows its heading as the section's one title (C85 P7)", () => {
    const { container } = render(<FashionCalendar today={TODAY} />);
    const section = container.querySelector("#fashion-weeks");
    expect(section).not.toBeNull();
    const heading = screen.getByRole("heading", {
      level: 2,
      name: "Fashion Weeks and Runways",
    });
    expect(heading).not.toHaveClass("sr-only");
    expect(heading.closest("[data-header]")).toHaveAttribute(
      "data-header",
      "centred",
    );
    expect(section).toHaveAttribute("aria-labelledby", heading.id);
    expect(screen.getAllByRole("heading", { level: 2 })).toHaveLength(1);
  });

  it("renders every event's name, city and dates as real text in both the stage and the gallery", () => {
    render(<FashionCalendar today={TODAY} />);
    expect(ORDER).toHaveLength(26);
    for (const root of [track(), frame()]) {
      const slides = within(root).getAllByTestId("fashion-slide");
      expect(slides).toHaveLength(26);
      ORDER.forEach((event, index) => {
        const slide = within(slides[index]);
        expect(
          slide.getByRole("heading", { level: 3, name: event.name }),
        ).toBeInTheDocument();
        expect(slide.getByText(eventLocation(event))).toBeInTheDocument();
        expect(slide.getByText(dateLine(event, TODAY))).toBeInTheDocument();
      });
    }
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
      const slug = eventSlug(event.name);
      const found = screen.getAllByAltText(`Illustration for ${event.name}`);
      expect(found).toHaveLength(2);
      for (const picture of found) {
        expect(picture.getAttribute("src")).toBe(
          `/landing/fashion-weeks/${slug}-1280.webp`,
        );
        expect(picture.getAttribute("srcset")).toBe(
          `/landing/fashion-weeks/${slug}-1280.webp 1280w, /landing/fashion-weeks/${slug}.webp 2048w`,
        );
      }
    }
    expect(within(track()).getAllByText("Illustration")).toHaveLength(1);
    expect(within(frame()).getAllByText("Illustration")).toHaveLength(26);
  });

  it("loads every picture lazily so the hidden mode never fetches one", () => {
    const { container } = render(<FashionCalendar today={TODAY} />);
    const images = [...container.querySelectorAll("img")];
    expect(images).toHaveLength(52);
    for (const image of images) {
      expect(image, image.alt).toHaveAttribute("loading", "lazy");
    }
  });

  it("asks for the 2048 picture on iPad and phone, where the stage is as wide as it is tall times 16 to 9", () => {
    render(<FashionCalendar today={TODAY} />);
    const stageImages = [...track().querySelectorAll("img")];
    expect(stageImages).toHaveLength(26);
    for (const image of stageImages) {
      expect(image.getAttribute("sizes")).toBe(STAGE_SIZES);
    }
    for (const image of frame().querySelectorAll("img")) {
      expect(image.getAttribute("sizes")).toBe(GALLERY_SIZES);
    }
    // Pixels the browser asks for: the stage's rendered width times the pixel ratio.
    const requested = (vw: number, vh: number, ratio: number) =>
      Math.max(vw, ((vh - NAV_PX) * 16) / 9) * ratio;
    for (const [vw, vh] of [
      [744, 1133],
      [834, 1194],
      [390, 844],
      [1440, 900],
    ]) {
      expect(requested(vw, vh, 1), `${vw}x${vh}`).toBeGreaterThan(1280);
    }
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

  it("pins a stage inside a track of 30svh per event plus 60svh (C85 decision 2)", () => {
    render(<FashionCalendar today={TODAY} />);
    expect(stage()).toHaveClass("sticky");
    expect(track().style.height).toBe("calc(840svh)"); // 26 × 30 + 60
    expect(within(stage()).getByTestId("fashion-progress")).toHaveTextContent(
      "01 / 26",
    );
  });

  it("marks the walker's video control-free and never painted, in the server HTML and once motion is on (the rendered proof is e2e/native-control.spec.ts)", () => {
    const server = new DOMParser().parseFromString(
      renderToString(<FashionCalendar today={TODAY} />),
      "text/html",
    );
    const { container } = render(<FashionCalendar today={TODAY} />);
    for (const video of [
      server.querySelector("video")!,
      container.querySelector("video")!,
    ]) {
      expect(video).not.toBeNull();
      expect(video.hasAttribute("controls")).toBe(false);
      expect(video.getAttribute("controlslist")).toBe(
        "nodownload nofullscreen noremoteplayback",
      );
      expect(video.hasAttribute("disablepictureinpicture")).toBe(true);
      expect(video.hasAttribute("disableremoteplayback")).toBe(true);
      expect(video.hasAttribute("playsinline")).toBe(true);
      expect(video.hasAttribute("autoplay")).toBe(false);
      expect(video.getAttribute("preload")).toMatch(/^(none|auto)$/);
      expect(video.getAttribute("tabindex")).toBe("-1");
      expect(video.getAttribute("aria-hidden")).toBe("true");
      expect(video.className).toContain("pointer-events-none");
      expect(video.className).toContain("no-native-controls");
      expect(video.className.split(" ")).toContain("opacity-0");
      expect(video.className.split(" ")).not.toContain("invisible");
      expect(video.className.split(" ")).not.toContain("hidden");
    }
    expect(server.querySelector("video")!.hasAttribute("muted")).toBe(true);
    expect(container.querySelector("video")!.muted).toBe(true);
    expect(container.querySelector("video")!.getAttribute("poster")).toContain(
      "walker-poster.webp",
    );
    expect(server.body.innerHTML).toContain("walker-poster.webp");
  });

  it("offers the HEVC clip to Safari first, then WebM, behind her poster frame, once motion is allowed", () => {
    const { container } = render(<FashionCalendar today={TODAY} />);
    const video = container.querySelector("video")!;
    expect(video).toHaveAttribute(
      "poster",
      "/landing/fashion-weeks/walker-poster.webp",
    );
    expect(poster().style.backgroundImage).toMatch(POSTER_URL);
    expect(video.muted).toBe(true);
    expect(video).not.toHaveAttribute("autoplay");
    const sources = [...video.querySelectorAll("source")];
    expect(sources.map((s) => s.getAttribute("src"))).toEqual([
      "/landing/fashion-weeks/walker.mov",
      "/landing/fashion-weeks/walker.webm",
    ]);
    expect(sources[0].getAttribute("type")).toContain("hvc1");
    expect(video.preload).toBe("auto");
    expect(loadSpy).toHaveBeenCalledTimes(1);
  });

  it("scrubs pictures, text, progress and the walker with scroll", () => {
    const rig = layout();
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
    const opacities = () => pictures().map((node) => node.style.opacity);
    const texts = () => captions().map((node) => node.style.opacity);

    rig.scrollTo(5);
    expect(opacities()[5]).toBe("1");
    expect(opacities()[0]).toBe("0");
    expect(opacities()[6]).toBe("0");
    expect(texts()[5]).toBe("1");
    expect(within(stage()).getByTestId("fashion-progress")).toHaveTextContent(
      "06 / 26",
    );
    expect(currentTime).toBeCloseTo(0, 5);

    // mid cross-fade the text is gone and the walker keeps walking
    rig.scrollTo(5.5);
    expect(texts()[5]).toBe("0");
    expect(texts()[6]).toBe("0");
    expect(currentTime).toBeCloseTo(0.5 * 5, 5);
    expect(screen.getByTestId("fashion-walker").style.opacity).toBe("");
    rig.scrollTo(5.25);
    expect(currentTime).toBeCloseTo(0.25 * 5, 5);
    rig.scrollTo(5.9);
    expect(currentTime).toBeCloseTo(0.9 * 5, 5);

    // the counter rounds to the nearest slide and the grade follows it
    rig.scrollTo(5.25);
    const grade = () => container.querySelector("video")!.dataset.grade;
    expect(within(stage()).getByTestId("fashion-progress")).toHaveTextContent(
      "06 / 26",
    );
    expect(grade()).toBe(walkerGrade(ORDER[5].name));
    rig.scrollTo(5.75);
    expect(within(stage()).getByTestId("fashion-progress")).toHaveTextContent(
      "07 / 26",
    );
    expect(grade()).toBe(walkerGrade(ORDER[6].name));
    expect(container.querySelector("video")!.style.filter).toBe(
      plain(grade() ?? null),
    );

    // the progress bar fills with scroll
    const fill = screen.getByTestId("fashion-bar")
      .firstElementChild as HTMLElement;
    rig.scrollTo(12.5);
    expect(fill.style.transform).toBe("scaleX(0.5)");

    // only slides near the active one keep a picture in the page
    rig.scrollTo(5.25);
    const hidden = pictures().filter((node) =>
      node.classList.contains("hidden"),
    ).length;
    expect(hidden).toBe(26 - 5);
  });

  it("cross-fades the scrims with the venues, so they always sum to one and only the active pair has any", () => {
    const rig = layout();
    render(<FashionCalendar today={TODAY} />);
    const scrims = () =>
      screen
        .getAllByTestId("fashion-scrim")
        .map((node) => Number(node.style.opacity));
    for (const t of [
      0,
      3,
      5.2,
      5 + CROSSFADE_START + CROSSFADE_SPAN / 2,
      5.9,
      25,
    ]) {
      rig.scrollTo(t);
      const o = scrims();
      expect(
        o.reduce((a, b) => a + b, 0),
        `t ${t}`,
      ).toBeCloseTo(1, 5);
      expect(o.filter((v) => v > 0).length, `t ${t}`).toBeLessThanOrEqual(2);
    }
    rig.scrollTo(5 + CROSSFADE_START + CROSSFADE_SPAN / 2);
    expect(scrims()[5]).toBeCloseTo(0.5, 5);
    expect(scrims()[6]).toBeCloseTo(0.5, 5);
    rig.scrollTo(5.2);
    expect(scrims()[5]).toBe(1);
  });

  it("holds the outgoing venue until the incoming one has covered it, so two venues never share the frame", () => {
    const rig = layout();
    render(<FashionCalendar today={TODAY} />);
    const at = (t: number) => {
      rig.scrollTo(t);
      const o = pictures().map((node) => Number(node.style.opacity));
      return { out: o[5], inc: o[6] };
    };
    expect(at(5.2)).toEqual({ out: 1, inc: 0 });
    expect(at(5 + CROSSFADE_START)).toEqual({ out: 1, inc: 0 });
    const half = at(5 + CROSSFADE_START + CROSSFADE_SPAN / 2);
    expect(half.out).toBe(1);
    expect(half.inc).toBeCloseTo(0.5, 5);
    expect(at(5 + CROSSFADE_START + CROSSFADE_SPAN)).toEqual({
      out: 0,
      inc: 1,
    });
    expect(at(5.9)).toEqual({ out: 0, inc: 1 });
    // the incoming venue sits between a third and two thirds for under a twelfth of the scroll
    let near = 0;
    for (let i = 0; i <= 100; i++) {
      const { inc } = at(5 + i / 100);
      if (inc > 0.33 && inc < 0.67) near++;
    }
    expect(near).toBeLessThanOrEqual(8);
  });

  it("moves pictures and text by transform and opacity only", () => {
    const rig = layout();
    render(<FashionCalendar today={TODAY} />);
    const scales: number[] = [];
    for (let i = 0; i <= 50; i++) {
      rig.scrollTo(4 + i / 25);
      for (const node of pictures()) {
        expect(node.style.left, "left").toBe("");
        expect(node.style.top, "top").toBe("");
        expect(node.style.width, "width").toBe("");
        expect(node.style.height, "height").toBe("");
        if (Number(node.style.opacity) > 0) {
          const match = /^scale\(([\d.]+)\)$/.exec(node.style.transform);
          expect(match, node.style.transform).not.toBeNull();
          scales.push(Number(match![1]));
        }
      }
      for (const node of captions()) {
        expect(node.style.transform).toMatch(
          /^translate3d\(0(px)?, -?[\d.]+px, 0(px)?\)$/,
        );
        expect(node.style.top).toBe("");
      }
    }
    // pictures stay larger than the stage, so no edge is ever exposed
    expect(Math.min(...scales)).toBeGreaterThan(1);
    expect(Math.max(...scales)).toBeLessThan(1.13);
  });

  it("pushes the outgoing picture in and settles the incoming one while they cross-fade", () => {
    const rig = layout();
    render(<FashionCalendar today={TODAY} />);
    const scale = (index: number) =>
      Number(/scale\(([\d.]+)\)/.exec(pictures()[index].style.transform)![1]);
    // Drift 1.04 to 1.09 over 1.2 slides about the slide's centre; the push is 3% at full weight.
    const drift = (d: number) =>
      1.04 + 0.05 * Math.min(1, Math.max(0, (d + 0.6) / 1.2));
    const mid = CROSSFADE_START + CROSSFADE_SPAN / 2;
    rig.scrollTo(5 + mid);
    expect(scale(5)).toBeCloseTo(drift(mid) * 1.015, 3);
    expect(scale(6)).toBeCloseTo(drift(mid - 1) * 0.985, 3);
    rig.scrollTo(5 + CROSSFADE_START + 0.004);
    const outStart = scale(5);
    const incStart = scale(6);
    rig.scrollTo(5 + CROSSFADE_START + CROSSFADE_SPAN - 0.004);
    expect(scale(5)).toBeGreaterThan(outStart);
    expect(scale(6)).toBeGreaterThan(incStart);
    expect(incStart).toBeLessThan(outStart);
  });

  it("stands the walker on each picture's own runway axis and feet line and blends across the cross-fade", () => {
    const rig = layout();
    render(<FashionCalendar today={TODAY} />);
    const a5 = walkerAnchor(ORDER[5].name);
    const a6 = walkerAnchor(ORDER[6].name);
    rig.scrollTo(5);
    expect(walkerX()).toBe(axis(a5.x));
    expect(walkerDy()).toBe(feetDy(a5.feetY));
    expect(shadowAlpha()).toBeCloseTo(shadowOpacity(a5.floorLuma), 3);
    rig.scrollTo(5 + CROSSFADE_START - 0.02);
    expect(walkerX()).toBe(axis(a5.x));
    rig.scrollTo(5 + CROSSFADE_START + CROSSFADE_SPAN / 2);
    expect(walkerX()).toBe(axis((a5.x + a6.x) / 2));
    expect(walkerDy()).toBe(feetDy((a5.feetY + a6.feetY) / 2));
    expect(shadowAlpha()).toBeCloseTo(
      shadowOpacity((a5.floorLuma + a6.floorLuma) / 2),
      3,
    );
    rig.scrollTo(5.75);
    expect(walkerX()).toBe(axis(a6.x));
    expect(walkerDy()).toBe(feetDy(a6.feetY));
    expect(shadowAlpha()).toBeCloseTo(shadowOpacity(a6.floorLuma), 3);
  });

  it("puts her on every event's own feet line", () => {
    const rig = layout();
    render(<FashionCalendar today={TODAY} />);
    const seen = new Set<string>();
    ORDER.forEach((event, index) => {
      rig.scrollTo(index);
      expect(walkerDy(), event.name).toBe(
        feetDy(walkerAnchor(event.name).feetY),
      );
      seen.add(walkerDy());
    });
    expect(seen.size).toBeGreaterThan(4);
  });

  it("fits the walker to a picture wider than a phone stage", () => {
    const rig = layout({ stageW: 390, stageH: 780 });
    render(<FashionCalendar today={TODAY} />);
    rig.scrollTo(0);
    const cover = (780 * (16 / 9)) / 390;
    expect(walkerX()).toBe(axis(walkerAnchor(ORDER[0].name).x, cover));
    expect(cover).toBeGreaterThan(3);
    expect(pictures()[0].style.transformOrigin).toMatch(
      /^\d+(\.\d+)?% \d+(\.\d+)?%$/,
    );
    expect(parseFloat(pictures()[0].style.transformOrigin)).toBeCloseTo(
      screenPoint(walkerAnchor(ORDER[0].name).x, cover, 8, 92),
      3,
    );
  });

  it("keeps her lowest sole of the loop 24 px above the caption on a phone, even with a three-line caption", () => {
    for (const [captionTop, captionH] of [
      [640, 100],
      [560, 180],
    ]) {
      const rig = layout({
        stageW: 390,
        stageH: 780,
        captionTop,
        captionH,
        walkerW: 297,
        walkerH: 529,
      });
      const view = render(<FashionCalendar today={TODAY} />);
      rig.scrollTo(0);
      const feetPx = ((BASE_FEET + Number(walkerDy())) / 100) * 780;
      // the caption rides up by 0.34 of 40 px at the end of its shown window
      expect(
        captionTop -
          CAPTION_SHOWN * CAPTION_PARALLAX_PX -
          (feetPx + soleReach(529)),
        `top ${captionTop}`,
      ).toBeGreaterThanOrEqual(CAPTION_GAP_PX);
      view.unmount();
      vi.restoreAllMocks();
      loadSpy = stubLoad();
      vi.spyOn(HTMLCanvasElement.prototype, "getContext").mockReturnValue(null);
    }
  });

  it("gives the caption from lg the room left of her figure, a gap short of it, for every event and the caption's own left edge", () => {
    const rig = layout({
      stageW: 1440,
      stageH: 836,
      captionLeft: 48,
      walkerW: 361,
      walkerH: 642,
    });
    render(<FashionCalendar today={TODAY} />);
    rig.scrollTo(0);
    const captions = within(track()).getAllByTestId("fashion-caption");
    expect(captions).toHaveLength(26);
    const widths = new Set<string>();
    ORDER.forEach((event, index) => {
      // the anchor's screen x on a 1440 by 836 stage (16:9 is 1486 wide, so the picture is wider than the stage)
      const cover = 836 * (16 / 9);
      const x = Math.min(
        92,
        Math.max(8, 50 + (walkerAnchor(event.name).x - 50) * (cover / 1440)),
      );
      const expected = `${captionRoom((x / 100) * 1440, 361, 48)}px`;
      expect(
        captions[index].style.getPropertyValue(CAPTION_ROOM_VAR),
        event.name,
      ).toBe(expected);
      widths.add(expected);
    });
    expect(widths.size).toBeGreaterThan(10);
    expect(
      classesOf(captions[0]).filter((name) => name.startsWith("lg:max-w-")),
    ).toEqual([
      `lg:max-w-[min(${CAPTION_MAX_PX}px,${CAPTION_MAX_VW}vw,var(${CAPTION_ROOM_VAR},${CAPTION_MAX_PX}px))]`,
    ]);
  });

  it("shows a caption fully to CAPTION_SHOWN slides from its own and not past it, the window the clearance is kept over", () => {
    const rig = layout({
      stageW: 1440,
      stageH: 836,
      walkerW: 361,
      walkerH: 642,
    });
    render(<FashionCalendar today={TODAY} />);
    const first = () => within(track()).getAllByTestId("fashion-caption")[0];
    rig.scrollTo(CAPTION_SHOWN);
    expect(first().style.opacity).toBe("1");
    rig.scrollTo(CAPTION_SHOWN + 0.03);
    expect(Number(first().style.opacity)).toBeLessThan(1);
    expect(first().style.transform).toBe(
      `translate3d(0px, ${(-(CAPTION_SHOWN + 0.03) * CAPTION_PARALLAX_PX).toFixed(1)}px, 0px)`,
    );
  });

  it("lets the caption go back to its class width below lg", () => {
    const rig = layout({
      stageW: 1440,
      stageH: 836,
      walkerW: 361,
      walkerH: 642,
    });
    const view = render(<FashionCalendar today={TODAY} />);
    rig.scrollTo(0);
    const first = within(track()).getAllByTestId("fashion-caption")[0];
    expect(first.style.getPropertyValue(CAPTION_ROOM_VAR)).not.toBe("");
    view.unmount();
    vi.restoreAllMocks();
    loadSpy = stubLoad();
    vi.spyOn(HTMLCanvasElement.prototype, "getContext").mockReturnValue(null);
    const phone = layout({
      stageW: 390,
      stageH: 780,
      walkerW: 297,
      walkerH: 529,
    });
    render(<FashionCalendar today={TODAY} />);
    phone.scrollTo(0);
    expect(
      within(track())
        .getAllByTestId("fashion-caption")[0]
        .style.getPropertyValue(CAPTION_ROOM_VAR),
    ).toBe("");
  });

  it("leaves her on the feet line from lg, where the caption sits at the side", () => {
    const rig = layout({
      stageW: 1440,
      stageH: 810,
      captionTop: 600,
      captionH: 90,
    });
    render(<FashionCalendar today={TODAY} />);
    rig.scrollTo(0);
    expect(walkerDy()).toBe(feetDy(walkerAnchor(ORDER[0].name).feetY));
  });

  it("moves her shadow, contact ellipse and reflection with her soles through the walk cycle", () => {
    const rig = layout({ walkerW: 600, walkerH: 1000 });
    render(<FashionCalendar today={TODAY} />);
    const shadow = screen.getByTestId("fashion-shadow");
    const contact = screen.getByTestId("fashion-shadow-contact");
    const occlusion = screen.getByTestId("fashion-shadow-occlusion");
    const soft = screen.getByTestId("fashion-shadow-soft");
    const reflection = screen.getByTestId("fashion-reflection");
    const seen = new Set<string>();
    for (const frac of [0.1, 0.3, 0.55, 0.8]) {
      rig.scrollTo(2 + frac);
      const feet = feetAt(frac);
      const shadowAt = numbers(shadow.style.transform);
      expect(shadowAt[0]).toBeCloseTo(((feet.x - 50) * 600) / 100, 1);
      expect(shadowAt[1]).toBeCloseTo(
        ((soleAt(frac) - WALKER_SOLE_Y) * 1000) / 100,
        1,
      );
      const lowDx = ((soleXAt(frac) - feet.x) * 600) / 100;
      expect(numbers(occlusion.style.transform)[0]).toBeCloseTo(lowDx, 1);
      // the contact ellipse follows a third of the soft shadow's slide off the key light
      expect(numbers(contact.style.transform)[0]).toBeCloseTo(
        lowDx + numbers(soft.style.transform)[0] / 3,
        0,
      );
      expect(Number(contact.style.opacity)).toBeCloseTo(
        CONTACT_FLOOR + (1 - CONTACT_FLOOR) * plantedAt(frac),
        2,
      );
      // the mirror turns about the sole line, which is where the soles are
      expect(reflection.style.transform).toMatch(/ scaleY\(-1\)$/);
      expect(numbers(reflection.style.transform)[1]).toBeCloseTo(
        2 * shadowAt[1],
        0,
      );
      seen.add(shadow.style.transform);
    }
    expect(seen.size).toBeGreaterThan(2);
  });

  it("slides the soft shadow away from the venue's key light, by the light's strength, and blends it across a cross-fade", () => {
    const rig = layout({ walkerW: 600, walkerH: 1000 });
    render(<FashionCalendar today={TODAY} />);
    const soft = screen.getByTestId("fashion-shadow-soft");
    const width = (SHADOW_BOX.w * 600) / 100;
    const slide = () => numbers(soft.style.transform)[0];
    const shifts = ORDER.map((event) =>
      shadowShift(walkerLook(event.name).light),
    );
    for (const index of [0, 1, 2, 5, 9, 13, 20, 25]) {
      rig.scrollTo(index);
      expect(slide(), ORDER[index].name).toBeCloseTo(shifts[index] * width, 1);
      const { angle } = walkerLook(ORDER[index].name).light;
      // lit from the right (sin > 0): the shadow falls left, and the other way round
      if (Math.sin((angle * Math.PI) / 180) > 0.2)
        expect(slide()).toBeLessThan(0);
      if (Math.sin((angle * Math.PI) / 180) < -0.2)
        expect(slide()).toBeGreaterThan(0);
    }
    expect(Math.min(...shifts)).toBeLessThan(0);
    expect(Math.max(...shifts)).toBeGreaterThan(0);
    const from = shifts[3] * width;
    const to = shifts[4] * width;
    rig.scrollTo(3.5);
    expect(slide()).toBeGreaterThan(Math.min(from, to) - 0.1);
    expect(slide()).toBeLessThan(Math.max(from, to) + 0.1);
  });

  it("lays the shadow's top edge on or above the sole line in every frame, so no gap shows between a shoe and its shadow", () => {
    const H = 1000;
    const rig = layout({ walkerW: 600, walkerH: H });
    render(<FashionCalendar today={TODAY} />);
    const shadow = screen.getByTestId("fashion-shadow");
    const px = (percent: number) => (percent * H) / 100;
    for (let k = 0; k < 40; k++) {
      const frac = (k + 0.5) / 40;
      rig.scrollTo(3 + frac);
      // her soles in box px this frame, and the shadow's centre line with its follow offset
      const sole = px(soleAt(frac));
      const centre =
        px(parseFloat(shadow.style.top)) + numbers(shadow.style.transform)[1];
      expect(centre, `frame ${k}`).toBeCloseTo(sole, 1);
      const softTop = centre - px(parseFloat(shadow.style.height)) / 2;
      const contactTop =
        centre -
        (px(parseFloat(shadow.style.height)) * SHADOW_CONTACT_BOX.h) / 100 / 2;
      expect(softTop, `soft ${k}`).toBeLessThanOrEqual(sole);
      expect(contactTop, `contact ${k}`).toBeLessThanOrEqual(sole);
      // tight: the contact ellipse reaches no more than 1.5% of her height above the sole
      expect(sole - contactTop, `tight ${k}`).toBeLessThan(px(1.5));
      // and it shows below the shoe, so it reads as a shadow
      expect(
        centre + (px(SHADOW_BOX.h) * SHADOW_CONTACT_BOX.h) / 200,
      ).toBeGreaterThan(sole + 3);
    }
  });

  it("paints the lit canvas over the clip once a frame has the figure, and mirrors it only where the runway is glossy", () => {
    const contexts: ReturnType<typeof fakeContext>[] = [];
    vi.spyOn(HTMLCanvasElement.prototype, "getContext").mockImplementation(
      (() => {
        const ctx = fakeContext(true);
        contexts.push(ctx);
        return ctx;
      }) as never,
    );
    const rig = layout();
    const { container } = render(<FashionCalendar today={TODAY} />);
    const video = container.querySelector("video")!;
    Object.defineProperty(video, "readyState", { value: 4 });
    const canvas = screen.getByTestId("fashion-walker-canvas");
    const reflection = screen.getByTestId("fashion-reflection");
    expect(canvas.style.opacity).toBe("");
    const glossy = ORDER.findIndex(
      (e) => eventSlug(e.name) === "soweto-fashion-week",
    );
    const matte = ORDER.findIndex(
      (e) => eventSlug(e.name) === "nigeria-fashion-week",
    );
    rig.scrollTo(glossy);
    expect(canvas.style.opacity).toBe("1");
    expect(video.style.visibility).toBe("");
    expect(Number(reflection.style.opacity)).toBeCloseTo(
      WALKER_LOOKS["soweto-fashion-week"].gloss * REFLECTION_MAX,
      3,
    );
    expect(contexts.length).toBeGreaterThan(2);
    rig.scrollTo(matte);
    expect(Number(reflection.style.opacity)).toBe(0);
  });

  it("drops the HEVC clip for the WebM when its frame decodes without alpha, and shows the canvas only for a frame with alpha", () => {
    let corners = 255;
    vi.spyOn(HTMLCanvasElement.prototype, "getContext").mockImplementation(
      (() => fakeContext(true, corners)) as never,
    );
    const rig = layout();
    const { container } = render(<FashionCalendar today={TODAY} />);
    const video = container.querySelector("video")!;
    let current = "http://localhost/landing/fashion-weeks/walker.mov";
    Object.defineProperty(video, "currentSrc", {
      configurable: true,
      get: () => current,
    });
    Object.defineProperty(video, "readyState", { value: 4 });
    const canvas = screen.getByTestId("fashion-walker-canvas");
    expect(video.querySelectorAll("source")).toHaveLength(2);
    expect(loadSpy).toHaveBeenCalledTimes(1);
    rig.scrollTo(2);
    expect(canvas.style.opacity).toBe("");
    expect(poster().style.opacity).toBe("");
    expect(
      [...video.querySelectorAll("source")].map((s) => s.getAttribute("src")),
    ).toEqual(["/landing/fashion-weeks/walker.webm"]);
    expect(loadSpy).toHaveBeenCalledTimes(2);
    // the WebM arrives with its alpha plane
    current = "http://localhost/landing/fashion-weeks/walker.webm";
    corners = 0;
    rig.scrollTo(3);
    expect(canvas.style.opacity).toBe("1");
    expect(poster().style.opacity).toBe("0");
    expect(loadSpy).toHaveBeenCalledTimes(2);
  });

  it("keeps the HEVC clip when its frame carries alpha", () => {
    vi.spyOn(HTMLCanvasElement.prototype, "getContext").mockImplementation(
      (() => fakeContext(true, 0)) as never,
    );
    const rig = layout();
    const { container } = render(<FashionCalendar today={TODAY} />);
    const video = container.querySelector("video")!;
    Object.defineProperty(video, "currentSrc", {
      value: "http://localhost/landing/fashion-weeks/walker.mov",
    });
    Object.defineProperty(video, "readyState", { value: 4 });
    rig.scrollTo(2);
    expect(screen.getByTestId("fashion-walker-canvas").style.opacity).toBe("1");
    expect(video.querySelectorAll("source")).toHaveLength(2);
    expect(loadSpy).toHaveBeenCalledTimes(1);
  });

  it("keeps trying on its own until a frame draws her, with no scroll and no event", async () => {
    vi.spyOn(HTMLCanvasElement.prototype, "getContext").mockImplementation(
      (() => fakeContext(true)) as never,
    );
    layout();
    const { container } = render(<FashionCalendar today={TODAY} />);
    const video = container.querySelector("video")!;
    let ready = 0;
    Object.defineProperty(video, "readyState", { get: () => ready });
    const canvas = screen.getByTestId("fashion-walker-canvas");
    await act(async () => {
      await new Promise((done) => setTimeout(done, 350));
    });
    expect(canvas.style.opacity).toBe("");
    ready = 4;
    await waitFor(() => expect(canvas.style.opacity).toBe("1"));
    expect(poster().style.opacity).toBe("0");
  });

  it("repaints on each frame the browser presents, where it reports them, until a frame draws her", () => {
    vi.spyOn(HTMLCanvasElement.prototype, "getContext").mockImplementation(
      (() => fakeContext(true)) as never,
    );
    const callbacks: (() => void)[] = [];
    Object.defineProperty(
      HTMLVideoElement.prototype,
      "requestVideoFrameCallback",
      {
        configurable: true,
        value: (callback: () => void) => callbacks.push(callback),
      },
    );
    try {
      layout();
      const { container } = render(<FashionCalendar today={TODAY} />);
      const video = container.querySelector("video")!;
      let ready = 0;
      Object.defineProperty(video, "readyState", { get: () => ready });
      const canvas = screen.getByTestId("fashion-walker-canvas");
      expect(callbacks).toHaveLength(1);
      act(() => callbacks.splice(0).forEach((callback) => callback()));
      expect(canvas.style.opacity).toBe("");
      expect(callbacks).toHaveLength(1);
      ready = 4;
      act(() => callbacks.splice(0).forEach((callback) => callback()));
      expect(canvas.style.opacity).toBe("1");
      expect(callbacks).toHaveLength(0);
    } finally {
      delete (
        HTMLVideoElement.prototype as { requestVideoFrameCallback?: unknown }
      ).requestVideoFrameCallback;
    }
  });

  it("keeps her poster frame and the transparent video when the canvas draw leaves no figure", () => {
    vi.spyOn(HTMLCanvasElement.prototype, "getContext").mockImplementation(
      (() => fakeContext(false)) as never,
    );
    const rig = layout();
    const { container } = render(<FashionCalendar today={TODAY} />);
    Object.defineProperty(container.querySelector("video")!, "readyState", {
      value: 4,
    });
    rig.scrollTo(2);
    expect(screen.getByTestId("fashion-walker-canvas").style.opacity).toBe("");
    expect(container.querySelector("video")!.style.visibility).toBe("");
    expect(poster().style.opacity).toBe("");
    expect(Number(screen.getByTestId("fashion-reflection").style.opacity)).toBe(
      0,
    );
  });

  it("keeps the poster up and the clip hidden where no canvas can be had", () => {
    vi.spyOn(HTMLCanvasElement.prototype, "getContext").mockImplementation(
      (() => null) as never,
    );
    const rig = layout();
    const { container } = render(<FashionCalendar today={TODAY} />);
    const video = container.querySelector("video")!;
    Object.defineProperty(video, "readyState", { value: 4 });
    expect(video.style.visibility).toBe("");
    rig.scrollTo(2);
    rig.scrollTo(3);
    expect(video.style.visibility).toBe("");
    expect(video.className.split(" ")).toContain("opacity-0");
    expect(poster().style.opacity).toBe("");
    expect(screen.getByTestId("fashion-walker-canvas").style.opacity).toBe("");
  });

  it("stands her poster frame down only once the canvas draws her, not at the clip's first frame", () => {
    vi.spyOn(HTMLCanvasElement.prototype, "getContext").mockImplementation(
      (() => fakeContext(true)) as never,
    );
    const rig = layout();
    const { container } = render(<FashionCalendar today={TODAY} />);
    const video = container.querySelector("video")!;
    expect(poster().style.opacity).toBe("");
    // the clip's first frame arrives before any canvas draw: the video is never painted, so the poster stays
    act(() => {
      video.dispatchEvent(new Event("loadeddata"));
    });
    expect(poster().style.opacity).toBe("");
    Object.defineProperty(video, "readyState", { value: 4 });
    rig.scrollTo(2);
    expect(poster().style.opacity).toBe("0");
  });

  it("keeps her poster frame on the grade of the active event, as the clip has", () => {
    const rig = layout();
    const { container } = render(<FashionCalendar today={TODAY} />);
    rig.scrollTo(5.75);
    expect(poster().style.filter).toBe(
      container.querySelector("video")!.style.filter,
    );
    expect(poster().style.filter).not.toBe("");
  });

  it("shows one caption at a time, with at most a tenth of every scroll step empty", () => {
    const rig = layout();
    render(<FashionCalendar today={TODAY} />);
    const opacity = () => captions().map((node) => Number(node.style.opacity));
    for (const slide of [0, 7, 24]) {
      let empty = 0;
      const steps = 200;
      for (let k = 0; k < steps; k++) {
        rig.scrollTo(slide + k / steps);
        const shown = opacity().filter((value) => value > 0);
        expect(shown.length, `${slide} + ${k}/${steps}`).toBeLessThanOrEqual(1);
        if (shown.length === 0) empty += 1;
      }
      expect(empty / steps, `slide ${slide}`).toBeLessThanOrEqual(0.1);
    }
    // a caption is whole at its slide and while the picture cross-fade has not started
    rig.scrollTo(7);
    expect(opacity()[7]).toBe(1);
    rig.scrollTo(7.3);
    expect(opacity()[7]).toBe(1);
    rig.scrollTo(7.5);
    expect(opacity().every((value) => value === 0)).toBe(true);
    rig.scrollTo(7.7);
    expect(opacity()[8]).toBe(1);
  });

  it("falls back to her poster frame where canvas is unavailable", () => {
    vi.spyOn(HTMLCanvasElement.prototype, "getContext").mockReturnValue(null);
    const rig = layout();
    const { container } = render(<FashionCalendar today={TODAY} />);
    Object.defineProperty(container.querySelector("video")!, "readyState", {
      value: 4,
    });
    rig.scrollTo(2);
    rig.scrollTo(3);
    expect(screen.getByTestId("fashion-walker-canvas").style.opacity).toBe("");
  });
});

describe("FashionCalendar layout spec", () => {
  beforeEach(() => setReducedMotion(false));

  it("sets the walker box on the feet line by transform, 88% down and 60% tall on phones and tablets, 68% tall from lg", () => {
    render(<FashionCalendar today={TODAY} />);
    const box = screen.getByTestId("fashion-walker");
    const classes = classesOf(box);
    expect(classes).toEqual(
      expect.arrayContaining(["absolute", "left-0", "aspect-[9/16]"]),
    );
    expect(classes.join(" ")).not.toMatch(/left-\[var/);
    expect(classes).not.toContain("-translate-x-1/2");
    expect(box.style.transform).toBe(WALKER_MOVE);
    expect(box.style.left).toBe("");
    expect(walkerX()).toBe(walkerAnchor(ORDER[0].name).x.toFixed(2));
    expect(walkerDy()).toBe(
      (walkerAnchor(ORDER[0].name).feetY - BASE_FEET).toFixed(2),
    );
    // top = 88% - height x sole / 100, the soles land on the 88% line
    expect(classes).toContain(
      "top-[calc(88%_-_var(--walker-h)_*_var(--sole)_/_100)]",
    );
    expect(classes).toContain("h-(--walker-h)");
    expect(box.style.getPropertyValue("--sole")).toBe(String(WALKER_SOLE_Y));
    expect(WALKER_SOLE_Y).toBeGreaterThan(94);
    expect(WALKER_SOLE_Y).toBeLessThan(97);
    const heights = classes.flatMap((c) => {
      const found = /^(lg:)?\[--walker-h:([\d.]+)%\]$/.exec(c);
      return found
        ? [{ lg: found[1] !== undefined, h: parseFloat(found[2]) }]
        : [];
    });
    expect(heights).toHaveLength(2);
    const phoneHeight = heights.find((x) => !x.lg)!.h;
    const deskHeight = heights.find((x) => x.lg)!.h;
    expect(SUBJECT * phoneHeight).toBeCloseTo(60, 0);
    expect(SUBJECT * deskHeight).toBeCloseTo(68, 0);
    expect(box.closest('[data-testid="fashion-stage"]')).not.toBeNull();
  });

  it("makes the stage a size container so the walker moves in stage units", () => {
    render(<FashionCalendar today={TODAY} />);
    expect(classesOf(stage())).toContain("[container-type:size]");
    expect(stage().style.getPropertyValue("--walker-x")).toMatch(/^\d+\.\d\d$/);
    expect(stage().style.getPropertyValue("--feet-dy")).toMatch(
      /^-?\d+\.\d\d$/,
    );
  });

  it("scales every picture about its own walker's feet so the floor under her never slides", () => {
    render(<FashionCalendar today={TODAY} />);
    expect(pictures()).toHaveLength(26);
    ORDER.forEach((event, index) => {
      const a = walkerAnchor(event.name);
      expect(pictures()[index].style.transformOrigin, event.name).toBe(
        `${a.x}% ${a.feetY}%`,
      );
    });
  });

  it("puts a soft shadow, a contact ellipse and an occlusion ellipse on the sole line, in a dark warm tint scaled from the floor", () => {
    render(<FashionCalendar today={TODAY} />);
    const box = screen.getByTestId("fashion-walker");
    const shadow = screen.getByTestId("fashion-shadow");
    const soft = screen.getByTestId("fashion-shadow-soft");
    const contact = screen.getByTestId("fashion-shadow-contact");
    const occlusion = screen.getByTestId("fashion-shadow-occlusion");
    expect(shadow.parentElement).toBe(box);
    expect(classesOf(shadow)).toContain("-translate-y-1/2");
    expect(shadow.style.top).toBe(`${WALKER_SOLE_Y}%`);
    expect(shadow.style.width).toBe(`${SHADOW_BOX.w}%`);
    expect(shadow.style.height).toBe(`${SHADOW_BOX.h}%`);
    expect(SHADOW_BOX.w).toBeGreaterThan(30);
    expect(SHADOW_BOX.h).toBeLessThan(8);
    expect(contact.style.width).toBe(`${SHADOW_CONTACT_BOX.w}%`);
    expect(contact.style.height).toBe(`${SHADOW_CONTACT_BOX.h}%`);
    expect(occlusion.style.width).toBe(`${SHADOW_OCCLUSION_BOX.w}%`);
    expect(occlusion.style.height).toBe(`${SHADOW_OCCLUSION_BOX.h}%`);
    for (const layer of [soft, contact, occlusion]) {
      expect(layer.parentElement).toBe(shadow);
      expect(classesOf(layer).join(" ")).toMatch(/rgb\(\d+_\d+_\d+\/[\d.]+\)/);
    }
    expect(classesOf(soft)).toContain("blur-[8px]");
    expect(classesOf(contact)).toContain("blur-[2px]");
    expect(classesOf(occlusion)).toEqual(
      expect.arrayContaining(["mix-blend-multiply", "blur-[1px]"]),
    );
    expect(shadowAlpha()).toBeCloseTo(
      shadowOpacity(walkerAnchor(ORDER[0].name).floorLuma),
      3,
    );
    expect(shadowAlpha()).toBeGreaterThanOrEqual(0.34);
  });

  it("mirrors the walker about the sole line behind a fade, transform-driven and hidden until a glossy event", () => {
    render(<FashionCalendar today={TODAY} />);
    const reflection = screen.getByTestId("fashion-reflection");
    expect(reflection.tagName).toBe("CANVAS");
    expect(reflection.parentElement).toBe(screen.getByTestId("fashion-walker"));
    expect(classesOf(reflection)).toContain("opacity-0");
    expect(reflection.style.transformOrigin).toBe(`50% ${WALKER_SOLE_Y}%`);
    expect(reflection.style.transform).toBe("scaleY(-1)");
    expect(reflection).toHaveAttribute("aria-hidden", "true");
    expect(reflection).toHaveAttribute("width", "1080");
    expect(reflection).toHaveAttribute("height", "1920");
    expect(reflection.style.opacity).toBe("");
    // jsdom drops mask-image from a style object, so read it off the server HTML
    expect(renderToString(<FashionCalendar today={TODAY} />)).toContain(
      `mask-image:${reflectionMask()}`,
    );
    expect(reflectionMask()).toMatch(
      /^linear-gradient\(to bottom, transparent 62%/,
    );
  });

  it("grades the walker per event with one filter list", () => {
    const { container } = render(<FashionCalendar today={TODAY} />);
    const video = container.querySelector("video")!;
    expect(video.dataset.grade).toBe(WALKER_GRADES[eventSlug(ORDER[0].name)]);
    expect(video.style.filter).toBe(plain(video.dataset.grade ?? null));
    expect(classesOf(video)).not.toContain("transition-[filter]");
    expect(screen.getByTestId("fashion-walker-canvas").style.filter).toBe(
      video.style.filter,
    );
  });

  it("sets the caption bottom left from lg and at the bottom on phones, only the first one visible before scripts run", () => {
    render(<FashionCalendar today={TODAY} />);
    const all = captions();
    expect(all).toHaveLength(26);
    const classes = classesOf(all[0]);
    expect(classes).toEqual(
      expect.arrayContaining([
        "bottom-5",
        "inset-x-5",
        "lg:bottom-10",
        "lg:left-12",
      ]),
    );
    expect(classes).not.toContain("top-5");
    expect(classes).not.toContain("opacity-0");
    for (const caption of all.slice(1)) {
      expect(classesOf(caption)).toContain("opacity-0");
    }
    const name = within(all[0]).getByRole("heading", { level: 3 });
    expect(name.nextElementSibling?.tagName).toBe("P");
    expect(name.nextElementSibling?.children).toHaveLength(2);
  });

  it("sets the event names on the stage and on the cards in Space Grotesk bold, and nothing else", () => {
    render(<FashionCalendar today={TODAY} />);
    const names = screen.getAllByRole("heading", { level: 3 });
    expect(names).toHaveLength(52);
    for (const name of names) {
      expect(classesOf(name)).toEqual(
        expect.arrayContaining(["font-space-grotesk", "font-bold"]),
      );
    }
    expect(classesOf(screen.getByRole("heading", { level: 2 }))).not.toContain(
      "font-space-grotesk",
    );
    for (const line of screen.getAllByTestId("fashion-dateline")) {
      expect(classesOf(line)).not.toContain("font-space-grotesk");
    }
  });

  it("lays one gradient scrim on each slide's picture, under the walker and behind the caption, with its own strength, and filled pills behind the counter and the label", () => {
    render(<FashionCalendar today={TODAY} />);
    expect(captions()).toHaveLength(26);
    const scrims = screen.getAllByTestId("fashion-scrim");
    expect(scrims).toHaveLength(26);
    ORDER.forEach((event, index) => {
      const scrim = scrims[index];
      const slide = captions()[index].parentElement!;
      expect(scrim.parentElement).toBe(slide);
      expect(scrim).toHaveAttribute("aria-hidden", "true");
      expect(classesOf(scrim)).toEqual(
        expect.arrayContaining([
          "caption-scrim",
          "z-10",
          "-bottom-10",
          "inset-x-0",
          "pointer-events-none",
        ]),
      );
      expect(classesOf(scrim).join(" ")).not.toMatch(/\bbg-scrim\//);
      expect(scrim.style.getPropertyValue("--scrim-a")).toBe(
        String(captionScrimStrength(eventSlug(event.name))),
      );
      expect(classesOf(scrim).includes("opacity-0")).toBe(index !== 0);
      expect(classesOf(captions()[index]).join(" ")).not.toContain("before:");
    });
    expect(
      classesOf(within(captions()[0]).getByTestId("fashion-dateline")),
    ).toContain("text-white/[.88]");
    const meter = within(stage()).getByTestId("fashion-meter");
    const label = within(stage()).getByTestId("fashion-label");
    for (const pill of [meter, label]) {
      expect(classesOf(pill)).toEqual(
        expect.arrayContaining(["bg-scrim/65", "rounded-pill"]),
      );
    }
    expect(meter).toContainElement(
      within(stage()).getByTestId("fashion-progress"),
    );
    expect(label).toHaveTextContent("Illustration");
  });

  it("keeps a wrapped date line from starting with the separator dot", () => {
    render(<FashionCalendar today={TODAY} />);
    for (const line of screen.getAllByTestId("fashion-dateline")) {
      expect(classesOf(line)).toEqual(
        expect.arrayContaining([
          "flex",
          "flex-wrap",
          "gap-x-5",
          "overflow-x-clip",
        ]),
      );
      if (track().contains(line)) {
        expect(classesOf(line)).toContain("max-[744px]:pr-11");
      }
      const [location, date] = [...line.children];
      expect(location.textContent).not.toContain("·");
      expect(date.textContent).not.toContain("·");
      expect(classesOf(date)).toEqual(
        expect.arrayContaining([
          "relative",
          "before:absolute",
          "before:-left-3",
          "before:content-['·']",
        ]),
      );
    }
  });

  it("sets the counter bottom right from lg and top left on phones, pill opposite, bar beside the counter", () => {
    render(<FashionCalendar today={TODAY} />);
    const meta = within(stage()).getByTestId("fashion-meta");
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
    const counter = within(meta).getByTestId("fashion-progress");
    const pill = within(meta).getByText("Illustration");
    expect(
      counter.compareDocumentPosition(pill) & Node.DOCUMENT_POSITION_FOLLOWING,
    ).toBeTruthy();
    const bar = within(meta).getByTestId("fashion-bar");
    expect(bar.parentElement).toBe(counter.parentElement);
    expect(classesOf(bar)).toContain("h-px");
  });
});

describe("FashionCalendar Reduce Motion", () => {
  beforeEach(() => setReducedMotion(true));

  it("renders the stage and the gallery together and lets the media query pick one", () => {
    render(<FashionCalendar today={TODAY} />);
    expect(classesOf(track())).toContain("motion-reduce:hidden");
    expect(classesOf(frame())).toEqual(
      expect.arrayContaining(["hidden", "motion-reduce:flex"]),
    );
    expect(track()).not.toHaveClass("hidden");
  });

  it("never attaches or loads the clip, nor scrubs anything", () => {
    const rig = layout();
    const { container } = render(<FashionCalendar today={TODAY} />);
    const video = container.querySelector("video")!;
    expect(video.querySelectorAll("source")).toHaveLength(0);
    expect(video.getAttribute("poster")).toBeNull();
    expect(video.preload).toBe("none");
    expect(loadSpy).not.toHaveBeenCalled();
    const before = walkerX();
    act(() => {
      window.dispatchEvent(new Event("scroll"));
      window.dispatchEvent(new Event("resize"));
    });
    expect(rig.raf).not.toHaveBeenCalled();
    expect(walkerX()).toBe(before);
    expect(screen.getByTestId("fashion-walker-canvas").style.opacity).toBe("");
  });

  it("renders a swipeable gallery with no pinning, scrubbing or walker", () => {
    render(<FashionCalendar today={TODAY} />);
    const gallery = screen.getByRole("region", {
      name: "Fashion weeks gallery",
      hidden: true,
    });
    expect(gallery).toHaveAttribute("tabindex", "0");
    expect(gallery).toHaveClass("overflow-x-auto", "snap-x");
    expect(frame().querySelector("video")).toBeNull();
    expect(within(frame()).queryByTestId("fashion-walker")).toBeNull();
    expect(within(frame()).queryByTestId("fashion-shadow")).toBeNull();
    expect(within(frame()).queryByTestId("fashion-bar")).toBeNull();
    expect(classesOf(frame())).toContain("bg-ground");
  });

  it("sizes cards 960 by 540 from lg and 300 by 460 on phones, set apart by 24 and 12", () => {
    render(<FashionCalendar today={TODAY} />);
    const cards = within(frame()).getAllByTestId("fashion-slide");
    expect(cards).toHaveLength(26);
    for (const card of cards) {
      expect(classesOf(card)).toEqual(
        expect.arrayContaining([
          "w-[300px]",
          "h-[460px]",
          "lg:w-[960px]",
          "lg:h-[540px]",
          "rounded-3xl",
          "snap-start",
          "shrink-0",
          // its z-10 and z-30 layers stay inside the card, under the sticky nav
          "isolate",
        ]),
      );
    }
    const list = cards[0].parentElement!;
    expect(classesOf(list)).toEqual(
      expect.arrayContaining(["gap-3", "lg:gap-6"]),
    );
    expect(classesOf(screen.getByTestId("fashion-gallery"))).toEqual(
      expect.arrayContaining(["px-4", "lg:px-[120px]"]),
    );
  });

  it("puts the counter and hairline bar top left, the Illustration pill top right and the caption bottom on each card, the same at every width", () => {
    render(<FashionCalendar today={TODAY} />);
    const metas = within(frame()).getAllByTestId("fashion-meta");
    expect(metas).toHaveLength(26);
    metas.forEach((meta, index) => {
      expect(classesOf(meta)).toEqual(
        expect.arrayContaining([
          "inset-x-5",
          "top-[18px]",
          "lg:inset-x-10",
          "lg:top-[33px]",
          "justify-between",
        ]),
      );
      const [left, right] = [...meta.children];
      expect(left.textContent).toBe(
        `${String(index + 1).padStart(2, "0")} / 26`,
      );
      expect(right.textContent).toBe("Illustration");
      const bar = within(left as HTMLElement).getByTestId("fashion-card-bar");
      expect(classesOf(bar)).toEqual(
        expect.arrayContaining(["h-0.5", "w-24", "rounded-[1px]"]),
      );
      expect(
        parseFloat((bar.firstElementChild as HTMLElement).style.width),
      ).toBeCloseTo(((index + 1) / 26) * 100, 2);
      expect(classesOf(right as HTMLElement)).toEqual(
        expect.arrayContaining(["rounded-pill", "bg-white/20"]),
      );
    });
    for (const caption of captions(frame())) {
      expect(classesOf(caption)).toEqual(
        expect.arrayContaining([
          "bottom-5",
          "left-5",
          "w-[260px]",
          "lg:bottom-10",
          "lg:left-10",
          "lg:w-[520px]",
        ]),
      );
    }
  });

  it("shows a still picture and the dates per event, no walker", () => {
    render(<FashionCalendar today={TODAY} />);
    const slides = within(frame()).getAllByTestId("fashion-slide");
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
    });
  });

  it("draws a scroll-progress indicator under the carousel that follows the swipe", () => {
    render(<FashionCalendar today={TODAY} />);
    const gallery = screen.getByTestId("fashion-gallery");
    const indicator = screen.getByTestId("fashion-gallery-indicator");
    const thumb = screen.getByTestId("fashion-gallery-thumb");
    expect(
      gallery.compareDocumentPosition(indicator) &
        Node.DOCUMENT_POSITION_FOLLOWING,
    ).toBeTruthy();
    expect(gallery.contains(indicator)).toBe(false);
    expect(classesOf(indicator)).toEqual(
      expect.arrayContaining(["h-1", "w-[160px]", "lg:ml-[120px]", "ml-4"]),
    );
    expect(classesOf(thumb)).toEqual(expect.arrayContaining(["h-1", "w-8"]));
    Object.defineProperty(gallery, "scrollWidth", { value: 3000 });
    Object.defineProperty(gallery, "clientWidth", { value: 1000 });
    const swipe = (left: number) =>
      act(() => {
        gallery.scrollLeft = left;
        gallery.dispatchEvent(new Event("scroll", { bubbles: true }));
      });
    swipe(0);
    expect(thumb.style.transform).toBe("translateX(0px)");
    swipe(1000);
    expect(thumb.style.transform).toBe("translateX(64px)");
    swipe(2000);
    expect(thumb.style.transform).toBe("translateX(128px)");
  });

  it("keeps the gallery as tall as the pinned stage so the swap does not jump", () => {
    render(<FashionCalendar today={TODAY} />);
    expect(frame().style.minHeight).toMatch(/100svh/);
    expect(stage().style.height).toBe(frame().style.minHeight);
  });
});

describe("FashionCalendar server render", () => {
  // jsdom never turns the muted attribute into the muted property the way a browser does.
  const mutedProperty = Object.getOwnPropertyDescriptor(
    HTMLMediaElement.prototype,
    "muted",
  );
  beforeEach(() => {
    Object.defineProperty(HTMLMediaElement.prototype, "muted", {
      configurable: true,
      get(this: HTMLMediaElement) {
        return this.hasAttribute("muted");
      },
      set(this: HTMLMediaElement, value: boolean) {
        this.toggleAttribute("muted", value);
      },
    });
  });
  afterEach(() => {
    if (mutedProperty) {
      Object.defineProperty(HTMLMediaElement.prototype, "muted", mutedProperty);
    }
  });

  async function hydrate(reduced: boolean) {
    setReducedMotion(false);
    const errors = vi.spyOn(console, "error").mockImplementation(() => {});
    const view = renderToString(<FashionCalendar today={TODAY} />);
    const container = document.createElement("div");
    container.innerHTML = view;
    document.body.append(container);
    setReducedMotion(reduced);
    return { container, errors, view };
  }

  it("paints both the stage and the gallery on the server for everyone, with the clip not attached", async () => {
    const { container, errors, view } = await hydrate(false);
    expect(view).toContain('data-testid="fashion-stage"');
    expect(view).toContain('data-testid="fashion-gallery"');
    expect(view).toContain("motion-reduce:hidden");
    expect(view).toContain("motion-reduce:flex");
    const video = container.querySelector("video")!;
    expect(video.querySelectorAll("source")).toHaveLength(0);
    expect(video.getAttribute("poster")).toBeNull();
    expect(video.getAttribute("preload")).toBe("none");
    // her poster frame is in the server HTML for everyone, inside the stage the media query hides
    const posterLayer = container.querySelector<HTMLElement>(
      '[data-testid="fashion-walker-poster"]',
    )!;
    expect(posterLayer.style.backgroundImage).toMatch(POSTER_URL);
    expect(posterLayer.closest(".motion-reduce\\:hidden")).toBe(
      container.querySelector('[data-testid="fashion-track"]'),
    );
    expect(view).toContain("walker-poster.webp");
    expect(container.querySelectorAll("li")).toHaveLength(52);
    expect(
      container.querySelector<HTMLElement>('[data-testid="fashion-stage"]')!
        .style.height,
    ).toMatch(/100svh/);
    for (const event of ORDER) {
      expect(container.textContent).toContain(event.name);
      expect(container.textContent).toContain(dateLine(event, TODAY));
    }
    expect(loadSpy).not.toHaveBeenCalled();
    await act(async () => {
      hydrateRoot(container, <FashionCalendar today={TODAY} />);
    });
    expect(errors).not.toHaveBeenCalled();
    errors.mockRestore();
    container.remove();
  });

  it("attaches the clip after hydration only when motion is allowed", async () => {
    const { container, errors } = await hydrate(false);
    await act(async () => {
      hydrateRoot(container, <FashionCalendar today={TODAY} />);
    });
    const video = container.querySelector("video")!;
    expect(video.querySelectorAll("source")).toHaveLength(2);
    expect(video.getAttribute("poster")).toBe(
      "/landing/fashion-weeks/walker-poster.webp",
    );
    expect(
      container.querySelector<HTMLElement>(
        '[data-testid="fashion-walker-poster"]',
      )!.style.opacity,
    ).toBe("");
    expect(video.preload).toBe("auto");
    expect(loadSpy).toHaveBeenCalledTimes(1);
    expect(
      container.querySelector('[data-testid="fashion-gallery"]'),
    ).not.toBeNull();
    expect(errors).not.toHaveBeenCalled();
    errors.mockRestore();
    container.remove();
  });

  it("never attaches the clip after hydration when Reduce Motion is set, and shifts nothing", async () => {
    const { container, errors } = await hydrate(true);
    const before = container.innerHTML;
    await act(async () => {
      hydrateRoot(container, <FashionCalendar today={TODAY} />);
    });
    const video = container.querySelector("video")!;
    expect(video.querySelectorAll("source")).toHaveLength(0);
    expect(video.getAttribute("poster")).toBeNull();
    expect(video.preload).toBe("none");
    expect(loadSpy).not.toHaveBeenCalled();
    expect(container.innerHTML).toBe(before);
    expect(errors).not.toHaveBeenCalled();
    errors.mockRestore();
    container.remove();
  });
});
