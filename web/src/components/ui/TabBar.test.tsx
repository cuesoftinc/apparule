import { describe, expect, it } from "vitest";
import { render, screen } from "@testing-library/react";
import { Home, Search } from "@/components/icons";
import { TabBar, DEFAULT_TAB_ITEMS } from "./TabBar";

describe("TabBar (§8.2)", () => {
  it("renders the five tabs — Home · Explore · Create · Orders · Profile", () => {
    render(<TabBar activeKey="home" />);
    const links = screen.getAllByRole("link");
    expect(links).toHaveLength(5);
    expect(DEFAULT_TAB_ITEMS.map((i) => i.label)).toEqual([
      "Home",
      "Explore",
      "Create",
      "Orders",
      "Profile",
    ]);
  });

  it.each(DEFAULT_TAB_ITEMS.map((i) => i.key))(
    "marks active tab ×5 — %s",
    (key) => {
      render(<TabBar activeKey={key} />);
      const active = screen
        .getAllByRole("link")
        .filter((l) => l.getAttribute("aria-current") === "page");
      expect(active).toHaveLength(1);
      expect(active[0]).toHaveAttribute("data-state", "active");
      expect(active[0]).toHaveClass("bg-accent-tint");
    },
  );

  it("is a floating glass pill: glass surface, pill, no border-top slab", () => {
    render(<TabBar activeKey="home" />);
    const nav = screen.getByRole("navigation", { name: "Tabs" });
    expect(nav).toHaveClass("ap-glass");
    expect(nav.className).toContain("h-(--ap-layout-bar-height)");
    expect(nav.className).not.toContain("border-t");
    expect(nav.className).not.toContain("bg-bg");
  });

  it("sits in the flow until docked", () => {
    render(<TabBar activeKey="home" className="md:hidden" />);
    expect(screen.queryByTestId("floating-bar-dock")).toBeNull();
    expect(screen.getByRole("navigation", { name: "Tabs" })).toHaveClass(
      "md:hidden",
    );
  });

  it("docked: fixed at the foot, the class goes to the dock", () => {
    render(<TabBar activeKey="home" dock className="md:hidden" />);
    const dock = screen.getByTestId("floating-bar-dock");
    expect(dock).toHaveAttribute("data-placement", "fixed");
    expect(dock).toHaveClass("md:hidden");
    expect(dock).toContainElement(
      screen.getByRole("navigation", { name: "Tabs" }),
    );
  });

  it("landmark label defaults to Tabs and is overridable (landmark rules)", () => {
    const { rerender } = render(<TabBar activeKey="home" />);
    expect(screen.getByRole("navigation", { name: "Tabs" })).toBeVisible();
    rerender(<TabBar activeKey="home" ariaLabel="Tabs (explore thumb)" />);
    expect(
      screen.getByRole("navigation", { name: "Tabs (explore thumb)" }),
    ).toBeVisible();
  });

  it("Orders badge: none by default", () => {
    render(<TabBar activeKey="home" />);
    expect(screen.queryByTestId("tab-badge")).not.toBeInTheDocument();
  });

  it("Orders badge: count renders on the Orders tab (MI-16)", () => {
    render(<TabBar activeKey="home" ordersBadge={3} />);
    expect(screen.getByTestId("tab-badge")).toHaveTextContent("3");
    expect(screen.getByTestId("tab-badge").className).toContain(
      "motion-reduce:animate-none",
    );
  });

  it("the create tab is the gradient button", () => {
    render(<TabBar activeKey="home" />);
    const create = screen.getByRole("link", { name: "Create" });
    expect(create.querySelector(".bg-accent-gradient")).not.toBeNull();
  });

  it("every tab has hover, pressed and a transition that stops under reduced motion", () => {
    render(<TabBar activeKey="home" />);
    for (const link of screen.getAllByRole("link")) {
      expect(link.className).toContain("hover:bg-hover");
      expect(link.className).toContain("active:bg-pressed");
      expect(link.className).toContain("motion-reduce:transition-none");
    }
  });

  it("takes its own items: an active glyph and a custom glyph", () => {
    render(
      <TabBar
        activeKey="a"
        items={[
          {
            key: "a",
            label: "Alpha",
            href: "/a",
            icon: Home,
            activeIcon: Search,
          },
          {
            key: "b",
            label: "Beta",
            href: "/b",
            render: () => <span data-testid="avatar" />,
          },
        ]}
      />,
    );
    expect(
      screen.getAllByRole("link").map((l) => l.getAttribute("aria-label")),
    ).toEqual(["Alpha", "Beta"]);
    // the active tab draws its active glyph (Search), not Home
    const alpha = screen.getByRole("link", { name: "Alpha" });
    expect(alpha.querySelector("svg[data-app-icon='Search']")).not.toBeNull();
    expect(alpha.querySelector("svg[data-app-icon='Home']")).toBeNull();
    expect(screen.getByTestId("avatar")).toBeInTheDocument();
  });
});
