import { afterEach, describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { FloatingBar, FloatingBarDock } from "./FloatingBar";

const css = readFileSync(join(__dirname, "../../app/globals.css"), "utf8");
const rule = (selector: string, from = 0) => {
  const start = css.indexOf(`${selector} {`, from);
  expect(start).toBeGreaterThan(-1);
  return css.slice(start, css.indexOf("}", start));
};

describe("FloatingBar", () => {
  it("is the glass surface, a div by default", () => {
    render(<FloatingBar data-testid="bar">x</FloatingBar>);
    const bar = screen.getByTestId("bar");
    expect(bar.tagName).toBe("DIV");
    expect(bar).toHaveClass("ap-glass");
    expect(bar).not.toHaveClass("ap-glass-media");
    expect(bar).toHaveAttribute("data-floating-bar", "glass");
  });

  it("renders as the tag asked for, with the media glass and no shadow", () => {
    render(
      <FloatingBar as="nav" media shadow={false} aria-label="Bar">
        x
      </FloatingBar>,
    );
    const bar = screen.getByRole("navigation", { name: "Bar" });
    expect(bar).toHaveClass("ap-glass", "ap-glass-media", "ap-glass-flat");
    expect(bar).toHaveAttribute("data-floating-bar", "media");
  });

  it("the glass is drawn from the language tokens only", () => {
    const glass = rule(".ap-glass");
    expect(glass).toContain("var(--ap-glass-edge)");
    expect(glass).toContain("var(--ap-glass-rim-width)");
    expect(glass).toContain("var(--ap-radius-pill)");
    expect(glass).toContain("var(--ap-elevation-float-blur)");
    expect(glass).toContain("var(--ap-shadow)");
    expect(glass).not.toMatch(/#[0-9a-f]{3,8}\b|\d+px/i);
    const media = rule(".ap-glass-media");
    expect(media).toContain("var(--ap-glass-rim)");
    expect(media).toContain("var(--ap-glass-pill)");
  });

  it("blurs only where the browser can, over a solid ground otherwise", () => {
    expect(rule(".ap-glass")).toContain("var(--ap-glass-bar)");
    expect(rule(".ap-glass")).not.toContain("backdrop-filter");
    const supports = css.indexOf("@supports (backdrop-filter: blur(1px))");
    expect(supports).toBeGreaterThan(-1);
    const blur = rule(".ap-glass", supports);
    expect(blur).toContain("var(--ap-glass-tint)");
    expect(blur).toContain("blur(var(--ap-glass-blur))");
    expect(blur).toContain("saturate(var(--ap-glass-saturation))");
    expect(rule(".ap-glass-media", supports)).toContain(
      "blur(var(--ap-glass-blur-media))",
    );
  });

  it("drops the blur and goes solid under reduced transparency", () => {
    const at = css.indexOf("@media (prefers-reduced-transparency: reduce)");
    expect(at).toBeGreaterThan(-1);
    expect(rule(".ap-glass,\n    .ap-glass-media", at)).toContain(
      "backdrop-filter: none",
    );
    expect(rule(".ap-glass", at + 120)).toContain("var(--ap-glass-bar)");
  });
});

describe("FloatingBarDock", () => {
  const rects = new Map<Element, number>();
  let observed: (() => void) | null = null;

  const stubObserver = () => {
    vi.stubGlobal(
      "ResizeObserver",
      class {
        constructor(cb: () => void) {
          observed = cb;
        }
        observe() {}
        disconnect() {
          observed = null;
        }
      },
    );
    vi.spyOn(HTMLElement.prototype, "getBoundingClientRect").mockImplementation(
      function (this: HTMLElement) {
        return { height: rects.get(this) ?? 0 } as DOMRect;
      },
    );
  };

  afterEach(() => {
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
    rects.clear();
    observed = null;
  });

  const mount = (placement?: "fixed" | "absolute" | "sticky" | "inline") => {
    stubObserver();
    const view = render(
      <div data-testid="owner">
        <FloatingBarDock placement={placement} className="md:hidden">
          <FloatingBar>bar</FloatingBar>
        </FloatingBarDock>
      </div>,
    );
    return {
      owner: screen.getByTestId("owner"),
      dock: screen.getByTestId("floating-bar-dock"),
      view,
    };
  };

  it("rests fixed by default and keeps the caller's class", () => {
    const { dock } = mount();
    expect(dock).toHaveAttribute("data-placement", "fixed");
    expect(dock).toHaveClass("ap-dock", "md:hidden");
  });

  it("places by the token rules: margin, rest offset, centred feed width", () => {
    const fixed = rule('.ap-dock[data-placement="fixed"]');
    expect(fixed).toContain("inset-inline: var(--ap-layout-bar-margin)");
    expect(fixed).toContain("bottom: var(--ap-dock-rest)");
    expect(css).toContain("--ap-dock-rest: max(");
    expect(css).toContain("env(safe-area-inset-bottom");
    expect(css).toContain("var(--ap-layout-bar-safe-overlap)");
    expect(rule(".ap-dock > *")).toContain(
      "max-width: var(--ap-layout-feed-max-width)",
    );
    expect(rule(".ap-dock")).toContain("justify-content: center");
  });

  it("publishes its height on its parent for the last item to clear", () => {
    const { owner, dock } = mount("fixed");
    rects.set(dock, 64);
    observed?.();
    expect(owner.style.getPropertyValue("--ap-floating-bar-inset")).toBe(
      "calc(64px + var(--ap-dock-rest) + var(--ap-space-8))",
    );
  });

  it("an absolute dock publishes against the bar-bottom token", () => {
    const { owner, dock } = mount("absolute");
    rects.set(dock, 52);
    observed?.();
    expect(owner.style.getPropertyValue("--ap-floating-bar-inset")).toBe(
      "calc(52px + var(--ap-layout-bar-bottom) + var(--ap-space-8))",
    );
  });

  it("publishes on the scroller it is given", () => {
    stubObserver();
    const scroller = document.createElement("div");
    document.body.append(scroller);
    render(
      <FloatingBarDock scrollRef={{ current: scroller }}>
        <FloatingBar>bar</FloatingBar>
      </FloatingBarDock>,
    );
    rects.set(screen.getByTestId("floating-bar-dock"), 60);
    observed?.();
    expect(
      scroller.style.getPropertyValue("--ap-floating-bar-inset"),
    ).toContain("60px");
    scroller.remove();
  });

  it("publishes nothing while hidden (no height) and when it goes", () => {
    const { owner, dock, view } = mount("fixed");
    rects.set(dock, 64);
    observed?.();
    expect(owner.style.getPropertyValue("--ap-floating-bar-inset")).not.toBe(
      "",
    );
    rects.set(dock, 0);
    observed?.();
    expect(owner.style.getPropertyValue("--ap-floating-bar-inset")).toBe("");
    rects.set(dock, 64);
    observed?.();
    view.unmount();
    expect(owner.style.getPropertyValue("--ap-floating-bar-inset")).toBe("");
  });

  it("sticky and inline docks publish nothing", () => {
    for (const placement of ["sticky", "inline"] as const) {
      const { owner, dock, view } = mount(placement);
      rects.set(dock, 64);
      observed?.();
      expect(owner.style.getPropertyValue("--ap-floating-bar-inset")).toBe("");
      view.unmount();
    }
  });

  it("rides above the keyboard (visual viewport) and drops when it closes", () => {
    const listeners: Record<string, () => void> = {};
    const viewport = {
      height: 800,
      offsetTop: 0,
      scale: 1,
      addEventListener: (type: string, cb: () => void) => {
        listeners[type] = cb;
      },
      removeEventListener: vi.fn(),
    };
    vi.stubGlobal("visualViewport", viewport);
    Object.defineProperty(window, "visualViewport", {
      configurable: true,
      value: viewport,
    });
    Object.defineProperty(window, "innerHeight", {
      configurable: true,
      value: 800,
    });
    const { dock } = mount("fixed");
    expect(dock).not.toHaveAttribute("data-keyboard");
    viewport.height = 500;
    listeners.resize();
    expect(dock).toHaveAttribute("data-keyboard");
    expect(dock.style.getPropertyValue("--ap-dock-keyboard")).toBe("300px");
    expect(rule('.ap-dock[data-placement="fixed"][data-keyboard]')).toContain(
      "var(--ap-dock-keyboard, 0px) + var(--ap-layout-bar-bottom)",
    );
    viewport.scale = 2;
    listeners.resize();
    expect(dock).not.toHaveAttribute("data-keyboard");
    viewport.scale = 1;
    viewport.height = 800;
    listeners.resize();
    expect(dock).not.toHaveAttribute("data-keyboard");
    Object.defineProperty(window, "visualViewport", {
      configurable: true,
      value: undefined,
    });
  });
});
