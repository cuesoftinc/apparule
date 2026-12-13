import { act, fireEvent, render } from "@testing-library/react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { Counter } from "./Counter";
import { FAST_SCROLL_SETTLE_MS, LandingMotion } from "./LandingMotion";
import { CLIPS } from "../landing-clips";
import { LivePhone } from "./LivePhone";
import { Parallax } from "./Parallax";
import { Reveal } from "./Reveal";
import { SplitWords } from "./SplitWords";
import { motionMode, slowConnection } from "./env";
import { watchedCount } from "./reveal-observer";
import { scrollSubscribers } from "./scroll-loop";
import { formatCount, parseCount } from "./useCounter";
import { wiggle } from "./wiggle";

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

  it("is scrubbed: on screen it is as painted, below the fold it waits at zero, and it follows the scroll both ways", () => {
    vi.useFakeTimers({
      toFake: ["requestAnimationFrame", "cancelAnimationFrame"],
    });
    let top = 5000;
    vi.spyOn(Element.prototype, "getBoundingClientRect").mockImplementation(
      () =>
        ({
          top,
          bottom: top + 200,
          left: 0,
          right: 200,
          width: 200,
          height: 200,
        }) as DOMRect,
    );
    const { container, unmount } = render(<Reveal>x</Reveal>);
    const el = container.firstElementChild as HTMLElement;
    const read = (name: string) => Number(el.style.getPropertyValue(name));
    expect(el.dataset.state).toBe("scrub");
    expect(read("--ln-in")).toBe(0);
    act(() => observer().emit([{ target: el }]));
    const at = (y: number) => {
      top = y;
      act(() => {
        window.dispatchEvent(new Event("scroll"));
        vi.advanceTimersByTime(20);
      });
      return [read("--ln-in"), read("--ln-out")];
    };
    expect(at(300)).toEqual([1, 1]);
    const [halfway] = at(window.innerHeight * 0.8);
    expect(halfway).toBeGreaterThan(0);
    expect(halfway).toBeLessThan(1);
    expect(at(-190)[1]).toBeLessThan(0.5);
    expect(at(300)).toEqual([1, 1]);
    unmount();
    expect(el.dataset.state).toBeUndefined();
    vi.useRealTimers();
  });

  it("inside a pinned stage it is never left hidden: it plays on arrival, since the scroll cannot drive it", () => {
    belowTheFold();
    const { container } = render(
      <div style={{ position: "sticky", top: 0 }}>
        <Reveal from="group">
          <h3>title</h3>
          <p>line</p>
        </Reveal>
      </div>,
    );
    const el = container.querySelector("[data-reveal]") as HTMLElement;
    expect(el.dataset.state).not.toBe("scrub");
    act(() => observer().emit([{ target: el }]));
    expect(el.dataset.state).toBe("in");
  });

  it("fails safe: an element a jump put on screen shows once the scroll ends, though the observer never reports it", () => {
    vi.useFakeTimers({
      toFake: [
        "requestAnimationFrame",
        "cancelAnimationFrame",
        "setTimeout",
        "clearTimeout",
      ],
    });
    let top = 5000;
    vi.spyOn(Element.prototype, "getBoundingClientRect").mockImplementation(
      () =>
        ({
          top,
          bottom: top + 200,
          left: 0,
          right: 200,
          width: 200,
          height: 200,
        }) as DOMRect,
    );
    const { container, unmount } = render(<Reveal>x</Reveal>);
    const el = container.firstElementChild as HTMLElement;
    top = 300;
    act(() => {
      window.dispatchEvent(new Event("scrollend"));
      vi.advanceTimersByTime(200);
    });
    expect(el.style.getPropertyValue("--ln-in")).toBe("1.000");
    unmount();
    vi.useRealTimers();
  });

  it("fails safe: a waiting reveal on screen is shown when the scroll ends, though the observer never reports it", () => {
    vi.useFakeTimers({
      toFake: [
        "requestAnimationFrame",
        "cancelAnimationFrame",
        "setTimeout",
        "clearTimeout",
      ],
    });
    let top = 5000;
    vi.spyOn(Element.prototype, "getBoundingClientRect").mockImplementation(
      () =>
        ({
          top,
          bottom: top + 200,
          left: 0,
          right: 200,
          width: 200,
          height: 200,
        }) as DOMRect,
    );
    setMedia({ reduced: true });
    const { container, unmount } = render(<Reveal>x</Reveal>);
    const el = container.firstElementChild as HTMLElement;
    expect(el.dataset.state).toBeUndefined();
    top = 300;
    act(() => {
      window.dispatchEvent(new Event("hashchange"));
      vi.advanceTimersByTime(200);
    });
    expect(el.dataset.state).toBe("in");
    unmount();
    vi.useRealTimers();
  });

  it("an element that rests near the top at the end of the page is fully shown there", () => {
    vi.useFakeTimers({
      toFake: [
        "requestAnimationFrame",
        "cancelAnimationFrame",
        "setTimeout",
        "clearTimeout",
      ],
    });
    const height = window.innerHeight * 2;
    vi.spyOn(document.documentElement, "scrollHeight", "get").mockReturnValue(
      height,
    );
    // scrolled to the end, the element's foot is 0.1 of a screen from the top
    const bottom = window.innerHeight * 0.1;
    vi.spyOn(window, "scrollY", "get").mockReturnValue(
      height - window.innerHeight,
    );
    vi.spyOn(Element.prototype, "getBoundingClientRect").mockImplementation(
      () =>
        ({
          top: bottom - 100,
          bottom,
          left: 0,
          right: 200,
          width: 200,
          height: 100,
        }) as DOMRect,
    );
    const { container, unmount } = render(<Reveal>x</Reveal>);
    const el = container.firstElementChild as HTMLElement;
    act(() => {
      window.dispatchEvent(new Event("scrollend"));
      vi.advanceTimersByTime(200);
    });
    expect(el.style.getPropertyValue("--ln-out")).toBe("1.000");
    unmount();
    vi.useRealTimers();
  });

  it("Reduce Motion fades it in once seen, and the off switch leaves it static and watches nothing", () => {
    belowTheFold();
    setMedia({ reduced: true });
    const view = render(<Reveal>a</Reveal>);
    const el = view.container.firstElementChild as HTMLElement;
    expect(el.dataset.state).toBeUndefined();
    act(() => observer().emit([{ target: el }]));
    expect(el.dataset.state).toBe("in");
    view.unmount();
    FakeObserver.instances.length = 0;
    setMedia();
    document.documentElement.dataset.lnMotion = "off";
    const utils = render(<Reveal>a</Reveal>);
    expect(
      (utils.container.firstElementChild as HTMLElement).dataset.state,
    ).toBeUndefined();
    expect(FakeObserver.instances).toHaveLength(0);
    utils.unmount();
  });

  it("a load reveal arrives in CSS with no state and only leaves with the scroll", () => {
    belowTheFold();
    const { container, unmount } = render(<Reveal on="load">a</Reveal>);
    const el = container.firstElementChild as HTMLElement;
    expect(el.dataset.reveal).toBe("load");
    expect(el.dataset.state).toBeUndefined();
    expect(el.dataset.leave).toBe("");
    expect(el.style.getPropertyValue("--ln-in")).toBe("");
    unmount();
    expect(el.dataset.leave).toBeUndefined();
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

  it("no card shakes: a tilt card only tilts on hover or tap (owner, 13 Dec 2026)", () => {
    const animate = stubAnimate();
    const { container, unmount } = render(<Reveal tilt>card</Reveal>);
    const el = container.firstElementChild as HTMLElement;
    expect(el.dataset.tilt).toBe("true");
    fireEvent.pointerEnter(el, { pointerType: "mouse" });
    fireEvent.pointerDown(el, { pointerType: "touch" });
    expect(animate).not.toHaveBeenCalled();
    unmount();
  });

  it("a reveal that asks for the shake shakes on hover and releases everything on unmount", () => {
    const animate = stubAnimate();
    const { container, unmount } = render(
      <Reveal tilt wiggle>
        card
      </Reveal>,
    );
    const el = container.firstElementChild as HTMLElement;
    expect(el.dataset.alt).toBe("true");
    fireEvent.pointerEnter(el, { pointerType: "mouse" });
    expect(animate).toHaveBeenCalledTimes(1);
    unmount();
  });

  it("a tap shakes a reveal that asks for it and that hover never reached (touch)", () => {
    const animate = stubAnimate();
    const { container, unmount } = render(
      <Reveal tilt wiggle>
        card
      </Reveal>,
    );
    const el = container.firstElementChild as HTMLElement;
    fireEvent.pointerEnter(el, { pointerType: "touch" });
    expect(animate).not.toHaveBeenCalled();
    fireEvent.pointerDown(el, { pointerType: "touch" });
    expect(animate).toHaveBeenCalledTimes(1);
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

  it("never shakes, on hover, on a tap or by itself (owner, 13 Dec 2026)", () => {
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
    fireEvent.pointerDown(phone, { pointerType: "touch" });
    expect(animate).not.toHaveBeenCalled();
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
