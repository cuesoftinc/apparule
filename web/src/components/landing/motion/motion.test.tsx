import { act, fireEvent, render } from "@testing-library/react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { Counter } from "./Counter";
import { FAST_SCROLL_SETTLE_MS, LandingMotion } from "./LandingMotion";
import { CLIPS } from "../landing-clips";
import { LivePhone, PHONE_TILT_DEG } from "./LivePhone";
import { Parallax } from "./Parallax";
import { Reveal } from "./Reveal";
import { SplitWords } from "./SplitWords";
import { motionMode, slowConnection } from "./env";
import { watchedCount } from "./reveal-observer";
import { scrollSubscribers } from "./scroll-loop";
import { formatCount, parseCount } from "./useCounter";
import { exitCount } from "./useExit";
import { WIGGLE_MAX_DEG, WIGGLE_MAX_PX, wiggle } from "./wiggle";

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
  emit(entries: { target: Element; top?: number; left?: number }[]) {
    this.callback(
      entries.map(({ target, top = 0, left = 0 }) => ({
        target,
        isIntersecting: true,
        boundingClientRect: { top, left } as DOMRectReadOnly,
      })),
    );
  }
}

function setMedia({ reduced = false, hover = true } = {}) {
  vi.stubGlobal("matchMedia", (query: string) => ({
    matches: query.includes("reduce")
      ? reduced
      : query.includes("hover")
        ? hover
        : false,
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

function observer() {
  return FakeObserver.instances[FakeObserver.instances.length - 1];
}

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

describe("Reveal", () => {
  it("renders its element with the reveal attributes and its children", () => {
    const { container, unmount } = render(
      <Reveal as="li" from="fan" index={2}>
        text
      </Reveal>,
    );
    const el = container.firstElementChild as HTMLElement;
    expect(el.tagName).toBe("LI");
    expect(el.dataset.reveal).toBe("view");
    expect(el.dataset.from).toBe("fan");
    expect(el.style.getPropertyValue("--ln-i")).toBe("2");
    expect(el).toHaveTextContent("text");
    unmount();
  });

  it("a media reveal follows the header by one slot and a step follows its siblings", () => {
    const { container, unmount } = render(
      <>
        <Reveal media>m</Reveal>
        <Reveal step={2}>s</Reveal>
        <Reveal media step={1}>
          ms
        </Reveal>
        <Reveal index={5} step={2}>
          i
        </Reveal>
        <Reveal>plain</Reveal>
      </>,
    );
    const slot = (i: number) =>
      (container.children[i] as HTMLElement).style.getPropertyValue("--ln-i");
    expect([0, 1, 2, 3, 4].map(slot)).toEqual(["1", "2", "2", "5", ""]);
    unmount();
  });

  it("plain={false} keeps the arrival of a reveal that holds a control, plain forces a fade", () => {
    const { container, unmount } = render(
      <>
        <Reveal plain={false} from="scale" tilt>
          <button type="button">Play</button>
        </Reveal>
        <Reveal plain from="left" tilt>
          <figure>a picture</figure>
        </Reveal>
      </>,
    );
    const [kept, forced] = [...container.children] as HTMLElement[];
    expect(kept.dataset.from).toBe("scale");
    expect(kept.dataset.plain).toBeUndefined();
    expect(kept.dataset.tilt).toBe("true");
    expect(forced.dataset.from).toBe("fade");
    expect(forced.dataset.plain).toBe("true");
    expect(forced.dataset.tilt).toBeUndefined();
    unmount();
  });

  it("an element already on screen at mount stays as painted and watches nothing", () => {
    const { container, unmount } = render(<Reveal>x</Reveal>);
    expect((container.firstElementChild as HTMLElement).dataset.state).toBe(
      "done",
    );
    expect(FakeObserver.instances).toHaveLength(0);
    unmount();
  });

  it("waits below the fold, then runs in reading order and settles", () => {
    belowTheFold();
    vi.useFakeTimers();
    const { container, unmount } = render(
      <>
        <Reveal data-testid="a">a</Reveal>
        <Reveal data-testid="b">b</Reveal>
      </>,
    );
    const [a, b] = [...container.children] as HTMLElement[];
    expect(a.dataset.state).toBeUndefined();
    expect(FakeObserver.instances).toHaveLength(1);
    act(() =>
      observer().emit([
        { target: b, top: 300, left: 400 },
        { target: a, top: 300, left: 0 },
      ]),
    );
    expect(a.dataset.state).toBe("in");
    expect(a.style.getPropertyValue("--ln-i")).toBe("0");
    expect(b.style.getPropertyValue("--ln-i")).toBe("1");
    act(() => {
      vi.advanceTimersByTime(3000);
    });
    expect(a.dataset.state).toBe("done");
    unmount();
    vi.useRealTimers();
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
    act(() =>
      observer().emit([...container.children].map((target) => ({ target }))),
    );
    expect(watchedCount()).toBe(0);
    expect(observer().disconnected).toBe(true);
    unmount();
  });

  it("ignores the first report of an element that is not in view", () => {
    belowTheFold();
    const { container, unmount } = render(<Reveal>a</Reveal>);
    const el = container.firstElementChild as HTMLElement;
    act(() =>
      observer().callback([
        {
          target: el,
          isIntersecting: false,
        } as unknown as IntersectionObserverEntry,
      ]),
    );
    expect(el.dataset.state).toBeUndefined();
    expect(watchedCount()).toBe(1);
    unmount();
  });

  it("Reduce Motion still reveals (the stylesheet turns it into a short fade)", () => {
    setMedia({ reduced: true });
    belowTheFold();
    const { container, unmount } = render(<Reveal>a</Reveal>);
    act(() =>
      observer().emit([{ target: container.firstElementChild as Element }]),
    );
    expect((container.firstElementChild as HTMLElement).dataset.state).toBe(
      "in",
    );
    unmount();
  });

  it("the off switch watches nothing and leaves everything visible", () => {
    document.documentElement.dataset.lnMotion = "off";
    belowTheFold();
    const { container, unmount } = render(<Reveal>a</Reveal>);
    expect((container.firstElementChild as HTMLElement).dataset.state).toBe(
      undefined,
    );
    expect(FakeObserver.instances).toHaveLength(0);
    unmount();
  });

  it("a load reveal is pure CSS: no observer, no state", () => {
    belowTheFold();
    const { container, unmount } = render(<Reveal on="load">a</Reveal>);
    const el = container.firstElementChild as HTMLElement;
    expect(el.dataset.reveal).toBe("load");
    expect(el.dataset.state).toBeUndefined();
    expect(FakeObserver.instances).toHaveLength(0);
    unmount();
  });

  it("splits a text child into masked words and keeps the text", () => {
    const { container, unmount } = render(
      <Reveal as="h2" words>
        Where fashion walks
      </Reveal>,
    );
    expect(container.querySelectorAll(".ln-w")).toHaveLength(3);
    expect(container.firstElementChild).toHaveTextContent(
      "Where fashion walks",
    );
    unmount();
  });
});

describe("tilt", () => {
  function setup() {
    vi.spyOn(Element.prototype, "getBoundingClientRect").mockReturnValue({
      top: 0,
      left: 0,
      width: 200,
      height: 100,
      bottom: 100,
      right: 200,
      x: 0,
      y: 0,
      toJSON: () => ({}),
    });
    vi.stubGlobal("requestAnimationFrame", (cb: FrameRequestCallback) => {
      cb(0);
      return 1;
    });
    const view = render(
      <Reveal tilt radius={20}>
        card
      </Reveal>,
    );
    return { view, el: view.container.firstElementChild as HTMLElement };
  }

});

describe("parallax", () => {
  it("follows the scroll only while its section is on screen, then lets go", () => {
    vi.stubGlobal("requestAnimationFrame", () => 1);
    vi.stubGlobal("cancelAnimationFrame", () => {});
    const { container, unmount } = render(
      <div data-section="">
        <Parallax amplitude={50} />
      </div>,
    );
    const layer = container.querySelector<HTMLElement>("[data-parallax]")!;
    expect(scrollSubscribers()).toBe(0);
    const host = container.firstElementChild as Element;
    act(() => observer().emit([{ target: host }]));
    expect(scrollSubscribers()).toBe(1);
    expect(layer.style.willChange).toBe("transform");
    act(() =>
      observer().callback([
        {
          target: host,
          isIntersecting: false,
        } as unknown as IntersectionObserverEntry,
      ]),
    );
    expect(scrollSubscribers()).toBe(0);
    expect(layer.style.willChange).toBe("");
    unmount();
    expect(observer().disconnected).toBe(true);
  });

});

describe("counter", () => {
  it("parses and formats the figures the landing shows", () => {
    expect(parseCount("2.4k")).toMatchObject({
      value: 2.4,
      suffix: "k",
      decimals: 1,
    });
    expect(parseCount("86")).toMatchObject({ value: 86, decimals: 0 });
    expect(parseCount("₦142,000")).toMatchObject({
      value: 142000,
      prefix: "₦",
      grouped: true,
    });
    expect(parseCount("12.4k followers")).toMatchObject({
      suffix: "k followers",
    });
    expect(parseCount("Follow")).toBeNull();
    const money = parseCount("₦142,000")!;
    expect(formatCount(money, 142000)).toBe("₦142,000");
    expect(formatCount(money, 0)).toBe("₦0");
    expect(formatCount(parseCount("2.4k")!, 1.234)).toBe("1.2k");
  });

  it("is its final text before script and under Reduce Motion", () => {
    setMedia({ reduced: true });
    const { container, unmount } = render(<Counter text="2.4k" />);
    expect(container.firstElementChild).toHaveTextContent("2.4k");
    expect(FakeObserver.instances).toHaveLength(0);
    unmount();
  });

  it("below the fold: keeps its final text until seen, then counts up from zero to it", () => {
    belowTheFold();
    vi.useFakeTimers({
      toFake: ["requestAnimationFrame", "cancelAnimationFrame", "performance"],
    });
    const { container, unmount } = render(<Counter text="₦142,000" />);
    const el = container.firstElementChild as HTMLElement;
    expect(el.textContent).toBe("₦142,000");
    act(() => observer().emit([{ target: el }]));
    expect(el.textContent).toBe("₦0");
    act(() => {
      vi.advanceTimersByTime(2000);
    });
    expect(el.textContent).toBe("₦142,000");
    expect(el.style.fontVariantNumeric).toBe("");
    unmount();
    vi.useRealTimers();
  });

  it("already on screen at load: stays as painted, no observer", () => {
    const { container, unmount } = render(<Counter text="12.4k followers" />);
    expect(container.firstElementChild).toHaveTextContent("12.4k followers");
    expect(FakeObserver.instances).toHaveLength(0);
    unmount();
  });

});

describe("SplitWords", () => {
  it("keeps the text and gives each word its slot", () => {
    const { container } = render(
      <h2>
        <SplitWords text="Try it on first" />
      </h2>,
    );
    expect(container.firstElementChild).toHaveTextContent("Try it on first");
    const slots = [...container.querySelectorAll<HTMLElement>("i")].map((i) =>
      i.style.getPropertyValue("--ln-w"),
    );
    expect(slots).toEqual(["0", "1", "2", "3"]);
  });
});

function stubAnimate() {
  const animate = vi.fn(() => {
    const listeners: Record<string, () => void> = {};
    return {
      addEventListener: (type: string, fn: () => void) => {
        listeners[type] = fn;
      },
      finish: () => listeners.finish?.(),
    };
  });
  Object.defineProperty(HTMLElement.prototype, "animate", {
    configurable: true,
    writable: true,
    value: animate,
  });
  return animate;
}

describe("wiggle", () => {
  afterEach(() => {
    delete (HTMLElement.prototype as { animate?: unknown }).animate;
  });

  it("does nothing under Reduce Motion, with motion off, or mid-reveal", () => {
    const animate = stubAnimate();
    const el = document.createElement("div");
    setMedia({ reduced: true });
    expect(wiggle(el)).toBe(false);
    setMedia();
    document.documentElement.dataset.lnMotion = "off";
    expect(wiggle(el)).toBe(false);
    delete document.documentElement.dataset.lnMotion;
    el.dataset.state = "in";
    expect(wiggle(el)).toBe(false);
    expect(animate).not.toHaveBeenCalled();
  });

  it("nothing shakes on its own", () => {
    vi.useFakeTimers();
    const animate = stubAnimate();
    const { unmount } = render(<Reveal tilt>card</Reveal>);
    act(() => {
      vi.advanceTimersByTime(60_000);
    });
    expect(animate).not.toHaveBeenCalled();
    unmount();
    vi.useRealTimers();
  });

  it("a tilt card shakes on hover and releases everything on unmount", () => {
    const animate = stubAnimate();
    const { container, unmount } = render(<Reveal tilt>card</Reveal>);
    const el = container.firstElementChild as HTMLElement;
    expect(el.dataset.leave).toBe("true");
    expect(el.dataset.alt).toBe("true");
    fireEvent.pointerEnter(el, { pointerType: "mouse" });
    expect(animate).toHaveBeenCalledTimes(1);
    unmount();
    expect(exitCount()).toBe(0);
  });

  it("a tap shakes a card that hover never reached (touch)", () => {
    const animate = stubAnimate();
    const { container, unmount } = render(<Reveal tilt>card</Reveal>);
    const el = container.firstElementChild as HTMLElement;
    fireEvent.pointerEnter(el, { pointerType: "touch" });
    expect(animate).not.toHaveBeenCalled();
    fireEvent.pointerDown(el, { pointerType: "touch" });
    expect(animate).toHaveBeenCalledTimes(1);
    unmount();
  });
});

describe("slide out", () => {
  it("marks a card out once it is above the line and back in when it returns", () => {
    const { container, unmount } = render(<Reveal tilt>card</Reveal>);
    const el = container.firstElementChild as HTMLElement;
    const io = FakeObserver.instances.find((o) =>
      o.options?.rootMargin?.startsWith("-"),
    );
    expect(io).toBeDefined();
    const send = (isIntersecting: boolean, bottom: number) =>
      io!.callback([
        {
          target: el,
          isIntersecting,
          boundingClientRect: { bottom } as DOMRectReadOnly,
          rootBounds: { top: 100 } as DOMRectReadOnly,
        },
      ]);
    act(() => send(false, 40));
    expect(el.dataset.exit).toBe("out");
    act(() => send(true, 300));
    expect(el.dataset.exit).toBeUndefined();
    act(() => send(false, 900));
    expect(el.dataset.exit).toBeUndefined();
    unmount();
    expect(io!.disconnected).toBe(true);
  });

  it("marks a card out even while its reveal is still running", () => {
    const { container, unmount } = render(<Reveal tilt>card</Reveal>);
    const el = container.firstElementChild as HTMLElement;
    el.dataset.state = "in";
    const io = FakeObserver.instances.find((o) =>
      o.options?.rootMargin?.startsWith("-"),
    )!;
    act(() =>
      io.callback([
        {
          target: el,
          isIntersecting: false,
          boundingClientRect: { bottom: 0 } as DOMRectReadOnly,
          rootBounds: { top: 100 } as DOMRectReadOnly,
        },
      ]),
    );
    expect(el.dataset.exit).toBe("out");
    unmount();
  });

});

describe("LivePhone", () => {
  function phoneOf(container: HTMLElement) {
    return container.querySelector<HTMLElement>(".ln-live")!;
  }
  function seenBy(phone: HTMLElement) {
    return FakeObserver.instances.find((o) => o.observed.has(phone))!;
  }

  it("holds the clip's device in a floating wrapper that is laid out paused until seen", () => {
    belowTheFold();
    const { container, unmount } = render(
      <LivePhone clip={CLIPS.capture} sizes="200px" index={2} />,
    );
    const phone = phoneOf(container);
    expect(phone.dataset.screen).toBe("capture");
    expect(phone.style.getPropertyValue("--lp-i")).toBe("2");
    const device = phone.querySelector<HTMLElement>("[data-device]")!;
    expect(device.dataset.deviceSize).toBe("fluid");
    expect(phone.dataset.live).toBe("off");
    act(() => seenBy(phone).emit([{ target: phone }]));
    expect(phone.dataset.live).toBe("on");
    unmount();
    expect(phone.dataset.live).toBeUndefined();
  });

  it("shakes on hover and on a tap, never by itself", () => {
    vi.useFakeTimers();
    const animate = stubAnimate();
    const { container, unmount } = render(
      <LivePhone clip={CLIPS.capture} sizes="200px" />,
    );
    const phone = phoneOf(container);
    act(() => {
      vi.advanceTimersByTime(60_000);
    });
    expect(animate).not.toHaveBeenCalled();
    fireEvent.pointerEnter(phone, { pointerType: "mouse" });
    expect(animate).toHaveBeenCalledTimes(1);
    unmount();
    delete (HTMLElement.prototype as { animate?: unknown }).animate;
    vi.useRealTimers();
  });

  it("holds a clip that is only a picture too: its device and the same motion", () => {
    belowTheFold();
    const { container, unmount } = render(
      <LivePhone clip={CLIPS["feed-android"]} sizes="200px" />,
    );
    const phone = phoneOf(container);
    expect(phone.dataset.screen).toBe("feed-android");
    expect(phone.querySelector("[data-device-kind='android']")).not.toBeNull();
    expect(phone.dataset.live).toBe("off");
    unmount();
  });
});

describe("fast scroll", () => {
  it("marks the page while it is flicked and clears it once it settles", () => {
    vi.useFakeTimers();
    let now = 1000;
    vi.spyOn(performance, "now").mockImplementation(() => now);
    const { container, unmount } = render(
      <div className="landing">
        <LandingMotion />
      </div>,
    );
    const root = container.firstElementChild as HTMLElement;
    const scroll = (y: number, t: number) => {
      Object.defineProperty(window, "scrollY", {
        configurable: true,
        value: y,
      });
      now = t;
      fireEvent.scroll(window);
    };
    scroll(10, 1016);
    expect(root.dataset.scrolling).toBeUndefined();
    scroll(80, 1032);
    expect(root.dataset.scrolling).toBe("fast");
    act(() => {
      vi.advanceTimersByTime(FAST_SCROLL_SETTLE_MS);
    });
    expect(root.dataset.scrolling).toBeUndefined();
    unmount();
    Object.defineProperty(window, "scrollY", { configurable: true, value: 0 });
    vi.useRealTimers();
  });

});
