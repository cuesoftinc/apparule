import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { act, render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { AppBar } from "./AppBar";

describe("AppBar (§8.2b)", () => {
  it("root: wordmark + trailing action slot, no back chevron", () => {
    render(
      <AppBar
        title="Apparule"
        trailing={<button type="button">Bell</button>}
      />,
    );
    expect(screen.getByRole("img", { name: "Apparule" })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Bell" })).toBeInTheDocument();
    expect(
      screen.queryByRole("button", { name: "Back" }),
    ).not.toBeInTheDocument();
  });

  it("sub: chevron-left fires onBack", async () => {
    const onBack = vi.fn();
    render(<AppBar kind="sub" title="Order #APR-1042" onBack={onBack} />);
    await userEvent.click(screen.getByRole("button", { name: "Back" }));
    expect(onBack).toHaveBeenCalledOnce();
  });

  describe("hides on scroll (useHideOnScroll)", () => {
    const root = document.documentElement;
    const scrollTo = (y: number) => {
      Object.defineProperty(window, "scrollY", {
        configurable: true,
        value: y,
      });
      act(() => {
        window.dispatchEvent(new Event("scroll"));
      });
    };
    beforeEach(() => {
      root.style.setProperty("--ap-scroll-hide-distance", "56px");
      root.style.setProperty("--ap-scroll-reveal-distance", "24px");
      scrollTo(0);
    });
    afterEach(() => {
      root.style.removeProperty("--ap-scroll-hide-distance");
      root.style.removeProperty("--ap-scroll-reveal-distance");
    });

    it("a sub bar is sticky, slides away going down and returns going up", () => {
      render(<AppBar kind="sub" title="Order" onBack={() => {}} />);
      const bar = screen.getByRole("banner");
      expect(bar.className).toContain("sticky");
      expect(bar).toHaveAttribute("data-hide-on-scroll", "top");
      expect(bar).not.toHaveAttribute("data-hidden");
      scrollTo(120);
      expect(bar).toHaveAttribute("data-hidden");
      scrollTo(90);
      expect(bar).not.toHaveAttribute("data-hidden");
    });

    it("the over-media bar stays over its picture", () => {
      render(<AppBar kind="over-media" onBack={() => {}} />);
      const bar = screen.getByRole("banner");
      scrollTo(300);
      expect(bar).not.toHaveAttribute("data-hidden");
      expect(bar.className).not.toContain("sticky");
    });
  });
});
