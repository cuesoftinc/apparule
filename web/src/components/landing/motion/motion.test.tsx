import { readFileSync } from "node:fs";
import { join } from "node:path";
import { act, render } from "@testing-library/react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { Counter } from "./Counter";
import { LandingMotion } from "./LandingMotion";
import { Parallax } from "./Parallax";
import { Reveal } from "./Reveal";
import { standardEase } from "./ease";
import { motionMode, slowConnection } from "./env";
import { REVEAL_ROOT_MARGIN, watchedCount } from "./reveal-observer";
import { scrollSubscribers } from "./scroll-loop";
import { COUNT_MS, formatCount, parseCount } from "./useCounter";
import { FADE_MS, MOVE_MS, revealDelay } from "./useReveal";

// The landing's one entrance (spec C85 §1.5): a fade and a rise, once, when
// an element is reached; nothing on screen at load animates; Reduce Motion
// and the off switch reveal nothing (everything is at rest). Two effects ride
// on it: figures that count up once when reached, and a layer that drifts
// against the scroll; neither runs under Reduce Motion, and nothing responds
// to the pointer (no tilt, no pull, no shake).

type Callback = (entries: Partial<IntersectionObserverEntry>[]) => void;

class FakeObserver {
  static instances: FakeObserver[] = [];
  observed = new Set<Element>();
  disconnected = false;
  constructor(
    public callback: Callback,
    public options?: IntersectionObserverInit,
  ) {
    FakeObserver.instances.push(this);
  }
  observe(el: Element) {
    this.observed.add(el);
  }
  unobserve(el: Element) {
    this.observed.delete(el);
  }
  disconnect() {
    this.disconnected = true;
    this.observed.clear();
  }
  emit(targets: Element[], isIntersecting = true) {
    this.callback(targets.map((target) => ({ target, isIntersecting })));
  }
}

function setMedia({ reduced = false } = {}) {
  vi.stubGlobal("matchMedia", (query: string) => ({
    matches: query.includes("reduce") ? reduced : false,
    media: query,
    addEventListener: () => {},
    removeEventListener: () => {},
  }));
}

function belowTheFold() {
  vi.spyOn(Element.prototype, "getBoundingClientRect").mockReturnValue({
    top: 5000,
    left: 0,
    width: 200,
    height: 100,
    bottom: 5100,
    right: 200,
    x: 0,
    y: 5000,
    toJSON: () => ({}),
  });
}

const observer = () =>
  FakeObserver.instances[FakeObserver.instances.length - 1];

beforeEach(() => {
  FakeObserver.instances = [];
  vi.stubGlobal("IntersectionObserver", FakeObserver);
  setMedia();
  delete document.documentElement.dataset.lnMotion;
});

afterEach(() => {
  expect(watchedCount()).toBe(0);
  vi.unstubAllGlobals();
  vi.restoreAllMocks();
  vi.useRealTimers();
});

describe("motion mode", () => {
  it("is on, reduced or off", () => {
    expect(motionMode()).toBe("on");
    setMedia({ reduced: true });
    expect(motionMode()).toBe("reduced");
    document.documentElement.dataset.lnMotion = "off";
    expect(motionMode()).toBe("off");
  });

  it("is off where the browser has no media queries or observer", () => {
    vi.stubGlobal("IntersectionObserver", undefined);
    expect(motionMode()).toBe("off");
  });

  it("reads Save-Data and 2g or 3g connections as slow", () => {
    const set = (value: unknown) =>
      Object.defineProperty(navigator, "connection", {
        value,
        configurable: true,
      });
    set(undefined);
    expect(slowConnection()).toBe(false);
    set({ saveData: true, effectiveType: "4g" });
    expect(slowConnection()).toBe(true);
    set({ saveData: false, effectiveType: "3g" });
    expect(slowConnection()).toBe(true);
    set({ saveData: false, effectiveType: "4g" });
    expect(slowConnection()).toBe(false);
    set(undefined);
  });
});

describe("reveal timing", () => {
  it("the header goes first, media 120 ms later, siblings 80 ms each, at most 3 steps", () => {
    expect(revealDelay(false, 0)).toBe(0);
    expect(revealDelay(true, 0)).toBe(120);
    expect(revealDelay(true, 1)).toBe(200);
    expect(revealDelay(true, 3)).toBe(360);
    expect(revealDelay(true, 9)).toBe(360);
    expect(revealDelay(false, 2)).toBe(160);
  });

  it("fades over 600 ms and rises over 700 ms on the app's one easing, from --ln-rise", () => {
    expect([FADE_MS, MOVE_MS]).toEqual([600, 700]);
    const css = readFileSync(join(__dirname, "motion.css"), "utf8");
    expect(css).toContain("opacity 600ms var(--ln-ease)");
    expect(css).toContain("translate 700ms var(--ln-ease)");
    expect(css).toContain("translate: 0 var(--ln-rise)");
    expect(css).toContain("--ln-ease: var(--ap-ease-standard");
    const tokens = readFileSync(
      join(__dirname, "../../../design/landing-tokens.css"),
      "utf8",
    );
    const rises = [...tokens.matchAll(/--ln-rise:\s*(\d+)px/g)].map((m) =>
      Number(m[1]),
    );
    expect(rises).toEqual([16, 20, 24]);
  });

  it("an element is seen once its top crosses 88% of the viewport", () => {
    expect(REVEAL_ROOT_MARGIN).toBe("0px 0px -12% 0px");
  });
});

describe("Reveal", () => {
  it("renders its element with its delay and children, and nothing else", () => {
    const { container, unmount } = render(
      <Reveal as="li" media step={2}>
        text
      </Reveal>,
    );
    const el = container.firstElementChild as HTMLElement;
    expect(el.tagName).toBe("LI");
    expect(el.dataset.reveal).toBe("");
    expect(el.style.getPropertyValue("--ln-delay")).toBe("280ms");
    expect(el).toHaveTextContent("text");
    unmount();
  });

  it("an element on screen at mount is painted in place and watches nothing", () => {
    const { container, unmount } = render(<Reveal>x</Reveal>);
    expect((container.firstElementChild as HTMLElement).dataset.state).toBe(
      "done",
    );
    expect(FakeObserver.instances).toHaveLength(0);
    unmount();
  });

  it("waits below the fold, runs once when reached, settles and never replays", () => {
    belowTheFold();
    vi.useFakeTimers();
    const { container, unmount } = render(<Reveal media>a</Reveal>);
    const el = container.firstElementChild as HTMLElement;
    expect(el.dataset.state).toBeUndefined();
    expect(observer().options?.rootMargin).toBe(REVEAL_ROOT_MARGIN);
    act(() => observer().emit([el]));
    expect(el.dataset.state).toBe("in");
    expect(watchedCount()).toBe(0);
    act(() => {
      vi.advanceTimersByTime(700 + 120);
    });
    expect(el.dataset.state).toBe("done");
    unmount();
  });

  it("one observer serves every reveal and disconnects with the last", () => {
    belowTheFold();
    const { container, unmount } = render(
      <>
        <Reveal>a</Reveal>
        <Reveal>b</Reveal>
        <Reveal>c</Reveal>
      </>,
    );
    expect(FakeObserver.instances).toHaveLength(1);
    expect(watchedCount()).toBe(3);
    act(() => observer().emit([...container.children]));
    expect(watchedCount()).toBe(0);
    expect(observer().disconnected).toBe(true);
    unmount();
  });

  it("ignores a report of an element that is not in view", () => {
    belowTheFold();
    const { container, unmount } = render(<Reveal>a</Reveal>);
    const el = container.firstElementChild as HTMLElement;
    act(() => observer().emit([el], false));
    expect(el.dataset.state).toBeUndefined();
    expect(watchedCount()).toBe(1);
    unmount();
  });

  it("at the end of the page every element still waiting is seen", () => {
    belowTheFold();
    vi.stubGlobal("requestAnimationFrame", (cb: FrameRequestCallback) => {
      cb(0);
      return 1;
    });
    Object.defineProperty(document.documentElement, "scrollHeight", {
      value: 700,
      configurable: true,
    });
    const { container, unmount } = render(<Reveal>a</Reveal>);
    act(() => {
      window.dispatchEvent(new Event("scroll"));
    });
    expect((container.firstElementChild as HTMLElement).dataset.state).toBe(
      "in",
    );
    unmount();
    Reflect.deleteProperty(document.documentElement, "scrollHeight");
  });

  it("Reduce Motion and the off switch reveal nothing: everything is at rest", () => {
    belowTheFold();
    setMedia({ reduced: true });
    const view = render(<Reveal>a</Reveal>);
    expect(
      (view.container.firstElementChild as HTMLElement).dataset.state,
    ).toBeUndefined();
    expect(FakeObserver.instances).toHaveLength(0);
    view.unmount();
    setMedia();
    document.documentElement.dataset.lnMotion = "off";
    const utils = render(<Reveal>a</Reveal>);
    expect(FakeObserver.instances).toHaveLength(0);
    utils.unmount();
  });

  it("the stylesheet hides a waiting element only once the page's mode is on", () => {
    const css = readFileSync(join(__dirname, "motion.css"), "utf8");
    expect(css).toMatch(
      /\.landing\[data-motion="on"\] \[data-reveal\]:not\(\[data-state\]\)/,
    );
    expect(css).toContain("prefers-reduced-motion: no-preference");
  });
});

describe("LandingMotion", () => {
  it("sets the page's motion mode and draws nothing", () => {
    const { container, unmount } = render(
      <div className="landing">
        <LandingMotion />
      </div>,
    );
    const root = container.firstElementChild as HTMLElement;
    expect(root.dataset.motion).toBe("on");
    expect(root.children).toHaveLength(0);
    unmount();
    expect(root.dataset.motion).toBeUndefined();
  });
});

// requestAnimationFrame as a queue the test flushes by hand.
function stubFrames() {
  let queue: FrameRequestCallback[] = [];
  vi.stubGlobal("requestAnimationFrame", (cb: FrameRequestCallback) => {
    queue.push(cb);
    return queue.length;
  });
  vi.stubGlobal("cancelAnimationFrame", () => {
    queue = [];
  });
  return (now = 0) => {
    const run = queue;
    queue = [];
    for (const cb of run) cb(now);
  };
}

function box(top: number, height: number) {
  vi.spyOn(Element.prototype, "getBoundingClientRect").mockReturnValue({
    top,
    left: 0,
    width: 200,
    height,
    bottom: top + height,
    right: 200,
    x: 0,
    y: top,
    toJSON: () => ({}),
  });
}

describe("the one easing for script", () => {
  it("is the stylesheet's curve: starts at 0, ends at 1, never overshoots, eases out", () => {
    expect(standardEase(0)).toBe(0);
    expect(standardEase(1)).toBe(1);
    let last = 0;
    for (let i = 1; i <= 100; i += 1) {
      const value = standardEase(i / 100);
      expect(value).toBeGreaterThanOrEqual(last);
      expect(value).toBeLessThanOrEqual(1);
      last = value;
    }
    expect(standardEase(0.5)).toBeGreaterThan(0.8);
  });
});

describe("counting figures", () => {
  it("reads a figure into prefix, number and suffix and writes it back the same way", () => {
    expect(parseCount("₦142,000")).toEqual({
      prefix: "₦",
      suffix: "",
      value: 142000,
      decimals: 0,
      grouped: true,
    });
    const followers = parseCount("12.4k followers")!;
    expect(followers).toMatchObject({ value: 12.4, decimals: 1 });
    expect(formatCount(followers, 7.123)).toBe("7.1k followers");
    expect(formatCount(parseCount("₦142,000")!, 98000)).toBe("₦98,000");
    expect(parseCount("Follow")).toBeNull();
  });

  it("a figure on screen at mount keeps its text and watches nothing", () => {
    const { container, unmount } = render(<Counter text="₦142,000" />);
    expect(container.firstElementChild).toHaveTextContent("₦142,000");
    expect(FakeObserver.instances).toHaveLength(0);
    unmount();
  });

  it("below the fold it reads as its final text until reached, then counts once on the one easing and ends as it began", () => {
    belowTheFold();
    const flush = stubFrames();
    vi.spyOn(performance, "now").mockReturnValue(1000);
    const { container, unmount } = render(<Counter as="p" text="₦142,000" />);
    const el = container.firstElementChild as HTMLElement;
    expect(el.dataset.counter).toBe("");
    expect(el).toHaveTextContent("₦142,000");
    expect(watchedCount()).toBe(1);
    act(() => observer().emit([el]));
    expect(watchedCount()).toBe(0);
    expect(el).toHaveTextContent("₦0");
    expect(el.dataset.counting).toBe("");
    expect(el.style.minWidth).toBe("200px");
    act(() => flush(1000 + COUNT_MS / 2));
    expect(el.textContent).not.toBe("₦0");
    expect(el.textContent).not.toBe("₦142,000");
    act(() => flush(1000 + COUNT_MS));
    expect(el).toHaveTextContent("₦142,000");
    expect(el.dataset.counting).toBeUndefined();
    expect(el.style.minWidth).toBe("");
    unmount();
  });

  it("leaving mid-count puts the final text back and stops", () => {
    belowTheFold();
    const flush = stubFrames();
    vi.spyOn(performance, "now").mockReturnValue(0);
    const { container, unmount } = render(<Counter text="12.4k followers" />);
    const el = container.firstElementChild as HTMLElement;
    act(() => observer().emit([el]));
    act(() => flush(100));
    unmount();
    expect(el.textContent).toBe("12.4k followers");
    expect(el.dataset.counting).toBeUndefined();
  });

  it("Reduce Motion and the off switch never count: the text is the text", () => {
    belowTheFold();
    setMedia({ reduced: true });
    const view = render(<Counter text="₦98,000" />);
    expect(view.container.firstElementChild).toHaveTextContent("₦98,000");
    expect(FakeObserver.instances).toHaveLength(0);
    view.unmount();
    setMedia();
    document.documentElement.dataset.lnMotion = "off";
    const off = render(<Counter text="₦98,000" />);
    expect(off.container.firstElementChild).toHaveTextContent("₦98,000");
    expect(FakeObserver.instances).toHaveLength(0);
    off.unmount();
  });

  it("counts only while counting: tabular figures and a held width, nothing at rest", () => {
    const css = readFileSync(join(__dirname, "motion.css"), "utf8");
    expect(css).toContain("[data-counter][data-counting]");
    expect(css).toContain("font-variant-numeric: tabular-nums");
    expect(css).not.toMatch(/\[data-counter\]\s*\{/);
  });
});

describe("Parallax", () => {
  const frame = (el: HTMLElement) => el.style.transform;
  // the vertical drift in px; jsdom writes a bare 0 back as 0px, so both read as no sideways or depth move
  const drift = (el: HTMLElement) =>
    Number(
      /^translate3d\(0(?:px)?, (-?[\d.]+)px, 0(?:px)?\)$/.exec(frame(el))![1],
    );

  function mount(origin?: "center" | "top") {
    return render(
      <section data-section="">
        <Parallax amplitude={20} origin={origin} data-testid="layer">
          text
        </Parallax>
      </section>,
    );
  }

  it("renders its element with its children and sits at rest until its section is on screen", () => {
    box(0, 1000);
    const { getByTestId, unmount } = mount();
    const el = getByTestId("layer");
    expect(el.dataset.parallax).toBe("");
    expect(el).toHaveTextContent("text");
    expect(frame(el)).toBe("");
    expect(scrollSubscribers()).toBe(0);
    unmount();
  });

  it("drifts from the section's position, a translate and nothing else, and follows the scroll while on screen only", () => {
    box(0, 1000);
    const flush = stubFrames();
    const { getByTestId, unmount } = mount();
    const el = getByTestId("layer");
    const host = el.closest("section") as HTMLElement;
    act(() => observer().emit([host], true));
    expect(scrollSubscribers()).toBe(1);
    act(() => flush());
    // section centre 500, viewport 768: (500 - 384) / (384 + 500) of 20 px, against the scroll
    expect(drift(el)).toBe(-2.6);
    expect(frame(el)).not.toMatch(/rotate|scale|perspective|skew/);
    expect(el.style.willChange).toBe("");
    act(() => observer().emit([host], false));
    expect(scrollSubscribers()).toBe(0);
    unmount();
    expect(frame(el)).toBe("");
  });

  it("never moves further than its amplitude, whatever the scroll", () => {
    const flush = stubFrames();
    const { getByTestId, unmount } = mount();
    const el = getByTestId("layer");
    const host = el.closest("section") as HTMLElement;
    for (const top of [-9000, -300, 0, 400, 9000]) {
      box(top, 1000);
      act(() => observer().emit([host], true));
      act(() => flush());
      const y = drift(el);
      expect(Math.abs(y)).toBeLessThanOrEqual(20);
      act(() => observer().emit([host], false));
    }
    unmount();
  });

  it("from the top, it is exactly in place at the top of the page and lags behind as the page scrolls", () => {
    box(0, 1000);
    const flush = stubFrames();
    const { getByTestId, unmount } = mount("top");
    const el = getByTestId("layer");
    const host = el.closest("section") as HTMLElement;
    act(() => observer().emit([host], true));
    act(() => flush());
    expect(drift(el)).toBe(0);
    vi.stubGlobal("scrollY", 500);
    act(() => {
      window.dispatchEvent(new Event("scroll"));
    });
    act(() => flush());
    expect(drift(el)).toBe(10);
    unmount();
  });

  it("Reduce Motion and the off switch write nothing and watch nothing", () => {
    box(0, 1000);
    setMedia({ reduced: true });
    const view = mount();
    expect(FakeObserver.instances).toHaveLength(0);
    expect(frame(view.getByTestId("layer"))).toBe("");
    view.unmount();
    setMedia();
    document.documentElement.dataset.lnMotion = "off";
    const off = mount();
    expect(FakeObserver.instances).toHaveLength(0);
    off.unmount();
  });

  it("the stylesheet holds a layer still under Reduce Motion as well", () => {
    const css = readFileSync(join(__dirname, "motion.css"), "utf8");
    expect(css).toMatch(
      /prefers-reduced-motion: reduce\)\s*\{\s*\.landing \[data-parallax\]\s*\{\s*transform: none !important/,
    );
  });
});

describe("nothing responds to the pointer", () => {
  it("no landing motion module listens for a pointer, mouse or hover (no tilt, pull or shake)", () => {
    for (const file of [
      "Parallax.tsx",
      "useParallax.ts",
      "Counter.tsx",
      "useCounter.ts",
      "Reveal.tsx",
      "useReveal.ts",
      "scroll-loop.ts",
    ]) {
      const text = readFileSync(join(__dirname, file), "utf8");
      expect(text, file).not.toMatch(/pointer(move|enter|leave|down)|mouse/i);
    }
  });
});
