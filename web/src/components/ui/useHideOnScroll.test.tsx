import { readFileSync } from "node:fs";
import { join } from "node:path";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { act, render, renderHook, screen } from "@testing-library/react";
import { useRef } from "react";
import { useHideOnScroll } from "./useHideOnScroll";

const root = document.documentElement;

const scrollTo = (y: number) => {
  Object.defineProperty(window, "scrollY", { configurable: true, value: y });
  act(() => {
    window.dispatchEvent(new Event("scroll"));
  });
};

beforeEach(() => {
  root.style.setProperty("--ap-scroll-hide-distance", "56px");
  root.style.setProperty("--ap-scroll-reveal-distance", "24px");
  Object.defineProperty(window, "scrollY", { configurable: true, value: 0 });
});

afterEach(() => {
  root.style.removeProperty("--ap-scroll-hide-distance");
  root.style.removeProperty("--ap-scroll-reveal-distance");
  vi.restoreAllMocks();
});

describe("useHideOnScroll", () => {
  it("is shown at first and marks the bar for the slide rule", () => {
    const { result } = renderHook(() => useHideOnScroll());
    expect(result.current.hidden).toBe(false);
    expect(result.current.barProps).toEqual({ "data-hide-on-scroll": "top" });
  });

  it("hides after scrolling down the hide distance, not before", () => {
    const { result } = renderHook(() => useHideOnScroll());
    scrollTo(55);
    expect(result.current.hidden).toBe(false);
    scrollTo(56);
    expect(result.current.hidden).toBe(true);
    expect(result.current.barProps["data-hidden"]).toBe("");
  });

  it("returns after scrolling up the shorter reveal distance", () => {
    const { result } = renderHook(() => useHideOnScroll());
    scrollTo(200);
    expect(result.current.hidden).toBe(true);
    scrollTo(177);
    expect(result.current.hidden).toBe(true);
    scrollTo(176);
    expect(result.current.hidden).toBe(false);
  });

  it("is always shown at the top", () => {
    const { result } = renderHook(() => useHideOnScroll());
    scrollTo(300);
    expect(result.current.hidden).toBe(true);
    scrollTo(0);
    expect(result.current.hidden).toBe(false);
  });

  it("a change of direction restarts the count", () => {
    const { result } = renderHook(() => useHideOnScroll());
    scrollTo(40);
    scrollTo(30);
    scrollTo(70);
    expect(result.current.hidden).toBe(false);
    scrollTo(86);
    expect(result.current.hidden).toBe(true);
  });

  it("reads the distances from the CSS variables", () => {
    root.style.setProperty("--ap-scroll-hide-distance", "100px");
    root.style.setProperty("--ap-scroll-reveal-distance", "10px");
    const { result } = renderHook(() => useHideOnScroll());
    scrollTo(99);
    expect(result.current.hidden).toBe(false);
    scrollTo(100);
    expect(result.current.hidden).toBe(true);
    scrollTo(90);
    expect(result.current.hidden).toBe(false);
  });

  it("never hides when the token is missing", () => {
    root.style.removeProperty("--ap-scroll-hide-distance");
    const { result } = renderHook(() => useHideOnScroll());
    scrollTo(5000);
    expect(result.current.hidden).toBe(false);
  });

  it("stays shown under reduced motion", () => {
    vi.spyOn(window, "matchMedia").mockImplementation(
      (query) =>
        ({
          matches: query.includes("reduce"),
          addEventListener: () => {},
          removeEventListener: () => {},
        }) as unknown as MediaQueryList,
    );
    const { result } = renderHook(() => useHideOnScroll());
    scrollTo(400);
    expect(result.current.hidden).toBe(false);
  });

  it("stays shown while disabled, and hides again when enabled", () => {
    const { result, rerender } = renderHook(
      ({ disabled }) => useHideOnScroll({ disabled }),
      { initialProps: { disabled: true } },
    );
    scrollTo(400);
    expect(result.current.hidden).toBe(false);
    rerender({ disabled: false });
    scrollTo(500);
    expect(result.current.hidden).toBe(true);
  });

  it("a bottom bar names its edge", () => {
    const { result } = renderHook(() => useHideOnScroll({ edge: "bottom" }));
    expect(result.current.barProps["data-hide-on-scroll"]).toBe("bottom");
  });

  it("follows a scroller of its own instead of the window", () => {
    function Probe() {
      const ref = useRef<HTMLDivElement>(null);
      const { hidden } = useHideOnScroll({ scrollRef: ref });
      return (
        <div ref={ref} data-testid="scroller" data-hidden={hidden}>
          x
        </div>
      );
    }
    render(<Probe />);
    const scroller = screen.getByTestId("scroller");
    scroller.scrollTop = 80;
    act(() => {
      scroller.dispatchEvent(new Event("scroll"));
    });
    expect(scroller).toHaveAttribute("data-hidden", "true");
    scrollTo(900);
    scroller.scrollTop = 0;
    act(() => {
      scroller.dispatchEvent(new Event("scroll"));
    });
    expect(scroller).toHaveAttribute("data-hidden", "false");
  });
});

describe("the slide rule", () => {
  const css = readFileSync(join(__dirname, "../../app/globals.css"), "utf8");
  it("moves the bar by the hide distance token, on the bar's duration and easing", () => {
    expect(css).toContain(
      "transform: translateY(calc(-1 * var(--ap-scroll-hide-distance)))",
    );
    expect(css).toContain("var(--ap-duration-bar) var(--ap-ease-standard)");
    expect(css).toMatch(
      /\[data-hide-on-scroll\]\[data-hidden\] \{[^}]*pointer-events: none/,
    );
  });
  it("has no transition under reduced motion", () => {
    expect(css).toMatch(
      /@media \(prefers-reduced-motion: reduce\) \{\s*\[data-hide-on-scroll\],\s*\[data-hide-on-scroll\]\[data-hidden\] \{\s*transition: none/,
    );
  });
});
