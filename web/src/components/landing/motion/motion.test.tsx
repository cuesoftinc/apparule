import { act, fireEvent, render } from "@testing-library/react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { Counter } from "./Counter";
import { Magnetic } from "./Magnetic";
import { Parallax } from "./Parallax";
import { Reveal } from "./Reveal";
import { SplitWords } from "./SplitWords";
import { motionMode } from "./env";
import { watchedCount } from "./reveal-observer";
import { scrollSubscribers } from "./scroll-loop";
import { formatCount, parseCount } from "./useCounter";

type Callback = (entries: Partial<IntersectionObserverEntry>[]) => void;

class FakeObserver {
  static instances: FakeObserver[] = [];
  observed = new Set<Element>();
  disconnected = false;
  constructor(public callback: Callback) {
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

  it("disconnects when unmounted before it ever shows", () => {
    belowTheFold();
    const { unmount } = render(<Reveal>a</Reveal>);
    expect(observer().observed.size).toBe(1);
    unmount();
    expect(observer().disconnected).toBe(true);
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

  it("tilts toward the pointer by at most 8 degrees and springs back on leave", () => {
    const { view, el } = setup();
    expect(el.style.getPropertyValue("--ln-r")).toBe("20px");
    fireEvent.pointerMove(el, {
      clientX: 200,
      clientY: 0,
      pointerType: "mouse",
    });
    expect(el.dataset.tilting).toBe("true");
    expect(el.style.getPropertyValue("--ln-ry")).toBe("8.00deg");
    expect(el.style.getPropertyValue("--ln-rx")).toBe("8.00deg");
    expect(el.style.getPropertyValue("--ln-hx")).toBe("100.0%");
    fireEvent.pointerLeave(el);
    expect(el.dataset.tilting).toBeUndefined();
    expect(el.style.getPropertyValue("--ln-ry")).toBe("");
    view.unmount();
  });

  it("never tilts under Reduce Motion", () => {
    setMedia({ reduced: true });
    const { view, el } = setup();
    fireEvent.pointerMove(el, {
      clientX: 150,
      clientY: 20,
      pointerType: "mouse",
    });
    expect(el.dataset.tilting).toBeUndefined();
    expect(el.style.getPropertyValue("--ln-ry")).toBe("");
    view.unmount();
  });

  it("never tilts on touch or without a hovering pointer", () => {
    const touch = setup();
    fireEvent.pointerMove(touch.el, {
      clientX: 150,
      clientY: 20,
      pointerType: "touch",
    });
    expect(touch.el.dataset.tilting).toBeUndefined();
    touch.view.unmount();
    setMedia({ hover: false });
    const coarse = setup();
    fireEvent.pointerMove(coarse.el, {
      clientX: 150,
      clientY: 20,
      pointerType: "mouse",
    });
    expect(coarse.el.dataset.tilting).toBeUndefined();
    coarse.view.unmount();
  });

  it("removes its listeners and properties on unmount", () => {
    const { view, el } = setup();
    const remove = vi.spyOn(el, "removeEventListener");
    fireEvent.pointerMove(el, {
      clientX: 150,
      clientY: 20,
      pointerType: "mouse",
    });
    view.unmount();
    expect(remove.mock.calls.map((c) => c[0])).toEqual(
      expect.arrayContaining(["pointermove", "pointerleave", "pointercancel"]),
    );
    expect(el.dataset.tilting).toBeUndefined();
  });
});

describe("magnetic", () => {
  it("leans toward a mouse, capped, and returns on leave; off under Reduce Motion", () => {
    vi.spyOn(Element.prototype, "getBoundingClientRect").mockReturnValue({
      top: 0,
      left: 0,
      width: 100,
      height: 50,
      bottom: 50,
      right: 100,
      x: 0,
      y: 0,
      toJSON: () => ({}),
    });
    vi.stubGlobal("requestAnimationFrame", (cb: FrameRequestCallback) => {
      cb(0);
      return 1;
    });
    const { container, unmount } = render(<Magnetic href="/x">go</Magnetic>);
    const el = container.firstElementChild as HTMLElement;
    fireEvent.pointerMove(el, {
      clientX: 1000,
      clientY: 25,
      pointerType: "mouse",
    });
    expect(el.style.transform).toBe("translate3d(9px, 0px, 0px)");
    fireEvent.pointerLeave(el);
    expect(el.style.transform).toBe("");
    setMedia({ reduced: true });
    fireEvent.pointerMove(el, {
      clientX: 1000,
      clientY: 25,
      pointerType: "mouse",
    });
    expect(el.style.transform).toBe("");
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

  it("does nothing under Reduce Motion", () => {
    setMedia({ reduced: true });
    const { unmount } = render(
      <div data-section="">
        <Parallax amplitude={50} />
      </div>,
    );
    expect(FakeObserver.instances).toHaveLength(0);
    unmount();
  });

  it("releases the scroll loop on unmount", () => {
    vi.stubGlobal("requestAnimationFrame", () => 1);
    vi.stubGlobal("cancelAnimationFrame", () => {});
    const { container, unmount } = render(
      <div data-section="">
        <Parallax amplitude={50} />
      </div>,
    );
    act(() =>
      observer().emit([{ target: container.firstElementChild as Element }]),
    );
    expect(scrollSubscribers()).toBe(1);
    unmount();
    expect(scrollSubscribers()).toBe(0);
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

  it("below the fold: starts at zero, counts to its own text when seen, restores it on unmount", () => {
    belowTheFold();
    vi.useFakeTimers({
      toFake: ["requestAnimationFrame", "cancelAnimationFrame", "performance"],
    });
    const { container, unmount } = render(<Counter text="₦142,000" />);
    const el = container.firstElementChild as HTMLElement;
    expect(el.textContent).toBe("₦0");
    act(() => observer().emit([{ target: el }]));
    act(() => {
      vi.advanceTimersByTime(2000);
    });
    expect(el.textContent).toBe("₦142,000");
    unmount();
    vi.useRealTimers();
  });

  it("already on screen at mount: counts after the hero entrance, no observer", () => {
    vi.useFakeTimers();
    const { container, unmount } = render(<Counter text="12.4k followers" />);
    const el = container.firstElementChild as HTMLElement;
    expect(el.textContent).toBe("0.0k followers");
    expect(FakeObserver.instances).toHaveLength(0);
    act(() => {
      vi.advanceTimersByTime(3000);
    });
    expect(el.textContent).toBe("12.4k followers");
    unmount();
    expect(el.textContent).toBe("12.4k followers");
    vi.useRealTimers();
  });

  it("releases its observer when it unmounts before showing", () => {
    belowTheFold();
    const { unmount } = render(<Counter text="86" />);
    expect(observer().observed.size).toBe(1);
    unmount();
    expect(observer().disconnected).toBe(true);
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
