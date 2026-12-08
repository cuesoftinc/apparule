import { readFileSync } from "node:fs";
import { join } from "node:path";
import { act, render } from "@testing-library/react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { LandingMotion } from "./LandingMotion";
import { Reveal } from "./Reveal";
import { motionMode, slowConnection } from "./env";
import { REVEAL_ROOT_MARGIN, watchedCount } from "./reveal-observer";
import { FADE_MS, MOVE_MS, revealDelay } from "./useReveal";

// The landing's one entrance (spec C85 §1.5): a fade and a rise, once, when
// an element is reached; nothing on screen at load animates; Reduce Motion
// and the off switch reveal nothing (everything is at rest).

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
